package ioshost

import (
	"context"
	"errors"
	"fmt"
	"math/rand/v2"
	"slices"
	"strings"
	"sync"
	"time"

	"github.com/orneryd/nornicdb/pkg/cypher"
	"github.com/orneryd/nornicdb/pkg/heimdall"
	"github.com/orneryd/nornicdb/pkg/storage"
)

const creatures = "MRJT"
const center = 12

// Dive embeds the identity-checked lifecycle shared with Galaxy.
type Dive struct{ *Tour }

// DivePoint describes a waypoint and its discovered shoal.
type DivePoint struct {
	X, Y, Z, Shoal int
	Site, Species  string
	Planned        bool
	native         string
	Life           []Contact
}

// DiveFrame is a single playable snapshot, including only reachable exits.
type DiveFrame struct {
	Points              []DivePoint
	Neighbors           []int
	At, Seen, Remaining int
	plan, log, scans    string
}

// NewDive creates a fresh seabed and one saved player after confirmation.
func (h *Host) NewDive(ctx context.Context) (*Dive, error) {
	t, store, err := h.newDemo(ctx, "dive")
	if t == nil {
		return nil, err
	}
	d := &Dive{t}
	if err != nil {
		return d, err
	}
	var nodes []*storage.Node
	var edges []*storage.Edge
	sites := []string{"Glass reef", "Seagrass bay", "Sunken arch", "Pearl shelf", "Blue grotto", "Lagoon wall"}
	id := func(i int) storage.NodeID { return storage.NodeID(fmt.Sprintf("reef-%d", i)) }
	order := rand.Perm(25)
	for i := range 25 {
		special := -1
		if order[i] < 4 {
			special = order[i]
		}

		nodes = append(nodes, &storage.Node{ID: id(i), Labels: []string{"DivePoint"}, Properties: map[string]any{
			"slot": int64(i), "x": int64(24 * (i%5 - 2)), "y": int64(-10 - rand.IntN(17)), "z": int64(24 * (i/5 - 2)),
			"special": int64(special), "site": sites[rand.IntN(len(sites))], "shoal": int64(2 + rand.IntN(5)), "nativeCode": string(creatures[rand.IntN(4)]), "embedding_skipped": "demo dataset",
		}})
		for _, delta := range []int{1, 5} {
			if i >= delta && (delta == 5 || i%5 != 0) {
				edges = append(edges, &storage.Edge{ID: storage.EdgeID(fmt.Sprintf("channel-%d", len(edges))), StartNode: id(i - delta), EndNode: id(i), Type: "CHANNEL"})
			}
		}
	}
	// A single property update saves movement, discoveries and remaining cards together.
	nodes = append(nodes, &storage.Node{ID: "diver", Labels: []string{"DiveLog"}, Properties: map[string]any{"position": int64(center), "visited": strings.Repeat(".", 12) + "r" + strings.Repeat(".", 12), "scans": strings.Repeat("0", 100), "queue": "", "embedding_skipped": "demo dataset"}})
	if err = store.BulkCreateNodes(ctx, nodes); err == nil {
		err = store.BulkCreateEdges(ctx, edges)
	}
	if err == nil {
		d.executor = cypher.NewStorageExecutor(store)
	}
	return d, err
}

// ResumeDive validates both the catalog ID and demo kind.
func (h *Host) ResumeDive(name, id string) (*Dive, error) {
	t, err := h.resumeDemo(name, id, "dive")
	if err != nil {
		return nil, err
	}
	return &Dive{t}, nil
}

var invalidReef = errors.New("incomplete dive database")

func validCodes(s string) bool { return strings.Trim(s, creatures) == "" }

// Frame reads the graph and saved discoveries without inference.
func (d *Dive) Frame(ctx context.Context) (DiveFrame, error) {
	var f DiveFrame
	if err := d.check(); err != nil {
		return f, err
	}
	state, err := d.executor.Execute(ctx, "MATCH (l:DiveLog) RETURN l.position,l.visited,l.queue,l.scans", nil)
	if err != nil {
		return f, err
	}
	if len(state.Rows) != 1 {
		return f, invalidReef
	}
	row := state.Rows[0]
	pos, ok := row[0].(int64)
	f.log, _ = row[1].(string)
	f.plan, _ = row[2].(string)
	if !ok || pos < 0 || pos >= 25 || len(f.log) != 25 || f.log[pos] == '.' || len(f.plan) > 4 || !validCodes(f.plan) || strings.Trim(f.log, ".MRJTmrjt") != "" {
		return f, invalidReef
	}
	f.scans, _ = row[3].(string)
	if len(f.scans) != 100 || strings.Trim(f.scans, "01") != "" {
		return f, invalidReef
	}
	f.At = int(pos)
	f.Remaining = len(f.plan)
	points, err := d.executor.Execute(ctx, "MATCH (p:DivePoint) RETURN p.slot,p.x,p.y,p.z,p.site,p.shoal,p.nativeCode,p.special ORDER BY p.slot", nil)
	if err != nil {
		return f, err
	}
	if len(points.Rows) != 25 {
		return f, invalidReef
	}
	for i, r := range points.Rows {
		var p DivePoint
		for j, out := range []*int{nil, &p.X, &p.Y, &p.Z, nil, &p.Shoal} {
			if out != nil {
				v, ok := r[j].(int64)
				if !ok || v < -100 || v > 100 {
					return f, invalidReef
				}
				*out = int(v)
			}
		}
		p.Site, _ = r[4].(string)
		code, _ := r[6].(string)
		if r[0] != int64(i) || len(code) != 1 || !validCodes(code) || p.Shoal < 1 || p.Shoal > 6 {
			return f, invalidReef
		}
		if f.log[i] != '.' {
			f.Seen++
			p.Species = strings.ToUpper(f.log[i : i+1])
			p.Planned = f.log[i:i+1] == p.Species
			special, ok := r[7].(int64)
			if !ok || special < -1 || special > 3 {
				return f, invalidReef
			}
			p.Life = p.contacts(int(special), f.scans[i*4:i*4+4])
		} else {
			p.native = code
		}
		f.Points = append(f.Points, p)
	}
	exits, err := d.executor.Execute(ctx, "MATCH (p:DivePoint {slot:$slot})-[:CHANNEL]-(q:DivePoint) RETURN q.slot", map[string]any{"slot": pos})
	if err != nil {
		return f, err
	}
	for _, r := range exits.Rows {
		n, ok := r[0].(int64)
		if !ok || n < 0 || n >= 25 {
			return f, invalidReef
		}
		f.Neighbors = append(f.Neighbors, int(n))
	}
	slices.Sort(f.Neighbors)
	return f, nil
}

func (d *Dive) save(ctx context.Context, f DiveFrame) (DiveFrame, error) {
	result, err := d.executor.Execute(ctx, "MATCH (l:DiveLog) SET l.position=$pos,l.visited=$visited,l.queue=$queue,l.scans=$scans RETURN l.position", map[string]any{"pos": int64(f.At), "visited": f.log, "queue": f.plan, "scans": f.scans})
	if err != nil {
		return DiveFrame{}, err
	}
	if len(result.Rows) != 1 {
		return DiveFrame{}, invalidReef
	}
	return d.Frame(ctx)
}

// Move follows a single graph channel. Uppercase records a planned encounter.
func (d *Dive) Move(ctx context.Context, to int) (DiveFrame, error) {
	f, err := d.Frame(ctx)
	if err != nil {
		return f, err
	}
	if !slices.Contains(f.Neighbors, to) {
		return f, errors.New("no connecting channel")
	}
	f.At = to
	if f.log[to] == '.' {
		code := strings.ToLower(f.Points[to].native)
		if f.plan != "" {
			code, f.plan = f.plan[:1], f.plan[1:]
		}
		f.log = f.log[:to] + code + f.log[to+1:]
	}
	return d.save(ctx, f)
}

// Queue rejects stale plans and saves at most the remaining unexplored sites.
func (d *Dive) Queue(ctx context.Context, codes string, seen int) (DiveFrame, error) {
	f, err := d.Frame(ctx)
	if err != nil {
		return f, err
	}
	if f.Seen != seen || f.Seen >= 25 || f.plan != "" || len(codes) != 4 || !validCodes(codes) {
		return f, errors.New("plan invalid or discoveries changed")
	}
	f.plan = codes[:min(4, 25-seen)]
	return d.save(ctx, f)
}

type diveDirector struct {
	sync.RWMutex
	local    bool
	model    string
	generate func(context.Context, string) (*heimdall.ActionResult, error)
}

func (d *diveDirector) set(fn func(context.Context, string) (*heimdall.ActionResult, error)) {
	d.Lock()
	defer d.Unlock()
	d.generate = fn
}

// PlanDive requests one constrained hand from the configured chat model.
func (h *Host) PlanDive(ctx context.Context, f DiveFrame) (string, error) {
	if f.Remaining != 0 || f.Seen >= 25 || len(f.Points) != 25 || f.At < 0 || f.At >= 25 {
		return "", errors.New("no new plan needed")
	}
	here := f.Points[f.At]
	prompt := fmt.Sprintf("You are the reef game master. At %.30s, depth %d m, %d of 25 sites explored. Encounters by site: %s (. unknown). Choose a varied sequence for four discoveries, favor unseen species. M manta ray, R reef fish, J jellyfish, T turtle. Reply ONLY with four uppercase letters, e.g. JTRM.", here.Site, -here.Y, f.Seen, strings.ToUpper(f.log))
	s, err := h.director.complete(ctx, prompt)
	if err != nil {
		return "", err
	}
	if len(s) != 4 || !validCodes(s) {
		return "", errors.New("model returned an invalid sequence. Procedural exploration is still active")
	}
	return s, nil
}

func (d *diveDirector) complete(ctx context.Context, prompt string) (string, error) {
	d.RLock()
	generate := d.generate
	d.RUnlock()
	if generate == nil {
		return "", errors.New("configure a chat model first")
	}
	if d.local {
		prompt = heimdall.BuildModelPrompt(d.model, []heimdall.ChatMessage{{Role: "user", Content: prompt}}, false)
	}
	ctx, cancel := context.WithTimeout(ctx, 30*time.Second)
	defer cancel()
	result, err := generate(ctx, prompt)
	if err != nil || result == nil || !result.Success {
		return "", errors.New("chat model unavailable. Procedural exploration is still active")
	}
	s := result.Message
	if i := strings.LastIndex(s, "</think>"); i >= 0 {
		s = s[i+8:]
	}
	s = strings.TrimSpace(s)
	return s, nil
}

// Contact represents one scannable population at a waypoint.
type Contact struct {
	Name, Kind, Rank string
	CM               int
	Scanned          bool
}

func (p DivePoint) contacts(special int, bits string) []Contact {
	// Shared tropical reef shelf. Depth and population determine stable local sizes.
	n := -p.Y + p.Shoal
	name, size := "Blue tang", 15+n%16
	switch p.Species {
	case "M":
		name, size = "Reef manta", 180+n*8
	case "J":
		name, size = "Moon jelly", 12+n%24
	case "T":
		name, size = "Green turtle", 45+n*2
	}
	plant := "Sea lettuce"
	if p.Site == "Seagrass bay" {
		plant = "Turtle grass"
	} else if p.Y < -18 {
		plant = "Red fan algae"
	}
	life := []Contact{
		{Name: name, Kind: p.Species, CM: size},
		{Name: "Reef barracuda", Kind: "P", CM: 65 + n*2},
		{Name: "Silver sprat", Kind: "B", CM: 6 + n%9},
		{Name: plant, Kind: "F", CM: 24 + n},
	}
	for i := range life {
		l := &life[i]
		l.Scanned = bits[i] == '1'
		l.Rank = "Common"
		if special == i {
			l.Rank = "Rare"
			l.Name = "Opaline " + strings.ToLower(l.Name)
			if i == 0 {
				l.Rank = "Legendary"
				l.Name = "Prismatic " + strings.ToLower(name)
			}
		}
	}
	return life
}

// Scan records a tap only if it still points at the active waypoint.
func (d *Dive) Scan(ctx context.Context, slot, index int) (DiveFrame, error) {
	f, err := d.Frame(ctx)
	if err != nil {
		return f, err
	}
	if slot != f.At || index < 0 || index >= len(f.Points[slot].Life) {
		return f, errors.New("contact out of range")
	}
	i := slot*4 + index
	if f.scans[i] == '1' {
		return f, nil
	}
	f.scans = f.scans[:i] + "1" + f.scans[i+1:]
	return d.save(ctx, f)
}

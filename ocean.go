package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"math"
	"math/rand/v2"
	"os"
	"path/filepath"
	"strings"

	"github.com/orneryd/nornicdb/pkg/storage"
)

// Ocean stores versioned patches in a dedicated save database. The bridge
// serializes mutations. No frame tick enumerates nodes or performs a search.
type Ocean struct {
	db    *storage.BadgerEngine
	store storage.Engine
	seed  uint64
}

// Pilot is the checkpoint in meters, positive depth down, north toward -Z.
type Pilot struct {
	Completed        bool
	X, Z, Depth, Yaw float64
	Tracking         bool
	SourceX, SourceZ int
}

// Specimen encodes a stable template, proportions and palette for the renderer.
type Specimen struct {
	Contact
	Variant     int
	Hue         float64
	X, Z, Depth float64
}

// OceanTile is a 64 m patch with shared 8 m boundary samples.
type OceanTile struct {
	X, Z, Seed int
	Habitat    string
	Floor      [81]float64
	Life       []Specimen
	Drive      *Logbook
}

// Logbook links a recovered recorder to a guaranteed population.
type Logbook struct {
	PastOptions                  []string
	X, Z, SourceX, SourceZ, Page int
	Species, Habitat, Text       string
	Options                      []string
	Solved, Recovered            bool
	History                      []string
}

// Contact is the scannable population shared by the sonar and field guide.
type Contact struct {
	Name, Kind, Rank string
	CM               int
	Scanned          bool
}

func tileID(x, z int) storage.NodeID { return storage.NodeID(fmt.Sprintf("patch-%d-%d", x, z)) }

func (o *Ocean) read(ctx context.Context, id storage.NodeID, dst any) error {
	node, err := o.store.GetNode(ctx, id)
	if err != nil {
		return err
	}
	data, ok := node.Properties["state"].(string)
	if !ok {
		return errors.New("invalid ocean record")
	}
	return json.Unmarshal([]byte(data), dst)
}
func (o *Ocean) write(ctx context.Context, id storage.NodeID, label string, value any, newRecord bool) error {
	data, err := json.Marshal(value)
	if err != nil {
		return err
	}
	node := &storage.Node{ID: id, Labels: []string{label}, Properties: map[string]any{"embedding_skipped": "game state", "state": string(data)}}
	if newRecord {
		_, err = o.store.CreateNode(ctx, node)
		return err
	}
	return o.store.UpdateNode(ctx, storage.NodeUpdateRequest{After: node})
}

// openOcean keeps the graph inside its save folder. A missing or corrupt
// save can never be silently replaced by a newly generated world.
func openOcean(ctx context.Context, directory string, seed uint64, create bool) (*Ocean, error) {
	path := filepath.Join(directory, "ocean")
	if create {
		if err := os.MkdirAll(directory, 0700); err != nil {
			return nil, err
		}
		if err := os.Mkdir(path, 0700); err != nil {
			return nil, err
		}
	} else if _, err := os.Stat(filepath.Join(path, "MANIFEST")); err != nil {
		return nil, err
	}
	db, err := storage.NewBadgerEngineWithOptions(storage.BadgerOptions{DataDir: path, LowMemory: true, SyncWrites: true})
	if err != nil {
		return nil, err
	}
	o := &Ocean{db: db, store: storage.NewNamespacedEngine(db, "aegirsodessy"), seed: seed}
	if create {
		err = o.write(ctx, "ocean-v1", "Ocean", seed, true)
		if err == nil {
			err = o.write(ctx, "pilot", "Submersible", Pilot{}, true)
		}
	} else {
		err = o.read(ctx, "ocean-v1", &o.seed)
	}
	if err != nil {
		return nil, errors.Join(err, db.Close())
	}
	return o, nil
}

// Pilot returns the last saved pose and active investigation.
func (o *Ocean) Pilot(ctx context.Context) (Pilot, error) {
	var p Pilot
	err := o.read(ctx, "pilot", &p)
	if err == nil && !p.valid() {
		err = errors.New("invalid pilot position")
	}
	return p, err
}
func (p Pilot) valid() bool {
	return math.Abs(p.X) < 1e12 && math.Abs(p.Z) < 1e12 && p.Depth >= 0 && p.Depth <= 500 && math.Abs(p.Yaw) < 1e10
}

// SavePilot checkpoints only the moving sub, never the surrounding patches.
func (o *Ocean) SavePilot(ctx context.Context, p Pilot) error {
	if !p.valid() {
		return errors.New("invalid pilot position")
	}
	return o.write(ctx, "pilot", "Submersible", p, false)
}

func (o *Ocean) random(x, z int) *rand.Rand {
	return rand.New(rand.NewPCG(o.seed^uint64(x)*0x9e3779b97f4a7c15, uint64(z)*0xbf58476d1ce4e5b9+o.seed))
}

func (o *Ocean) generate(x, z int) OceanTile {
	r := o.random(x, z)
	a := OceanTile{X: x, Z: z, Seed: r.IntN(1 << 30)}
	phase := float64(o.seed%628) / 100
	for i := range a.Floor {
		u, v := float64(x*8+i%9-4), float64(z*8+i/9-4)
		basin := math.Sin(u*0.08) * math.Cos(v*0.061+phase)
		a.Floor[i] = 22 + 155*basin*basin + 6*math.Sin(u*0.28+phase)*math.Cos(v*0.32) + 2*math.Sin(v+u*0.72)
	}
	depth := a.Floor[40]
	habitats := []string{"Crown reef", "Ribbon garden", "Sunken terrace"}
	if depth > 48 {
		habitats = []string{"Glass sponge forest", "Basalt ledge", "Blue canyon"}
	}
	if depth > 105 {
		habitats = []string{"Midnight vents", "Lantern trench", "Ghost ridge"}
	}
	a.Habitat = habitats[r.IntN(len(habitats))]
	// Each four-by-four survey cell has one recorder and a distinct destination.
	// Computing both from the same origin keeps reverse exploration identical.
	bx, bz := x-((x%4+4)%4), z-((z%4+4)%4)
	cell := o.random(bx, bz)
	tx, tz := bx+1+cell.IntN(3), bz+1+cell.IntN(3)
	if x == bx && z == bz {
		a.Drive = &Logbook{SourceX: x, SourceZ: z, X: tx, Z: tz}
	}
	rare := x == tx && z == tz
	type form struct {
		name, kind string
		lo, span   int
	}
	animals := []form{{"wrasse", "fish", 20, 55}, {"reef shark", "hunter", 130, 160}, {"manta", "ray", 240, 320}, {"tang", "fish", 15, 25}, {"moon jelly", "jelly", 25, 65}, {"green turtle", "turtle", 70, 75}}
	if depth > 48 {
		animals = []form{{"lanternfish", "fish", 14, 28}, {"sixgill shark", "hunter", 210, 240}, {"skate", "ray", 90, 130}, {"siphonophore", "jelly", 55, 110}, {"glass squid", "squid", 35, 110}, {"oarfish", "eel", 180, 420}}
	}
	prefixes := []string{"Gilded", "Cobalt", "Dappled", "Opal", "Ember", "Ribbon", "Jade", "Azure", "Silver", "Coral", "Striped", "Starry"}
	for i := 0; i < 18; i++ {
		animal := animals[r.IntN(len(animals))]
		if i == 1 {
			animal = animals[0]
		}
		if i == 2 {
			animal = animals[1]
		}
		if i == 3 {
			animal = animals[2]
		}
		if i == 4 {
			animal = animals[0]
		}
		if i == 5 {
			animal = animals[3]
		}
		if i == 6 && depth > 65 && r.IntN(5) == 0 {
			animal = form{"whale", "whale", 750, 660}
		}
		if i >= 14 {
			animal = form{"kelp", "flora", 120, 360}
			if depth > 48 {
				animal = form{"tube sponge", "sponge", 60, 170}
			}
		}
		name := prefixes[r.IntN(len(prefixes))] + " " + animal.name
		rank := "Common"
		if i == 0 && rare {
			rank = "Rare"
			if r.IntN(6) == 0 {
				rank = "Legendary"
			}
			name = "Prismatic " + name
		}
		life := Specimen{Contact: Contact{Name: name, Kind: animal.kind, Rank: rank, CM: animal.lo + r.IntN(animal.span)}, Variant: r.IntN(100000), Hue: r.Float64(), X: r.Float64()*48 - 24, Z: r.Float64()*48 - 24, Depth: 3 + r.Float64()*(depth-6)}
		if i == 0 {
			life.X = 0
			life.Z = 0
			life.Depth = math.Min(depth-4, 14)
		}
		if i == 1 {
			life.X = 2
			life.Z = -9
			life.Depth = 3
		}
		switch i {
		case 2:
			life.X, life.Z, life.Depth = -4, -13, 7
		case 3:
			life.X, life.Z, life.Depth = 0, -10, math.Min(10, depth-4)
		case 4:
			life.X, life.Z, life.Depth = 1, -7, depth-4
		case 5:
			life.X, life.Z, life.Depth = -5, -7, math.Min(12, depth-5)
		}
		if life.Kind == "whale" {
			life.Depth = 12
		}
		a.Life = append(a.Life, life)
	}
	return a
}

// Tile materializes only missing IDs. A read failure never regenerates a save.
func (o *Ocean) Tile(ctx context.Context, x, z int) (OceanTile, error) {
	var a OceanTile
	id := tileID(x, z)
	err := o.read(ctx, id, &a)
	if errors.Is(err, storage.ErrNotFound) {
		a = o.generate(x, z)
		err = o.write(ctx, id, "OceanTile", a, true)
	}
	if err == nil && (a.X != x || a.Z != z || len(a.Life) != 18) {
		err = errors.New("invalid ocean tile")
	}
	return a, err
}

// Scan permanently identifies a population.
func (o *Ocean) Scan(ctx context.Context, x, z, i int) (OceanTile, error) {
	a, err := o.Tile(ctx, x, z)
	if err != nil {
		return a, err
	}
	if i < 0 || i >= len(a.Life) {
		return a, errors.New("invalid contact")
	}
	if a.Life[i].Scanned {
		return a, nil
	}
	a.Life[i].Scanned = true
	return a, o.write(ctx, tileID(x, z), "OceanTile", a, false)
}

// Recover ensures the destination exists before revealing any coordinates.
func (o *Ocean) Recover(ctx context.Context, x, z int) (Logbook, error) {
	a, err := o.Tile(ctx, x, z)
	if err != nil {
		return Logbook{}, err
	}
	l := a.Drive
	if l == nil {
		return Logbook{}, errors.New("no recorder here")
	}
	target, err := o.Tile(ctx, l.X, l.Z)
	if err != nil {
		return Logbook{}, err
	}
	s := target.Life[0]
	if s.Rank == "Common" {
		return Logbook{}, errors.New("lost survey target")
	}
	if !l.Recovered {
		start := tileID(x, z)
		edge := &storage.Edge{ID: storage.EdgeID("signal-" + string(start)), StartNode: start, EndNode: tileID(l.X, l.Z), Type: "LEADS_TO"}
		if _, err = o.store.GetEdge(ctx, edge.ID); errors.Is(err, storage.ErrNotFound) {
			err = o.store.CreateEdge(ctx, edge)
		}
		if err != nil {
			return Logbook{}, err
		}
		l.Habitat, l.Species, l.Recovered = target.Habitat, s.Name, true
		l.Text = fmt.Sprintf("Hydrophone %06d • %s. The trace returned each time we killed the lights. Find the %s and scan it.", a.Seed%1000000, l.Habitat, l.Species)
		l.Options = []string{"Replay the " + l.Habitat + " transmission", "Analyze the " + s.Name + " echo"}
		err = o.write(ctx, start, "OceanTile", a, false)
	}
	l.Solved = s.Scanned
	return *l, err
}

// narrationPrompt asks only for prose. Navigation, discoveries and rewards stay in code.
func narrationPrompt(l Logbook) string {
	return fmt.Sprintf("Write the next fragment of a submarine mystery (%d,%d), page %d. The confirmed sighting is %s in %s. Scanned: %t. Prior log: %.380s. Avoid repeating it. Output ONE vivid short first-person log sentence and TWO distinct new follow-up questions separated by | like: I heard a song.|Who sang?|What changed? No directions, numbers, markdown or coordinates.", l.SourceX, l.SourceZ, l.Page+1, l.Species, l.Habitat, l.Solved, l.Text)

}

// Record commits a valid branch only against the exact page that requested it.
func (o *Ocean) Record(ctx context.Context, previous Logbook, text string) (Logbook, error) {
	a, err := o.Tile(ctx, previous.SourceX, previous.SourceZ)
	if err != nil {
		return Logbook{}, err
	}
	l := a.Drive
	if l == nil || !l.Recovered || previous.Page != l.Page {
		return Logbook{}, errors.New("recorder changed")
	}
	parts := strings.Split(text, "|")
	if len(parts) != 3 {
		return *l, errors.New("incomplete transmission")
	}
	for i, p := range parts {
		p = strings.TrimSpace(p)
		if len(p) < 4 || len(p) > 360 || strings.ContainsAny(p, "\n<>0123456789") || (i > 0 && (!strings.HasSuffix(p, "?") || len(p) > 110)) {
			return *l, errors.New("unclear transmission")
		}
		for _, old := range append(append(append([]string{l.Text}, l.Options...), l.History...), l.PastOptions...) {
			if strings.EqualFold(old, p) {
				return *l, errors.New("repeated transmission")
			}
		}
		parts[i] = p
	}
	if strings.EqualFold(parts[1], parts[2]) {
		return *l, errors.New("duplicate choices")
	}
	l.PastOptions = append(l.PastOptions, l.Options...)
	l.History = append(l.History, l.Text)
	l.Page++
	l.Text, l.Options = parts[0], parts[1:]
	l.Solved = previous.Solved
	return *l, o.write(ctx, tileID(a.X, a.Z), "OceanTile", a, false)
}

// Fragment decodes a local branch without invoking a provider.
func (l Logbook) Fragment(choice int) string {
	voices := []string{"the pilot", "the engineer", "our lookout", "the cartographer", "the biologist", "the radio operator", "the last diver"}
	objects := []string{"amber lens", "silent beacon", "flooded hold", "fractured shell", "sunken bell", "crystal arch", "broken tether", "blue flare", "drifting mask", "second echo", "sealed hatch"}
	n := l.Page + (l.SourceX*31+l.SourceZ*17)%77 + 77
	who := voices[n%len(voices)]
	what := objects[n%len(objects)]
	line := "A strip of tape shows " + who + " following the " + what + "."
	if choice == 1 {
		line = "On the spectrogram, " + who + " marked a pulse beside the " + what + "."
	}
	tag := ""
	for page := l.Page / 77; page > 0; page /= 26 {
		tag += string(rune('A' + page%26))
	}
	if tag != "" {
		tag = " on tape " + tag
		line += " Tape " + strings.TrimPrefix(tag, " on tape ") + "."
	}
	return line + "|Why did " + who + " follow the " + what + tag + "?|What did " + who + " hear beside the " + what + tag + "?"
}

// The native bridge for Ægir’s Odessy owns one open save. No HTTP server, vector search,
// or model runtime is needed to play.
package main

/*
#include <stdlib.h>
*/
import "C"
import (
	"context"
	"encoding/json"
	"errors"
	"path/filepath"
	"sync"
	"unsafe"
)

type request struct {
	Op, Directory, Text string
	Seed                uint64
	X, Z, Index         int
	Page                *int
	Pilot               Pilot
}
type response struct {
	Name, ID, Error, Prompt string
	Tiles                   []OceanTile
	Pilot                   *Pilot
	Log                     *Logbook
}
type session struct {
	mu        sync.Mutex
	directory string
	ocean     *Ocean
}

var active session

func (s *session) execute(q request, r *response) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	ctx := context.Background()
	dir := filepath.Clean(q.Directory)
	if !filepath.IsAbs(dir) || dir == "/" {
		return errors.New("invalid save folder")
	}
	r.Name, r.ID = filepath.Base(dir), filepath.Base(dir)
	if q.Op == "close" && s.ocean == nil {
		return nil
	}
	if q.Op == "create" || q.Op == "resume" {
		if s.ocean != nil {
			return errors.New("close the current voyage first")
		}
		o, err := openOcean(ctx, dir, q.Seed, q.Op == "create")
		if err != nil {
			return err
		}
		p, err := o.Pilot(ctx)
		if err != nil {
			return errors.Join(err, o.db.Close())
		}
		s.directory, s.ocean = dir, o
		r.Pilot = &p
		return nil
	}
	o := s.ocean
	if o == nil || s.directory != dir {
		return errors.New("voyage is not open")
	}
	switch q.Op {
	case "close":
		s.ocean = nil
		s.directory = ""
		return o.db.Close()
	case "save":
		return o.SavePilot(ctx, q.Pilot)
	case "patch":
		for dz := -1; dz <= 1; dz++ {
			for dx := -1; dx <= 1; dx++ {
				tile, err := o.Tile(ctx, q.X+dx, q.Z+dz)
				if err != nil {
					return err
				}
				r.Tiles = append(r.Tiles, tile)
			}
		}
		return nil
	case "scan":
		a, e := o.Scan(ctx, q.X, q.Z, q.Index)
		r.Tiles = []OceanTile{a}
		return e
	case "recover", "prompt", "reply", "offline":
		log, err := o.Recover(ctx, q.X, q.Z)
		if err != nil {
			return err
		}
		r.Log = &log
		if q.Op == "recover" {
			return nil
		}
		if q.Index < 0 || q.Index >= len(log.Options) {
			return errors.New("invalid transmission")
		}
		switch q.Op {
		case "prompt":
			prompt := log
			prompt.Text = log.Options[q.Index] + " — " + log.Text
			r.Prompt = narrationPrompt(prompt)
			return nil
		case "reply":
			if q.Page == nil || *q.Page != log.Page {
				return errors.New("recorder changed")
			}
		case "offline":
			q.Text = log.Fragment(q.Index)
		}
		log, err = o.Record(ctx, log, q.Text)
		return err
	default:
		return errors.New("unknown sub command")
	}
}

func (s *session) handle(data []byte) string {
	var q request
	var r response
	err := json.Unmarshal(data, &q)
	if err == nil {
		err = s.execute(q, &r)
	}
	if err != nil {
		r.Error = err.Error()
	}
	b, _ := json.Marshal(r)
	return string(b)
}

// NornicOcean runs a single JSON request and returns an owned UTF-8 response.
//
//export NornicOcean
func NornicOcean(input *C.char) *C.char {
	return C.CString(active.handle([]byte(C.GoString(input))))
}

// NornicFreeString releases a response from NornicOcean.
//
//export NornicFreeString
func NornicFreeString(p *C.char) { C.free(unsafe.Pointer(p)) }

func main() {}

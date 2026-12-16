package main

import (
	"encoding/json"
	"math"
	"path/filepath"
	"testing"

	"github.com/stretchr/testify/require"
)

func TestBridgeVoyages(t *testing.T) {
	var s session
	a, b, c := t.TempDir(), t.TempDir(), t.TempDir()
	send := func(q request, ok bool) response {
		t.Helper()
		data, err := json.Marshal(q)
		require.NoError(t, err)
		var r response
		require.NoError(t, json.Unmarshal([]byte(s.handle(data)), &r))
		if ok {
			require.Empty(t, r.Error)
		} else {
			require.NotEmpty(t, r.Error)
		}
		return r
	}
	defer func() {
		if s.ocean != nil {
			s.ocean.db.Close()
		}
	}()
	send(request{Op: "create", Directory: "relative"}, false)
	send(request{Op: "resume", Directory: a}, false)
	seed := uint64(math.MaxUint64)
	start := send(request{Op: "create", Directory: a, Seed: seed}, true)
	require.Equal(t, &Pilot{}, start.Pilot)
	send(request{Op: "create", Directory: b}, false)
	send(request{Op: "close", Directory: b}, false)
	send(request{Op: "patch", Directory: b}, false)
	send(request{Op: "unsupported", Directory: a}, false)
	original := send(request{Op: "patch", Directory: a}, true)
	require.Len(t, original.Tiles, 9)
	require.False(t, original.Tiles[4].Life[0].Scanned)
	require.True(t, send(request{Op: "scan", Directory: a}, true).Tiles[0].Life[0].Scanned)
	p := Pilot{Depth: 5, X: 6, Z: 1, Yaw: 0.7}
	send(request{Op: "save", Directory: a, Pilot: p}, true)
	send(request{Op: "prompt", Directory: a, Index: 99}, false)
	prompt := send(request{Op: "prompt", Directory: a, Index: 1}, true)
	require.Contains(t, prompt.Prompt, prompt.Log.Options[1])
	q := request{Op: "reply", Directory: a, Index: 1, Text: "We sighted a fin.|What happened?|Why did it flee?"}
	send(q, false)
	q.Page = &prompt.Log.Page
	require.Equal(t, 1, send(q, true).Log.Page)
	send(q, false)
	require.Equal(t, 2, send(request{Op: "offline", Directory: a}, true).Log.Page)
	send(request{Op: "close", Directory: a}, true)
	send(request{Op: "close", Directory: a}, true)
	send(request{Op: "create", Directory: a, Seed: 1}, false)
	send(request{Op: "create", Directory: b, Seed: seed}, true)
	second := send(request{Op: "patch", Directory: b}, true)
	require.Equal(t, original.Tiles, second.Tiles)
	send(request{Op: "close", Directory: b}, true)
	send(request{Op: "create", Directory: c, Seed: 0}, true)
	third := send(request{Op: "patch", Directory: c}, true)
	require.NotEqual(t, original.Tiles[4].Floor, third.Tiles[4].Floor)
	send(request{Op: "close", Directory: c}, true)
	saved := send(request{Op: "resume", Directory: a}, true)
	require.Equal(t, &p, saved.Pilot)
	require.Equal(t, seed, s.ocean.seed)
	require.True(t, send(request{Op: "patch", Directory: a}, true).Tiles[4].Life[0].Scanned)
	require.Equal(t, 2, send(request{Op: "recover", Directory: a}, true).Log.Page)
	send(request{Op: "close", Directory: a}, true)
}

func TestBridgeCorruptPilotReleasesDatabase(t *testing.T) {
	dir := filepath.Join(t.TempDir(), "slot")
	o, e := openOcean(t.Context(), dir, 42, true)
	require.NoError(t, e)
	require.NoError(t, o.write(t.Context(), "pilot", "Submersible", Pilot{Depth: -1}, false))
	require.NoError(t, o.db.Close())
	var s session
	require.ErrorContains(t, s.execute(request{Op: "resume", Directory: dir}, &response{}), "invalid pilot")
	require.Nil(t, s.ocean)
	reopened, e := openOcean(t.Context(), dir, 0, false)
	require.NoError(t, e)
	require.NoError(t, reopened.db.Close())
}

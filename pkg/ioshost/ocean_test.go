package ioshost

import (
	"context"
	"errors"
	"github.com/orneryd/nornicdb/pkg/heimdall"
	"github.com/stretchr/testify/require"
	"strings"
	"testing"
)

func TestOcean(t *testing.T) {
	dir := t.TempDir()
	ctx := t.Context()
	start := func() *Host {
		h, e := Start(dir, "test-password-123", 0)
		require.NoError(t, e)
		return h
	}
	h := start()
	defer func() { h.Stop() }()
	o, e := h.NewOcean(ctx)
	require.NoError(t, e)
	status := h.db.GetDatabaseSearchStatus(o.Name)
	require.False(t, status.VectorEnabled || status.BM25Enabled)
	require.True(t, h.db.GetDatabaseSearchStatus("nornic").BM25Enabled)
	_, e = h.ResumeOcean(o.Name, "invalid")
	require.Error(t, e)
	_, e = h.ResumeDive(o.Name, o.ID)
	require.Error(t, e)
	p, e := o.Pilot(ctx)
	require.NoError(t, e)
	require.Zero(t, p.Depth)
	a, e := o.Tile(ctx, 0, 0)
	require.NoError(t, e)
	require.NotNil(t, a.Drive)
	b, e := o.Tile(ctx, -1, 0)
	require.NoError(t, e)
	for i := range 9 {
		require.Equal(t, a.Floor[9*i], b.Floor[9*i+8])
	}
	_, e = o.Scan(ctx, 0, 0, 99)
	require.Error(t, e)
	a, e = o.Scan(ctx, 0, 0, 0)
	require.NoError(t, e)
	require.True(t, a.Life[0].Scanned)
	clue, e := o.Recover(ctx, 0, 0)
	require.NoError(t, e)
	require.NotEmpty(t, clue.Text)
	target, e := o.Tile(ctx, clue.X, clue.Z)
	require.NoError(t, e)
	require.Equal(t, target.Life[0].Name, clue.Species)
	require.NotEqual(t, "Common", target.Life[0].Rank)
	calls := 0
	h.director.set(func(_ context.Context, prompt string) (*heimdall.ActionResult, error) {
		calls++
		require.Contains(t, prompt, clue.Species)
		if calls == 1 {
			return nil, errors.New("offline")
		}
		return &heimdall.ActionResult{Success: true, Message: "A pale fin rose at dawn.|What stirred the silt?|Who saw it first?"}, nil
	})
	_, e = h.Narrate(ctx, clue)
	require.Error(t, e)
	tale, e := h.Narrate(ctx, clue)
	require.NoError(t, e)
	clue, e = o.Record(ctx, clue, tale)
	require.NoError(t, e)
	require.True(t, strings.Contains(clue.Text, "pale fin"))
	_, e = o.Record(ctx, clue, tale)
	require.Error(t, e)
	p.X = -32000.25
	p.Z = 190000.125
	p.Depth = 3
	p.Yaw = 2.5
	require.NoError(t, o.SavePilot(ctx, p))
	distant, e := o.Tile(ctx, -501, 2968)
	require.NoError(t, e)
	require.NoError(t, h.Stop())
	h = start()
	o, e = h.ResumeOcean(o.Name, o.ID)
	require.NoError(t, e)
	status = h.db.GetDatabaseSearchStatus(o.Name)
	require.False(t, status.VectorEnabled || status.BM25Enabled)
	got, e := o.Pilot(ctx)
	require.NoError(t, e)
	require.Equal(t, p, got)
	for _, original := range []OceanTile{target, distant} {
		saved, e := o.Tile(ctx, original.X, original.Z)
		require.NoError(t, e)
		require.Equal(t, original, saved)
	}
	again, e := o.Recover(ctx, 0, 0)
	require.NoError(t, e)
	require.Equal(t, clue, again)
	a, e = o.Tile(ctx, 0, 0)
	require.NoError(t, e)
	require.True(t, a.Life[0].Scanned)
	_, e = o.Scan(ctx, target.X, target.Z, 0)
	require.NoError(t, e)
	again, e = o.Recover(ctx, 0, 0)
	require.NoError(t, e)
	require.True(t, again.Solved)
	require.Equal(t, 2, calls)
	require.NoError(t, o.Delete(ctx))
}

func TestOceanSeamsAndSignals(t *testing.T) {
	o := Ocean{seed: 421}
	for x := -12; x <= 12; x++ {
		for z := -12; z <= 12; z++ {
			a := o.generate(x, z)
			east, south := o.generate(x+1, z), o.generate(x, z+1)
			for i := range 9 {
				require.Equal(t, a.Floor[9*i+8], east.Floor[9*i])
				require.Equal(t, a.Floor[i+72], south.Floor[i])
			}
			if x%4 == 0 && z%4 == 0 {
				require.NotNil(t, a.Drive)
				target := o.generate(a.Drive.X, a.Drive.Z)
				require.Contains(t, []string{"Rare", "Legendary"}, target.Life[0].Rank)
				require.Equal(t, target, o.generate(a.Drive.X, a.Drive.Z))
			} else {
				require.Nil(t, a.Drive)
			}
		}
	}
}

func TestOceanDialogueAndReadFailures(t *testing.T) {
	ctx := t.Context()
	h, e := Start(t.TempDir(), "test-password-123", 0)
	require.NoError(t, e)
	defer h.Stop()
	o, e := h.NewOcean(ctx)
	require.NoError(t, e)
	_, e = o.Recover(ctx, -1, 1)
	require.Error(t, e)
	require.Error(t, o.SavePilot(ctx, Pilot{Depth: -1}))
	a, e := o.Tile(ctx, -4, -8)
	require.NoError(t, e)
	target, e := o.Tile(ctx, a.Drive.X, a.Drive.Z)
	require.NoError(t, e)
	l, e := o.Recover(ctx, a.X, a.Z)
	require.NoError(t, e)
	require.Equal(t, target.Life[0].Name, l.Species)
	first := l
	for _, bad := range []string{"", "One fragment|Test?|Test?", "Go to 45|What if?|Which ship?"} {
		_, e = o.Record(ctx, l, bad)
		require.Error(t, e)
	}
	for i := 0; i < 90; i++ {
		l, e = o.Record(ctx, l, l.Fragment(i%2))
		require.NoError(t, e)
		require.Equal(t, i+1, l.Page)
	}
	_, e = o.Record(ctx, first, first.Fragment(0))
	require.Error(t, e)
	require.NoError(t, o.write(ctx, tileID(5, 5), "OceanTile", OceanTile{}, true))
	_, e = o.Tile(ctx, 5, 5)
	require.Error(t, e)
	_, e = o.Scan(ctx, 5, 5, 0)
	require.Error(t, e)
	_, e = o.Recover(ctx, 5, 5)
	require.Error(t, e)
}

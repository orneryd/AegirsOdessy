package ioshost

import (
	"context"
	"github.com/orneryd/nornicdb/pkg/heimdall"
	"github.com/stretchr/testify/require"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
)

func TestDive(t *testing.T) {
	ctx := t.Context()
	dir := t.TempDir()
	h, err := Start(dir, "test-password-123", 0)
	require.NoError(t, err)
	defer func() { h.Stop() }()
	d, err := h.NewDive(ctx)
	require.NoError(t, err)
	_, err = h.ResumeTour(d.Name, d.ID)
	require.Error(t, err)
	_, err = h.ResumeDive(d.Name, "wrong")
	require.Error(t, err)
	f, err := d.Frame(ctx)
	require.NoError(t, err)
	require.Len(t, f.Points, 25)
	require.ElementsMatch(t, []int{7, 11, 13, 17}, f.Neighbors)
	require.Equal(t, 1, f.Seen)
	_, err = d.Move(ctx, 0)
	require.Error(t, err)
	_, err = h.PlanDive(ctx, f)
	require.Error(t, err)
	calls := 0
	reply := "MRTJ and more"
	h.director.set(func(_ context.Context, p string) (*heimdall.ActionResult, error) {
		calls++
		require.Contains(t, p, f.Points[12].Site)
		return &heimdall.ActionResult{Success: true, Message: reply}, nil
	})
	_, err = h.PlanDive(ctx, f)
	require.Error(t, err)
	reply = "<think>reef</think>\nMRTJ"
	codes, err := h.PlanDive(ctx, f)
	require.NoError(t, err)
	require.Equal(t, "MRTJ", codes)
	_, err = d.Queue(ctx, "XYZ!", f.Seen)
	require.Error(t, err)
	f, err = d.Queue(ctx, codes, f.Seen)
	require.NoError(t, err)
	_, err = h.PlanDive(ctx, f)
	require.Error(t, err)
	for i, slot := range []int{7, 12, 7, 6, 5, 0, 1} {
		f, err = d.Move(ctx, slot)
		require.NoError(t, err)
		require.Equal(t, slot, f.At)
		require.Equal(t, []int{3, 3, 3, 2, 1, 0, 0}[i], f.Remaining)
		if i == 1 {
			f, err = d.Scan(ctx, slot, 3)
			require.NoError(t, err)
			require.True(t, f.Points[slot].Life[3].Scanned)
			require.Equal(t, 3, f.Remaining)
			require.NoError(t, h.Stop())
			h, err = Start(dir, "test-password-123", 0)
			require.NoError(t, err)
			d, err = h.ResumeDive(d.Name, d.ID)
			require.NoError(t, err)
			got, err := d.Frame(ctx)
			require.NoError(t, err)
			require.Equal(t, f, got)
		}
	}
	require.Equal(t, 2, calls)
	require.Equal(t, "M", f.Points[7].Species)
	require.Equal(t, "J", f.Points[0].Species)
	require.False(t, f.Points[1].Planned)
	_, err = d.Queue(ctx, codes, 1)
	require.Error(t, err)
	require.NoError(t, d.Delete(ctx))
	_, err = d.Frame(ctx)
	require.Error(t, err)
}

func TestDiveProvider(t *testing.T) {
	var calls atomic.Int32
	upstream := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		b, _ := io.ReadAll(r.Body)
		if strings.Contains(string(b), "reef game master") {
			calls.Add(1)
		}
		w.Header().Set("Content-Type", "application/json")
		_, _ = io.WriteString(w, `{"choices":[{"message":{"role":"assistant","content":"TMRJ"},"finish_reason":"stop"}]}`)
	}))
	defer upstream.Close()
	h, err := StartWithOptions(t.TempDir(), "test-password-123", 0, Options{Provider: "openai", Model: "test-model", APIURL: upstream.URL, APIKey: "test-key"})
	require.NoError(t, err)
	defer h.Stop()
	d, err := h.NewDive(t.Context())
	require.NoError(t, err)
	f, err := d.Frame(t.Context())
	require.NoError(t, err)
	require.Zero(t, calls.Load())
	codes, err := h.PlanDive(t.Context(), f)
	require.NoError(t, err)
	_, err = d.Queue(t.Context(), codes, f.Seen)
	require.NoError(t, err)
	for _, pos := range []int{11, 10, 11, 16, 21, 22} {
		f, err = d.Move(t.Context(), pos)
		require.NoError(t, err)
	}
	require.Equal(t, "T", f.Points[11].Species)
	require.Equal(t, int32(1), calls.Load())
}

func TestDiveEcology(t *testing.T) {
	h, e := Start(t.TempDir(), "test-password-123", 0)
	require.NoError(t, e)
	defer h.Stop()
	ctx := t.Context()
	d, e := h.NewDive(ctx)
	require.NoError(t, e)
	f, e := d.Frame(ctx)
	require.NoError(t, e)
	_, e = d.Scan(ctx, 0, 0)
	require.Error(t, e)
	_, e = d.Scan(ctx, 12, 4)
	require.Error(t, e)
	ranks := map[string]int{}
	for y := range 5 {
		for x := range 5 {
			slot := 5*y + x
			if y%2 == 1 {
				slot = 5*y + 4 - x
			}
			for f.At != slot {
				next := f.At
				switch {
				case next/5 > slot/5:
					next -= 5
				case next/5 < slot/5:
					next += 5
				case next > slot:
					next--
				default:
					next++
				}
				f, e = d.Move(ctx, next)
				require.NoError(t, e)
			}
			life := f.Points[slot].Life
			require.Len(t, life, 4)
			require.Greater(t, life[1].CM, life[2].CM)
			for i, l := range life {
				require.False(t, l.Scanned)
				ranks[l.Rank]++
				f, e = d.Scan(ctx, slot, i)
				require.NoError(t, e)
				require.True(t, f.Points[slot].Life[i].Scanned)
			}
		}
	}
	require.Equal(t, map[string]int{"Common": 96, "Rare": 3, "Legendary": 1}, ranks)
	require.Equal(t, 25, f.Seen)
	for _, p := range f.Points {
		for _, l := range p.Life {
			require.True(t, l.Scanned)
		}
	}
}

func TestDiveOfflineAndDamagedSave(t *testing.T) {
	ctx := t.Context()
	h, err := Start(t.TempDir(), "test-password-123", 0)
	require.NoError(t, err)
	defer h.Stop()
	d, err := h.NewDive(ctx)
	require.NoError(t, err)
	f, err := d.Scan(ctx, center, 1)
	require.NoError(t, err)
	again, err := d.Scan(ctx, center, 1)
	require.NoError(t, err)
	require.Equal(t, f, again)
	h.director = &diveDirector{local: true, model: "Qwen3.gguf"}
	h.director.set(func(ctx context.Context, p string) (*heimdall.ActionResult, error) {
		require.Contains(t, p, "reef game master")
		_, ok := ctx.Deadline()
		require.True(t, ok)
		return nil, context.DeadlineExceeded
	})
	_, err = h.PlanDive(ctx, f)
	require.ErrorContains(t, err, "unavailable")
	_, err = d.executor.Execute(ctx, "MATCH (l:DiveLog) SET l.scans='truncated' RETURN l.scans", nil)
	require.NoError(t, err)
	_, err = d.Move(ctx, 11)
	require.ErrorIs(t, err, invalidReef)
	_, err = d.Scan(ctx, 12, 1)
	require.ErrorIs(t, err, invalidReef)
	_, err = d.Queue(ctx, "MRJT", 1)
	require.ErrorIs(t, err, invalidReef)
	_, err = d.executor.Execute(ctx, "MATCH (l:DiveLog) SET l.position=99 RETURN l.position", nil)
	require.NoError(t, err)
	_, err = d.Frame(ctx)
	require.ErrorIs(t, err, invalidReef)
	require.NoError(t, d.Delete(ctx))
}

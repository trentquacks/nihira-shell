package clip

import (
	"bytes"
	"context"
	"encoding/binary"
	"encoding/json"
	"image"
	"image/color"
	"image/jpeg"
	"image/png"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"
)

func makeTestPNG(t *testing.T, w, h int, c color.RGBA) []byte {
	t.Helper()
	img := image.NewRGBA(image.Rect(0, 0, w, h))
	for y := 0; y < h; y++ {
		for x := 0; x < w; x++ {
			img.SetRGBA(x, y, c)
		}
	}
	var buf bytes.Buffer
	if err := png.Encode(&buf, img); err != nil {
		t.Fatal(err)
	}
	return buf.Bytes()
}

func makeTestJPEG(t *testing.T, w, h int) []byte {
	t.Helper()
	img := image.NewRGBA(image.Rect(0, 0, w, h))
	var buf bytes.Buffer
	if err := jpeg.Encode(&buf, img, &jpeg.Options{Quality: 75}); err != nil {
		t.Fatal(err)
	}
	return buf.Bytes()
}

func makeTestWebPHeaderVP8X(w, h int) []byte {
	buf := make([]byte, 30)
	copy(buf[0:4], "RIFF")
	binary.LittleEndian.PutUint32(buf[4:8], 22)
	copy(buf[8:12], "WEBP")
	copy(buf[12:16], "VP8X")
	binary.LittleEndian.PutUint32(buf[16:20], 10)
	wm1 := uint32(w - 1)
	hm1 := uint32(h - 1)
	buf[24] = byte(wm1)
	buf[25] = byte(wm1 >> 8)
	buf[26] = byte(wm1 >> 16)
	buf[27] = byte(hm1)
	buf[28] = byte(hm1 >> 8)
	buf[29] = byte(hm1 >> 16)
	return buf
}

func TestStoreTextDedupAndBump(t *testing.T) {
	st := NewStore(t.TempDir(), 50)

	// Empty / whitespace ignored
	if changed, err := st.StoreText("   \n\t "); err != nil || changed {
		t.Fatalf("expected whitespace ignored, got changed=%v err=%v", changed, err)
	}

	// Store text, URL, and code
	if changed, err := st.StoreText("hello world"); err != nil || !changed {
		t.Fatalf("StoreText 1 failed: %v %v", changed, err)
	}
	if changed, err := st.StoreText("https://example.com/docs"); err != nil || !changed {
		t.Fatalf("StoreText 2 failed: %v %v", changed, err)
	}
	if changed, err := st.StoreText("func main() {\n\treturn\n}"); err != nil || !changed {
		t.Fatalf("StoreText 3 failed: %v %v", changed, err)
	}

	// Storing current top item again is a pure no-op
	if changed, err := st.StoreText("func main() {\n\treturn\n}"); err != nil || changed {
		t.Fatalf("expected duplicate top item to be no-op, got changed=%v err=%v", changed, err)
	}

	// Re-storing older item bumps it to top without duplicating
	if changed, err := st.StoreText("hello world"); err != nil || !changed {
		t.Fatalf("expected older duplicate to bump, got changed=%v err=%v", changed, err)
	}

	entries, err := st.List("", 20)
	if err != nil {
		t.Fatal(err)
	}
	if len(entries) != 3 {
		t.Fatalf("expected 3 deduplicated entries, got %d: %+v", len(entries), entries)
	}
	if entries[0].Preview != "hello world" {
		t.Fatalf("expected bumped entry at index 0, got %+v", entries[0])
	}
	if !entries[1].IsCode || !strings.Contains(entries[1].Meta, "3 lines") {
		t.Fatalf("expected code entry at index 1, got %+v", entries[1])
	}
	if !entries[2].IsURL || !strings.HasPrefix(entries[2].Meta, "URL") {
		t.Fatalf("expected URL entry at index 2, got %+v", entries[2])
	}

	// Verify file permissions are private (0600 / 0700)
	info, err := os.Stat(st.HistoryPath())
	if err != nil {
		t.Fatal(err)
	}
	if info.Mode().Perm() != 0o600 {
		t.Fatalf("expected 0600 permissions on history.json, got %o", info.Mode().Perm())
	}
}

func TestStoreImageDimensionsPermsAndDeleteCleanup(t *testing.T) {
	st := NewStore(t.TempDir(), 50)

	pngBytes := makeTestPNG(t, 320, 180, color.RGBA{R: 130, G: 170, B: 255, A: 255})
	if changed, err := st.StoreImage(pngBytes, "image/png"); err != nil || !changed {
		t.Fatalf("StoreImage PNG failed: %v %v", changed, err)
	}
	jpgBytes := makeTestJPEG(t, 640, 360)
	if changed, err := st.StoreImage(jpgBytes, "image/jpeg"); err != nil || !changed {
		t.Fatalf("StoreImage JPEG failed: %v %v", changed, err)
	}
	webpBytes := makeTestWebPHeaderVP8X(1920, 1080)
	if changed, err := st.StoreImage(webpBytes, "image/webp"); err != nil || !changed {
		t.Fatalf("StoreImage WebP failed: %v %v", changed, err)
	}

	// Oversized image rejected cleanly
	huge := make([]byte, MaxImageBytes+1)
	if changed, err := st.StoreImage(huge, "image/png"); err != nil || changed {
		t.Fatalf("expected oversized image rejected, got changed=%v err=%v", changed, err)
	}

	entries, err := st.List("", 10)
	if err != nil || len(entries) != 3 {
		t.Fatalf("expected 3 image entries, got %d (%v)", len(entries), err)
	}
	if !strings.Contains(entries[0].Meta, "WEBP · 1920x1080") {
		t.Fatalf("unexpected WebP meta: %+v", entries[0])
	}
	if !strings.Contains(entries[1].Meta, "JPG · 640x360") {
		t.Fatalf("unexpected JPEG meta: %+v", entries[1])
	}
	if !strings.Contains(entries[2].Meta, "PNG · 320x180") {
		t.Fatalf("unexpected PNG meta: %+v", entries[2])
	}

	// Deleting an image entry must remove its backing file from disk
	pngFile := strings.TrimPrefix(entries[2].ImagePath, "file://")
	if _, err := os.Stat(pngFile); err != nil {
		t.Fatalf("expected PNG file to exist before delete: %v", err)
	}
	if removed, err := st.Delete(entries[2].ID); err != nil || !removed {
		t.Fatalf("Delete failed: removed=%v err=%v", removed, err)
	}
	if _, err := os.Stat(pngFile); !os.IsNotExist(err) {
		t.Fatalf("expected PNG file removed on delete, stat err=%v", err)
	}
}

func TestPinEvictionAndClearProtection(t *testing.T) {
	st := NewStore(t.TempDir(), MinMaxItems) // 20

	// Seed an image and pin it
	pinnedImg := makeTestPNG(t, 64, 64, color.RGBA{R: 255, G: 0, B: 0, A: 255})
	if _, err := st.StoreImage(pinnedImg, "image/png"); err != nil {
		t.Fatal(err)
	}
	initial, _ := st.List("", 5)
	pinnedID := initial[0].ID
	pinnedPath := strings.TrimPrefix(initial[0].ImagePath, "file://")

	pinned, err := st.TogglePin(pinnedID)
	if err != nil || !pinned {
		t.Fatalf("TogglePin failed: pinned=%v err=%v", pinned, err)
	}

	// Seed an unpinned image that should get evicted once >20 items are added
	oldImg := makeTestPNG(t, 48, 48, color.RGBA{R: 0, G: 255, B: 0, A: 255})
	if _, err := st.StoreImage(oldImg, "image/png"); err != nil {
		t.Fatal(err)
	}
	mid, _ := st.List("", 5)
	oldImgPath := strings.TrimPrefix(mid[1].ImagePath, "file://")

	// Also plant an orphan file in images/
	orphanPath := filepath.Join(st.ImagesDir(), "orphan.png")
	if err := os.WriteFile(orphanPath, []byte("junk"), 0o600); err != nil {
		t.Fatal(err)
	}

	// Push 22 text entries -> exceeds cap 20 -> must evict oldImg + clean up oldImgPath & orphanPath,
	// while keeping pinnedID at index 0!
	for i := 0; i < 22; i++ {
		if _, err := st.StoreText("entry number " + string(rune('A'+i))); err != nil {
			t.Fatal(err)
		}
	}

	entries, err := st.List("", 50)
	if err != nil {
		t.Fatal(err)
	}
	if len(entries) != MinMaxItems {
		t.Fatalf("expected capped %d entries, got %d", MinMaxItems, len(entries))
	}
	if entries[0].ID != pinnedID || !entries[0].Pinned {
		t.Fatalf("expected pinned entry protected at index 0, got %+v", entries[0])
	}
	if _, err := os.Stat(pinnedPath); err != nil {
		t.Fatalf("pinned image should still exist on disk: %v", err)
	}
	if _, err := os.Stat(oldImgPath); !os.IsNotExist(err) {
		t.Fatalf("evicted image should have been removed from disk")
	}
	if _, err := os.Stat(orphanPath); !os.IsNotExist(err) {
		t.Fatalf("orphan image should have been pruned")
	}

	// Clear unpinned must keep pinned entry intact
	removed, err := st.Clear(false)
	if err != nil || removed != MinMaxItems-1 {
		t.Fatalf("expected Clear(false) to remove %d items, got %d (err=%v)", MinMaxItems-1, removed, err)
	}
	afterClear, _ := st.List("", 50)
	if len(afterClear) != 1 || afterClear[0].ID != pinnedID {
		t.Fatalf("expected only pinned entry left after Clear(false), got %+v", afterClear)
	}

	// Clear(true) removes everything including pinned image file
	removedAll, err := st.Clear(true)
	if err != nil || removedAll != 1 {
		t.Fatalf("expected Clear(true) to remove 1 item, got %d (err=%v)", removedAll, err)
	}
	if _, err := os.Stat(pinnedPath); !os.IsNotExist(err) {
		t.Fatalf("expected pinned image removed after Clear(true)")
	}
}

func TestSelectMimeAndSensitiveGuard(t *testing.T) {
	for _, st := range []string{"sensitive", "nil", "clear", "SENSITIVE"} {
		if !IsSensitiveState(st) {
			t.Fatalf("expected %q treated as sensitive/skip", st)
		}
	}
	if IsSensitiveState("data") || IsSensitiveState("") {
		t.Fatalf("expected data/empty not sensitive")
	}

	// Password manager MIME hint must trigger sensitive skip even when text/plain is offered
	_, _, sens := SelectMime([]string{"text/plain;charset=utf-8", "x-kde-passwordManagerHint"})
	if !sens {
		t.Fatalf("expected x-kde-passwordManagerHint to mark selection sensitive")
	}
	_, _, sens2 := SelectMime([]string{"application/x-kde-passwordManagerHint", "text/plain"})
	if !sens2 {
		t.Fatalf("expected application/x-kde-passwordManagerHint to mark selection sensitive")
	}

	// Browser "Copy Image": text/html + image/png (NO text/plain) -> picks image/png!
	txtM, imgM, sens3 := SelectMime([]string{"text/html", "image/png", "image/jpeg"})
	if sens3 || txtM != "" || imgM != "image/png" {
		t.Fatalf("expected browser image copy to pick image/png only, got txt=%q img=%q sens=%v", txtM, imgM, sens3)
	}

	// Regular text copy with HTML formatting -> prefers text/plain;charset=utf-8
	txtM, imgM, sens4 := SelectMime([]string{"text/html", "text/plain", "text/plain;charset=utf-8"})
	if sens4 || txtM != "text/plain;charset=utf-8" || imgM != "" {
		t.Fatalf("expected text/plain;charset=utf-8, got txt=%q img=%q sens=%v", txtM, imgM, sens4)
	}

	// XWayland fallback -> UTF8_STRING
	txtM, _, _ = SelectMime([]string{"TARGETS", "UTF8_STRING", "STRING"})
	if txtM != "UTF8_STRING" {
		t.Fatalf("expected UTF8_STRING fallback, got %q", txtM)
	}
}

func TestConcurrentFlockSafety(t *testing.T) {
	st := NewStore(t.TempDir(), 100)
	var wg sync.WaitGroup
	for g := 0; g < 6; g++ {
		wg.Add(1)
		go func(worker int) {
			defer wg.Done()
			for i := 0; i < 15; i++ {
				_, err := st.StoreText("worker-" + string(rune('0'+worker)) + "-item-" + string(rune('a'+i)))
				if err != nil {
					t.Errorf("concurrent StoreText error: %v", err)
				}
				if _, err := st.List("", 50); err != nil {
					t.Errorf("concurrent List error: %v", err)
				}
			}
		}(g)
	}
	wg.Wait()

	entries, err := st.List("", 100)
	if err != nil {
		t.Fatal(err)
	}
	if len(entries) != 90 {
		t.Fatalf("expected all 90 concurrent writes preserved without corruption, got %d", len(entries))
	}
}

func TestInotifyWatcherEmitsSnapshots(t *testing.T) {
	st := NewStore(t.TempDir(), 50)
	if _, err := st.StoreText("seed entry"); err != nil {
		t.Fatal(err)
	}

	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()

	ch := make(chan string, 8)
	done := make(chan error, 1)
	go func() {
		done <- watchHistoryInotify(ctx, st.Dir(), func() {
			entries, _ := st.List("", 10)
			b, _ := json.Marshal(entries)
			ch <- string(b)
		})
	}()

	time.Sleep(60 * time.Millisecond)
	if _, err := st.StoreText("live update"); err != nil {
		t.Fatal(err)
	}

	select {
	case snap := <-ch:
		if !strings.Contains(snap, "live update") {
			t.Fatalf("expected snapshot with live update, got %s", snap)
		}
	case err := <-done:
		t.Fatalf("watchHistoryInotify exited early: %v", err)
	case <-time.After(2 * time.Second):
		t.Fatal("timed out waiting for inotify snapshot")
	}

	cancel()
	select {
	case err := <-done:
		if err != nil {
			t.Fatalf("watchHistoryInotify returned error on cancel: %v", err)
		}
	case <-time.After(2 * time.Second):
		t.Fatal("watchHistoryInotify did not exit cleanly on cancel")
	}
}

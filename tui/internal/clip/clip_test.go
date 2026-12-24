package clip

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestClipseListAndDelete(t *testing.T) {
	dir := t.TempDir()
	imgPath := filepath.Join(dir, "shot.png")
	if err := os.WriteFile(imgPath, make([]byte, 4096), 0o644); err != nil {
		t.Fatal(err)
	}

	histPath := filepath.Join(dir, "clipboard_history.json")
	raw := `{
  "clipboardHistory": [
    {"value": "hello from clipse\nsecond line", "recorded": "2026-12-24 10:00:01", "filePath": "null", "pinned": false},
    {"value": "1920x1080 shot.png", "recorded": "2026-12-24 10:00:02", "filePath": "` + imgPath + `", "pinned": true}
  ]
}`
	if err := os.WriteFile(histPath, []byte(raw), 0o644); err != nil {
		t.Fatal(err)
	}

	items, err := listClipse(histPath, "", 10)
	if err != nil {
		t.Fatalf("listClipse failed: %v", err)
	}
	if len(items) != 2 {
		t.Fatalf("expected 2 entries, got %d", len(items))
	}
	if items[0].Kind != "text" || items[0].Preview != "hello from clipse second line" {
		t.Fatalf("unexpected text entry: %+v", items[0])
	}
	if items[1].Kind != "image" || !strings.HasPrefix(items[1].ImagePath, "file://") || !strings.Contains(items[1].Meta, "1920x1080") {
		t.Fatalf("unexpected image entry: %+v", items[1])
	}

	filtered, err := listClipse(histPath, "clipse", 10)
	if err != nil || len(filtered) != 1 {
		t.Fatalf("expected 1 filtered entry, got %d (%v)", len(filtered), err)
	}

	if err := deleteClipse(histPath, "2026-12-24 10:00:01"); err != nil {
		t.Fatalf("deleteClipse failed: %v", err)
	}
	after, err := listClipse(histPath, "", 10)
	if err != nil || len(after) != 1 || after[0].Kind != "image" {
		t.Fatalf("unexpected entries after delete: %+v (%v)", after, err)
	}
}

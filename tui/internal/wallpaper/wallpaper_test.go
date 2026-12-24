package wallpaper

import (
	"os"
	"path/filepath"
	"testing"
)

func TestListWallpapers(t *testing.T) {
	dir := t.TempDir()
	for _, name := range []string{"02_alpine-lake.png", "01_night_city.jpg", "notes.txt", ".hidden.png"} {
		if err := os.WriteFile(filepath.Join(dir, name), []byte("stub"), 0o644); err != nil {
			t.Fatal(err)
		}
	}

	active := filepath.Join(dir, "02_alpine-lake.png")
	items, err := List(dir, active)
	if err != nil {
		t.Fatalf("List failed: %v", err)
	}
	if len(items) != 2 {
		t.Fatalf("expected 2 image entries, got %d: %+v", len(items), items)
	}
	if items[0].Filename != "01_night_city.jpg" || items[0].Active {
		t.Fatalf("unexpected first item: %+v", items[0])
	}
	if items[1].Filename != "02_alpine-lake.png" || !items[1].Active || items[1].Name != "02 alpine lake" {
		t.Fatalf("unexpected second item: %+v", items[1])
	}
}

package wallpaper

import (
	"encoding/json"
	"fmt"
	"math"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"syscall"
)

type Entry struct {
	Path     string `json:"path"`
	URL      string `json:"url"`
	Name     string `json:"name"`
	Filename string `json:"filename"`
	Active   bool   `json:"active"`
}

var supportedExts = map[string]bool{
	".png":  true,
	".jpg":  true,
	".jpeg": true,
	".webp": true,
	".avif": true,
	".gif":  true,
}

func ExpandPath(p string) string {
	trimmed := strings.TrimSpace(p)
	if trimmed == "" {
		home, _ := os.UserHomeDir()
		return filepath.Join(home, ".config", "nihira-shell", "wallpapers")
	}
	if strings.HasPrefix(trimmed, "~/") {
		home, _ := os.UserHomeDir()
		return filepath.Join(home, trimmed[2:])
	}
	if trimmed == "~" {
		home, _ := os.UserHomeDir()
		return home
	}
	return trimmed
}

func List(dir, activePath string) ([]Entry, error) {
	resolved := ExpandPath(dir)
	if err := os.MkdirAll(resolved, 0o755); err != nil {
		return nil, err
	}
	entries, err := os.ReadDir(resolved)
	if err != nil {
		return nil, err
	}

	activeClean := ""
	if activePath != "" {
		activeClean = filepath.Clean(ExpandPath(activePath))
	}

	out := make([]Entry, 0, len(entries))
	for _, de := range entries {
		if de.IsDir() || strings.HasPrefix(de.Name(), ".") {
			continue
		}
		ext := strings.ToLower(filepath.Ext(de.Name()))
		if !supportedExts[ext] {
			continue
		}
		full := filepath.Join(resolved, de.Name())
		stem := strings.TrimSuffix(de.Name(), filepath.Ext(de.Name()))
		pretty := strings.ReplaceAll(strings.ReplaceAll(stem, "_", " "), "-", " ")

		out = append(out, Entry{
			Path:     full,
			URL:      "file://" + full,
			Name:     pretty,
			Filename: de.Name(),
			Active:   activeClean != "" && filepath.Clean(full) == activeClean,
		})
	}

	sort.Slice(out, func(i, j int) bool {
		return strings.ToLower(out[i].Filename) < strings.ToLower(out[j].Filename)
	})
	return out, nil
}

func DetectBackend(pref string) string {
	switch pref {
	case "awww", "swww", "hyprpaper":
		return pref
	}
	for _, b := range []string{"awww", "swww", "hyprpaper"} {
		if _, err := exec.LookPath(b); err == nil {
			return b
		}
	}
	return "none"
}

func detectMonitorFPS() int {
	out, err := exec.Command("hyprctl", "monitors", "-j").Output()
	if err != nil || len(out) == 0 {
		return 60
	}
	var mons []struct {
		RefreshRate float64 `json:"refreshRate"`
	}
	if err := json.Unmarshal(out, &mons); err != nil {
		return 60
	}
	best := 60
	for _, m := range mons {
		hz := int(math.Round(m.RefreshRate))
		if hz > best {
			best = hz
		}
	}
	if best > 144 {
		best = 144
	}
	return best
}

func Apply(pref, transition, imagePath string) error {
	resolved := ExpandPath(imagePath)
	if _, err := os.Stat(resolved); err != nil {
		return fmt.Errorf("wallpaper not found: %w", err)
	}
	if transition == "" {
		transition = "grow"
	}

	backend := DetectBackend(pref)
	switch backend {
	case "awww", "swww":
		fps := detectMonitorFPS()
		args := []string{
			"img",
			"--filter", "CatmullRom",
			"--transition-type", transition,
			"--transition-duration", "0.85",
			"--transition-bezier", "0.22,1.0,0.36,1.0",
			"--transition-fps", strconv.Itoa(fps),
			resolved,
		}
		if err := exec.Command(backend, args...).Run(); err != nil {
			// Best-effort start daemon if it isn't running yet, then retry once
			daemon := backend + "-daemon"
			if _, derr := exec.LookPath(daemon); derr == nil {
				dcmd := exec.Command(daemon)
				dcmd.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
				_ = dcmd.Start()
			}
			return exec.Command(backend, args...).Run()
		}
		return nil

	case "hyprpaper":
		_ = exec.Command("hyprctl", "hyprpaper", "preload", resolved).Run()
		return exec.Command("hyprctl", "hyprpaper", "wallpaper", ","+resolved).Run()

	default:
		return fmt.Errorf("no supported wallpaper backend found (install awww, swww, or hyprpaper)")
	}
}

func OpenDir(dir string) error {
	resolved := ExpandPath(dir)
	if err := os.MkdirAll(resolved, 0o755); err != nil {
		return err
	}
	cmd := exec.Command("xdg-open", resolved)
	cmd.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	return cmd.Start()
}

// QueryCurrent asks awww/swww for the currently active wallpaper path as a fallback
// when no wallpaper has been applied through nihira-shell yet.
func QueryCurrent() string {
	for _, bin := range []string{"awww", "swww"} {
		if _, err := exec.LookPath(bin); err != nil {
			continue
		}
		out, err := exec.Command(bin, "query").Output()
		if err != nil {
			continue
		}
		for _, line := range strings.Split(string(out), "\n") {
			idx := strings.Index(line, "image:")
			if idx < 0 {
				continue
			}
			p := strings.TrimSpace(line[idx+len("image:"):])
			if p != "" {
				if _, statErr := os.Stat(p); statErr == nil {
					return p
				}
			}
		}
	}
	return ""
}

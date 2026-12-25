package main

import (
	"encoding/json"
	"fmt"
	"strconv"

	"github.com/wuki/nihira-shell/tui/internal/config"
	"github.com/wuki/nihira-shell/tui/internal/theme"
	"github.com/wuki/nihira-shell/tui/internal/wallpaper"
)

func runWallpaperCmd(args []string) {
	if err := config.EnsureInit(); err != nil {
		die(err)
	}
	cfg, _ := config.Load()
	st, _ := config.LoadState()
	activeWP := st.LastWallpapers[cfg.Appearance.Theme]
	if activeWP == "" {
		activeWP = st.LastWallpapers["_current"]
	}

	if len(args) == 0 || args[0] == "list" {
		asJSON := len(args) >= 2 && args[1] == "--json"
		items, err := wallpaper.List(cfg.Wallpaper.Directory, activeWP)
		if err != nil {
			die(err)
		}
		if asJSON {
			b, _ := json.Marshal(items)
			fmt.Println(string(b))
			return
		}
		if len(items) == 0 {
			fmt.Printf("No wallpapers found in %s\n", wallpaper.ExpandPath(cfg.Wallpaper.Directory))
			return
		}
		for _, it := range items {
			mark := " "
			if it.Active {
				mark = "*"
			}
			fmt.Printf("%s %s\n", mark, it.Path)
		}
		return
	}

	switch args[0] {
	case "current":
		if wp := resolveCurrentWallpaper(cfg, st); wp != "" {
			fmt.Println(wallpaper.ExpandPath(wp))
		}

	case "frost":
		monW, monH, boxW, boxH := 1920, 1080, 960, 360
		if len(args) >= 5 {
			if v, err := strconv.Atoi(args[1]); err == nil && v > 0 {
				monW = v
			}
			if v, err := strconv.Atoi(args[2]); err == nil && v > 0 {
				monH = v
			}
			if v, err := strconv.Atoi(args[3]); err == nil && v > 0 {
				boxW = v
			}
			if v, err := strconv.Atoi(args[4]); err == nil && v > 0 {
				boxH = v
			}
		}
		wp := resolveCurrentWallpaper(cfg, st)
		out, err := wallpaper.RenderFrostedPatch(wp, monW, monH, boxW, boxH)
		if err != nil {
			die(err)
		}
		fmt.Println(out)

	case "set":
		if len(args) < 2 {
			die(fmt.Errorf("usage: nihira-shell wallpaper set <image-path>"))
		}
		imgPath := wallpaper.ExpandPath(args[1])
		if err := wallpaper.Apply(cfg.Wallpaper.Backend, cfg.Wallpaper.Transition, imgPath); err != nil {
			die(err)
		}
		if st.LastWallpapers == nil {
			st.LastWallpapers = map[string]string{}
		}
		st.LastWallpapers[cfg.Appearance.Theme] = imgPath
		st.LastWallpapers["_current"] = imgPath
		if cfg.Appearance.AccentFromWallpaper {
			t, _ := theme.Load(config.ThemesDir(), cfg.Appearance.Theme)
			if hex, err := theme.ExtractAccent(imgPath, t.Mode != "light"); err == nil {
				st.ExtractedAccent = hex
			}
		}
		if err := config.SaveState(st); err != nil {
			die(err)
		}
		config.NotifyShellReload()
		if cfg.Appearance.AccentFromWallpaper {
			t, _ := theme.Load(config.ThemesDir(), cfg.Appearance.Theme)
			_ = fireThemeHook(cfg, st, t, "", "accent", false)
		}
		fmt.Println("Applied wallpaper:", imgPath)

	case "open-dir":
		if err := wallpaper.OpenDir(cfg.Wallpaper.Directory); err != nil {
			die(err)
		}

	default:
		die(fmt.Errorf("usage: nihira-shell wallpaper [list [--json] | set <path> | open-dir]"))
	}
}

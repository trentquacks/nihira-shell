package main

import (
	"encoding/json"
	"fmt"
	"os"
	"strconv"

	"github.com/wuki/nihira-shell/tui/internal/config"
	"github.com/wuki/nihira-shell/tui/internal/theme"
	"github.com/wuki/nihira-shell/tui/internal/wallpaper"
)

func resolveCurrentWallpaper(cfg config.Config, st config.State) string {
	wp := st.LastWallpapers["_current"]
	if wp == "" {
		wp = st.LastWallpapers[cfg.Appearance.Theme]
	}
	if wp == "" {
		wp = wallpaper.QueryCurrent()
	}
	return wp
}

func fireThemeHook(cfg config.Config, st config.State, t theme.Theme, surfaceOverride string, trigger string, wait bool) error {
	if cfg.Hooks.OnThemeChange == "" {
		return nil
	}
	surface := cfg.Appearance.SurfaceMode
	if surfaceOverride == "solid" || surfaceOverride == "glass" {
		surface = surfaceOverride
	}
	ctx := theme.HookContext{
		ThemeID:      t.ID,
		ThemeMode:    t.Mode,
		SurfaceMode:  surface,
		Accent:       theme.ResolveAccent(t, cfg.Appearance.AccentOverride, cfg.Appearance.AccentFromWallpaper, st.ExtractedAccent),
		GlassOpacity: cfg.Appearance.GlassOpacity,
		Trigger:      trigger,
	}
	if wait {
		return theme.RunHookWait(cfg.Hooks.OnThemeChange, ctx)
	}
	return theme.RunHook(cfg.Hooks.OnThemeChange, ctx)
}

func runThemeSync(args []string) {
	trigger := "sync"
	surfaceOverride := ""
	for i := 0; i < len(args); i++ {
		switch args[i] {
		case "--trigger":
			if i+1 >= len(args) {
				die(fmt.Errorf("usage: nihira-shell theme sync [--surface <solid|glass>] [--trigger <reason>]"))
			}
			i++
			trigger = args[i]
		case "--surface":
			if i+1 >= len(args) {
				die(fmt.Errorf("usage: nihira-shell theme sync [--surface <solid|glass>] [--trigger <reason>]"))
			}
			i++
			if args[i] != "solid" && args[i] != "glass" {
				die(fmt.Errorf("invalid --surface value %q (want solid or glass)", args[i]))
			}
			surfaceOverride = args[i]
		default:
			die(fmt.Errorf("usage: nihira-shell theme sync [--surface <solid|glass>] [--trigger <reason>]"))
		}
	}
	cfg, err := config.Load()
	if err != nil {
		die(err)
	}
	st, _ := config.LoadState()
	t, _ := theme.Load(config.ThemesDir(), cfg.Appearance.Theme)
	if err := fireThemeHook(cfg, st, t, surfaceOverride, trigger, true); err != nil {
		die(err)
	}
}

func runThemeCmd(args []string) {
	if err := config.EnsureInit(); err != nil {
		die(err)
	}
	if len(args) == 0 || args[0] == "list" {
		runThemeList(len(args) >= 2 && args[1] == "--json")
		return
	}

	switch args[0] {
	case "set":
		runThemeSet(args[1:])
	case "sync":
		runThemeSync(args[1:])
	case "link-wallpaper":
		if len(args) < 2 || (args[1] != "on" && args[1] != "off") {
			die(fmt.Errorf("usage: nihira-shell theme link-wallpaper <on|off>"))
		}
		cfg, err := config.Load()
		if err != nil {
			die(err)
		}
		cfg.Wallpaper.LinkToTheme = (args[1] == "on")
		if err := config.Save(cfg); err != nil {
			die(err)
		}
		config.NotifyShellReload()
		fmt.Printf("Theme-wallpaper linking: %s\n", args[1])

	case "extract-palette":
		runThemeExtractPalette(args[1:])

	case "extract":
		if len(args) < 2 {
			die(fmt.Errorf("usage: nihira-shell theme extract <image-path> [--apply]"))
		}
		cfg, _ := config.Load()
		t, _ := theme.Load(config.ThemesDir(), cfg.Appearance.Theme)
		hex, err := theme.ExtractAccent(args[1], t.Mode != "light")
		if err != nil {
			die(err)
		}
		fmt.Println(hex)
		if len(args) >= 3 && args[2] == "--apply" {
			st, _ := config.LoadState()
			st.ExtractedAccent = hex
			if err := config.SaveState(st); err != nil {
				die(err)
			}
			cfg.Appearance.AccentFromWallpaper = true
			if err := config.Save(cfg); err != nil {
				die(err)
			}
			config.NotifyShellReload()
			_ = fireThemeHook(cfg, st, t, "", "accent", false)
		}

	default:
		die(fmt.Errorf("usage: nihira-shell theme [list [--json] | set <id|wallpaper> | sync [--surface <solid|glass>] [--trigger <reason>] | link-wallpaper <on|off> | extract <image> [--apply]]"))
	}
}

func runThemeList(asJSON bool) {
	cfg, _ := config.Load()
	st, _ := config.LoadState()
	themes, _ := theme.List(config.ThemesDir())
	curTheme, _ := theme.Load(config.ThemesDir(), cfg.Appearance.Theme)
	curWp := resolveCurrentWallpaper(cfg, st)

	wpAccent := st.ExtractedAccent
	var wpSwatches []string
	if curWp != "" {
		if pal, err := theme.ExtractPalette(wallpaper.ExpandPath(curWp), curTheme.Mode != "light", 6); err == nil && len(pal) > 0 {
			wpSwatches = pal
			if wpAccent == "" {
				wpAccent = pal[0]
			}
		}
	}
	if wpAccent == "" {
		wpAccent = curTheme.Colors.Accent
	}
	if len(wpSwatches) == 0 {
		wpSwatches = curTheme.Swatches
	}

	if asJSON {
		type themeRow struct {
			theme.Theme
			Active        bool   `json:"active"`
			LastWallpaper string `json:"lastWallpaper"`
		}
		rows := make([]themeRow, 0, len(themes)+1)

		wpURL := ""
		if curWp != "" {
			if _, err := os.Stat(wallpaper.ExpandPath(curWp)); err == nil {
				wpURL = "file://" + wallpaper.ExpandPath(curWp)
			}
		}
		wpColors := curTheme.Colors
		wpColors.Accent = wpAccent
		rows = append(rows, themeRow{
			Theme: theme.Theme{
				ID:       "wallpaper",
				Name:     "Wallpaper Accent",
				Mode:     "auto",
				Colors:   wpColors,
				Swatches: wpSwatches,
			},
			Active:        cfg.Appearance.AccentFromWallpaper,
			LastWallpaper: wpURL,
		})

		for _, t := range themes {
			tWpURL := ""
			if p := st.LastWallpapers[t.ID]; p != "" {
				if _, err := os.Stat(wallpaper.ExpandPath(p)); err == nil {
					tWpURL = "file://" + wallpaper.ExpandPath(p)
				}
			}
			rows = append(rows, themeRow{
				Theme:         t,
				Active:        !cfg.Appearance.AccentFromWallpaper && t.ID == cfg.Appearance.Theme,
				LastWallpaper: tWpURL,
			})
		}
		b, _ := json.Marshal(rows)
		fmt.Println(string(b))
		return
	}

	wpMark := " "
	if cfg.Appearance.AccentFromWallpaper {
		wpMark = "*"
	}
	fmt.Printf("%s %-20s %-22s (%s)  accent=%s\n", wpMark, "wallpaper", "Wallpaper Accent", "auto", wpAccent)
	for _, t := range themes {
		mark := " "
		if !cfg.Appearance.AccentFromWallpaper && t.ID == cfg.Appearance.Theme {
			mark = "*"
		}
		fmt.Printf("%s %-20s %-22s (%s)  accent=%s\n", mark, t.ID, t.Name, t.Mode, t.Colors.Accent)
	}
}

func runThemeSet(args []string) {
	if len(args) < 1 {
		die(fmt.Errorf("usage: nihira-shell theme set <theme-id|wallpaper>"))
	}
	cfg, err := config.Load()
	if err != nil {
		die(err)
	}
	st, _ := config.LoadState()

	// Special dynamic entry: extract & apply live accent from current wallpaper
	if args[0] == "wallpaper" {
		curTheme, _ := theme.Load(config.ThemesDir(), cfg.Appearance.Theme)
		wpPath := resolveCurrentWallpaper(cfg, st)
		if wpPath != "" {
			if hex, aerr := theme.ExtractAccent(wallpaper.ExpandPath(wpPath), curTheme.Mode != "light"); aerr == nil {
				st.ExtractedAccent = hex
				st.LastWallpapers["_current"] = wallpaper.ExpandPath(wpPath)
				_ = config.SaveState(st)
			}
		}
		cfg.Appearance.AccentFromWallpaper = true
		if err := config.Save(cfg); err != nil {
			die(err)
		}
		config.NotifyShellReload()
		_ = fireThemeHook(cfg, st, curTheme, "", "accent", false)
		fmt.Printf("Applied Wallpaper Accent (%s)\n", st.ExtractedAccent)
		return
	}

	t, err := theme.Load(config.ThemesDir(), args[0])
	if err != nil {
		die(fmt.Errorf("unknown theme %q: %w", args[0], err))
	}
	cfg.Appearance.Theme = t.ID
	cfg.Appearance.AccentFromWallpaper = false

	if cfg.Wallpaper.LinkToTheme {
		if wpPath := st.LastWallpapers[t.ID]; wpPath != "" {
			if _, statErr := os.Stat(wallpaper.ExpandPath(wpPath)); statErr == nil {
				_ = wallpaper.Apply(cfg.Wallpaper.Backend, cfg.Wallpaper.Transition, wpPath)
				st.LastWallpapers["_current"] = wallpaper.ExpandPath(wpPath)
				_ = config.SaveState(st)
			}
		}
	}

	if err := config.Save(cfg); err != nil {
		die(err)
	}
	config.NotifyShellReload()
	_ = fireThemeHook(cfg, st, t, "", "theme", false)
	fmt.Printf("Applied theme %s (%s)\n", t.Name, t.ID)
}

func runThemeExtractPalette(args []string) {
	if len(args) < 1 {
		die(fmt.Errorf("usage: nihira-shell theme extract-palette <path-or-url|wallpaper> [count] [--vibrant]"))
	}
	count := 6
	vibrant := false
	for _, a := range args[1:] {
		if a == "--vibrant" {
			vibrant = true
		} else if n, err := strconv.Atoi(a); err == nil && n > 0 && n <= 12 {
			count = n
		}
	}
	cfg, _ := config.Load()
	t, _ := theme.Load(config.ThemesDir(), cfg.Appearance.Theme)
	src := args[0]
	if src == "wallpaper" {
		st, _ := config.LoadState()
		src = resolveCurrentWallpaper(cfg, st)
		if src == "" {
			b, _ := json.Marshal(t.Swatches)
			fmt.Println(string(b))
			return
		}
		src = wallpaper.ExpandPath(src)
	}
	pal, err := theme.ExtractPaletteFromSourceOpts(src, t.Mode != "light", count, vibrant)
	if err != nil {
		die(err)
	}
	b, _ := json.Marshal(pal)
	fmt.Println(string(b))
}

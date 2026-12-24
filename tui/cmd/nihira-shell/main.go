package main

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"time"

	tea "github.com/charmbracelet/bubbletea"

	"github.com/wuki/nihira-shell/tui/internal/audio"
	"github.com/wuki/nihira-shell/tui/internal/calc"
	"github.com/wuki/nihira-shell/tui/internal/clip"
	"github.com/wuki/nihira-shell/tui/internal/config"
	"github.com/wuki/nihira-shell/tui/internal/doctor"
	"github.com/wuki/nihira-shell/tui/internal/theme"
	"github.com/wuki/nihira-shell/tui/internal/ui"
	"github.com/wuki/nihira-shell/tui/internal/wallpaper"
)

const version = "0.1.0-m1"

func main() {
	args := os.Args[1:]
	if len(args) == 0 {
		runSettingsTUI()
		return
	}

	switch args[0] {
	case "settings", "config", "tui":
		runSettingsTUI()
	case "open-settings":
		openSettingsWindow()
	case "init":
		if err := config.EnsureInit(); err != nil {
			die(err)
		}
		fmt.Println("Initialized config at", config.ConfigDir())
	case "reset":
		runReset(args[1:])
	case "run", "start":
		runShell(false)
	case "reload", "restart":
		runShell(true)
	case "stop":
		stopShell()
	case "ipc":
		runIPC(args[1:])
	case "theme":
		runThemeCmd(args[1:])
	case "wallpaper":
		runWallpaperCmd(args[1:])
	case "calc":
		runCalc(args[1:])
	case "clip":
		runClip(args[1:])
	case "audio-fft":
		runAudioFFT(args[1:])
	case "capslock-watch":
		runCapsLockWatch()
	case "doctor":
		runDoctor(args[1:])
	case "version", "-v", "--version":
		fmt.Println("nihira-shell", version)
	case "help", "-h", "--help":
		printUsage()
	default:
		fmt.Fprintf(os.Stderr, "Unknown command: %s\n\n", args[0])
		printUsage()
		os.Exit(1)
	}
}

func runSettingsTUI() {
	if err := config.EnsureInit(); err != nil {
		die(err)
	}
	cfg, err := config.Load()
	if err != nil {
		die(err)
	}
	themes, _ := theme.List(config.ThemesDir())
	m := ui.NewModel(cfg, themes)
	p := tea.NewProgram(m, tea.WithAltScreen())
	if _, err := p.Run(); err != nil {
		die(err)
	}
}

func openSettingsWindow() {
	cfg, _ := config.Load()
	termCmd := strings.TrimSpace(cfg.Terminal.Command)
	if termCmd == "" {
		if envTerm := os.Getenv("TERMINAL"); envTerm != "" {
			termCmd = envTerm
		} else {
			termCmd = "kitty"
		}
	}
	floatClass := cfg.Terminal.FloatClass
	if floatClass == "" {
		floatClass = "nihira-shell-tui"
	}

	selfExe, err := os.Executable()
	if err != nil {
		selfExe = "nihira-shell"
	}

	var termArgs []string
	switch filepathBase(termCmd) {
	case "foot":
		termArgs = []string{"--app-id=" + floatClass, selfExe, "settings"}
	case "ghostty":
		termArgs = []string{"--class=" + floatClass, "-e", selfExe, "settings"}
	case "wezterm":
		termArgs = []string{"start", "--class", floatClass, "--", selfExe, "settings"}
	default: // kitty, alacritty, etc.
		termArgs = []string{"--class", floatClass, "-e", selfExe, "settings"}
	}

	cmd := exec.Command(termCmd, termArgs...)
	cmd.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	if err := cmd.Start(); err != nil {
		die(fmt.Errorf("launch terminal %q: %w", termCmd, err))
	}
}

func findQuickshell() string {
	if p, err := exec.LookPath("qs"); err == nil {
		return p
	}
	if p, err := exec.LookPath("quickshell"); err == nil {
		return p
	}
	die(fmt.Errorf("quickshell (`qs`) not found in PATH — install with: sudo pacman -S quickshell"))
	return ""
}

func runShell(restart bool) {
	if err := config.EnsureInit(); err != nil {
		die(err)
	}
	if restart {
		stopShell()
	}
	qs := findQuickshell()
	cmd := exec.Command(qs, "-c", config.AppName)
	cmd.Stdout = os.Stdout
	cmd.Stderr = os.Stderr
	if err := cmd.Run(); err != nil {
		die(err)
	}
}

func stopShell() {
	_ = exec.Command("pkill", "-f", "qs -c "+config.AppName).Run()
	_ = exec.Command("pkill", "-f", "quickshell -c "+config.AppName).Run()
}

func runIPC(args []string) {
	if len(args) == 0 {
		die(fmt.Errorf("usage: nihira-shell ipc <function> [args...]"))
	}
	qs := findQuickshell()
	callArgs := append([]string{"ipc", "-c", config.AppName, "call", config.AppName}, args...)
	cmd := exec.Command(qs, callArgs...)
	cmd.Stdout = os.Stdout
	cmd.Stderr = os.Stderr
	if err := cmd.Run(); err != nil {
		die(err)
	}
}

func runThemeCmd(args []string) {
	if err := config.EnsureInit(); err != nil {
		die(err)
	}
	if len(args) == 0 || args[0] == "list" {
		asJSON := len(args) >= 2 && args[1] == "--json"
		cfg, _ := config.Load()
		st, _ := config.LoadState()
		themes, _ := theme.List(config.ThemesDir())
		curTheme, _ := theme.Load(config.ThemesDir(), cfg.Appearance.Theme)
		curWp := st.LastWallpapers["_current"]
		if curWp == "" {
			curWp = st.LastWallpapers[cfg.Appearance.Theme]
		}
		if curWp == "" {
			curWp = wallpaper.QueryCurrent()
		}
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

			// First-class dynamic "Wallpaper Accent" entry at the top of Theme Picker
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
		return
	}

	switch args[0] {
	case "set":
		if len(args) < 2 {
			die(fmt.Errorf("usage: nihira-shell theme set <theme-id|wallpaper>"))
		}
		cfg, err := config.Load()
		if err != nil {
			die(err)
		}
		st, _ := config.LoadState()

		// Special dynamic entry: extract & apply live accent from current wallpaper
		if args[1] == "wallpaper" {
			curTheme, _ := theme.Load(config.ThemesDir(), cfg.Appearance.Theme)
			wpPath := st.LastWallpapers["_current"]
			if wpPath == "" {
				wpPath = st.LastWallpapers[cfg.Appearance.Theme]
			}
			if wpPath == "" {
				wpPath = wallpaper.QueryCurrent()
			}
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
			fmt.Printf("Applied Wallpaper Accent (%s)\n", st.ExtractedAccent)
			return
		}

		t, err := theme.Load(config.ThemesDir(), args[1])
		if err != nil {
			die(fmt.Errorf("unknown theme %q: %w", args[1], err))
		}
		cfg.Appearance.Theme = t.ID
		// Picking a theme explicitly overrides wallpaper-extracted accent so the theme's own accent shines
		cfg.Appearance.AccentFromWallpaper = false

		// Only restore the theme's remembered wallpaper if user opted into linkToTheme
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
		if cfg.Hooks.OnThemeChange != "" {
			_ = theme.RunHook(cfg.Hooks.OnThemeChange, t.ID, t.Mode, cfg.Appearance.SurfaceMode)
		}
		fmt.Printf("Applied theme %s (%s)\n", t.Name, t.ID)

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
		if len(args) < 2 {
			die(fmt.Errorf("usage: nihira-shell theme extract-palette <path-or-url|wallpaper> [count] [--vibrant]"))
		}
		count := 6
		vibrant := false
		for _, a := range args[2:] {
			if a == "--vibrant" {
				vibrant = true
			} else if n, err := strconv.Atoi(a); err == nil && n > 0 && n <= 12 {
				count = n
			}
		}
		cfg, _ := config.Load()
		t, _ := theme.Load(config.ThemesDir(), cfg.Appearance.Theme)
		src := args[1]
		if src == "wallpaper" {
			st, _ := config.LoadState()
			src = st.LastWallpapers["_current"]
			if src == "" {
				src = st.LastWallpapers[cfg.Appearance.Theme]
			}
			if src == "" {
				src = wallpaper.QueryCurrent()
			}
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
		}

	default:
		die(fmt.Errorf("usage: nihira-shell theme [list [--json] | set <id> | link-wallpaper <on|off> | extract <image> [--apply]]"))
	}
}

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
		wp := st.LastWallpapers["_current"]
		if wp == "" {
			wp = st.LastWallpapers[cfg.Appearance.Theme]
		}
		if wp == "" {
			wp = wallpaper.QueryCurrent()
		}
		if wp != "" {
			fmt.Println(wallpaper.ExpandPath(wp))
		}
		return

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
		wp := st.LastWallpapers["_current"]
		if wp == "" {
			wp = st.LastWallpapers[cfg.Appearance.Theme]
		}
		if wp == "" {
			wp = wallpaper.QueryCurrent()
		}
		out, err := wallpaper.RenderFrostedPatch(wp, monW, monH, boxW, boxH)
		if err != nil {
			die(err)
		}
		fmt.Println(out)
		return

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
		fmt.Println("Applied wallpaper:", imgPath)

	case "open-dir":
		if err := wallpaper.OpenDir(cfg.Wallpaper.Directory); err != nil {
			die(err)
		}

	default:
		die(fmt.Errorf("usage: nihira-shell wallpaper [list [--json] | set <path> | open-dir]"))
	}
}

func runCalc(args []string) {
	if len(args) == 0 {
		die(fmt.Errorf("usage: nihira-shell calc [--json] <expression>"))
	}
	asJSON := false
	if args[0] == "--json" {
		asJSON = true
		args = args[1:]
	}
	if len(args) == 0 {
		die(fmt.Errorf("empty expression"))
	}
	res, err := calc.Eval(strings.Join(args, " "))
	if err != nil {
		die(err)
	}
	if asJSON {
		b, _ := json.Marshal(res)
		fmt.Println(string(b))
		return
	}
	fmt.Printf("%s\n%s\n", res.Parsed, res.Value)
}

func runClip(args []string) {
	if len(args) == 0 {
		die(fmt.Errorf("usage: nihira-shell clip [list | select <backend> <id> | delete <backend> <id> | copy <text>]"))
	}
	cfg, _ := config.Load()
	switch args[0] {
	case "list":
		query := ""
		limit := 30
		backend := cfg.Launcher.ClipboardBackend
		for i := 1; i < len(args); i++ {
			switch args[i] {
			case "--query":
				if i+1 < len(args) {
					query = args[i+1]
					i++
				}
			case "--limit":
				if i+1 < len(args) {
					if n, err := strconv.Atoi(args[i+1]); err == nil && n > 0 {
						limit = n
					}
					i++
				}
			case "--backend":
				if i+1 < len(args) {
					backend = args[i+1]
					i++
				}
			}
		}
		entries, err := clip.List(backend, query, limit)
		if err != nil {
			die(err)
		}
		b, _ := json.Marshal(entries)
		fmt.Println(string(b))

	case "select":
		if len(args) < 3 {
			die(fmt.Errorf("usage: nihira-shell clip select <backend> <id>"))
		}
		if err := clip.Select(args[1], args[2]); err != nil {
			die(err)
		}

	case "delete":
		if len(args) < 3 {
			die(fmt.Errorf("usage: nihira-shell clip delete <backend> <id>"))
		}
		if err := clip.Delete(args[1], args[2]); err != nil {
			die(err)
		}

	case "copy":
		if len(args) < 2 {
			die(fmt.Errorf("usage: nihira-shell clip copy <text>"))
		}
		if err := clip.CopyText(strings.Join(args[1:], " ")); err != nil {
			die(err)
		}

	default:
		die(fmt.Errorf("unknown clip subcommand: %s", args[0]))
	}
}

func runReset(args []string) {
	resetAll := false
	for _, a := range args {
		if a == "--all" {
			resetAll = true
		}
	}
	if err := config.Save(config.Default()); err != nil {
		die(err)
	}
	if resetAll {
		if err := config.SaveState(config.DefaultState()); err != nil {
			die(err)
		}
	}
	config.NotifyShellReload()
	if resetAll {
		fmt.Println("Reset config.json and state.json to defaults.")
	} else {
		fmt.Println("Reset config.json to defaults.")
	}
}

func runDoctor(args []string) {
	wantLua := false
	wantConf := false
	for _, a := range args {
		if a == "--lua" {
			wantLua = true
		}
		if a == "--conf" {
			wantConf = true
		}
	}

	if wantLua {
		fmt.Println(doctor.HyprlandLuaSnippet())
		return
	}
	if wantConf {
		fmt.Println(doctor.HyprlandConfSnippet())
		return
	}

	fmt.Println("nihira-shell doctor")
	fmt.Println(strings.Repeat("─", 64))
	for _, c := range doctor.RunAll() {
		icon := "✓"
		switch c.Status {
		case doctor.StatusWarn:
			icon = "!"
		case doctor.StatusMiss:
			icon = "✗"
		}
		fmt.Printf(" %s  %-26s %s\n", icon, c.Name, c.Detail)
	}
	fmt.Println("")
	fmt.Println("Tip: run `nihira-shell doctor --lua` (or `--conf`) to print Hyprland keybinds & layer rules.")
}

func runAudioFFT(args []string) {
	sens := 0.55
	for i := 0; i < len(args); i++ {
		if (args[i] == "--sensitivity" || args[i] == "-s") && i+1 < len(args) {
			if v, err := strconv.ParseFloat(args[i+1], 64); err == nil {
				sens = v
			}
			i++
		} else if v, err := strconv.ParseFloat(args[i], 64); err == nil {
			sens = v
		}
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	if err := audio.RunCLI(ctx, sens); err != nil {
		die(err)
	}
}

func runCapsLockWatch() {
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	readCaps := func(paths []string) int {
		for _, p := range paths {
			data, err := os.ReadFile(p)
			if err == nil && len(data) > 0 && data[0] == '1' {
				return 1
			}
		}
		return 0
	}

	paths, _ := filepath.Glob("/sys/class/leds/*::capslock/brightness")
	last := readCaps(paths)
	if _, err := fmt.Println(last); err != nil {
		return
	}

	ticker := time.NewTicker(80 * time.Millisecond)
	defer ticker.Stop()
	ticks := 0
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			ticks++
			if ticks%60 == 0 || len(paths) == 0 {
				paths, _ = filepath.Glob("/sys/class/leds/*::capslock/brightness")
			}
			cur := readCaps(paths)
			if cur != last {
				last = cur
				if _, err := fmt.Println(cur); err != nil {
					return
				}
			}
		}
	}
}

func printUsage() {
	fmt.Print(`nihira-shell — CLI & Bubble Tea TUI configurator for nihira-shell

Usage:
  nihira-shell                       Open the interactive TUI configurator
  nihira-shell settings              Open the interactive TUI configurator
  nihira-shell open-settings         Launch the TUI inside a floating terminal window
  nihira-shell init                  Create default ~/.config/nihira-shell config files
  nihira-shell reset [--all]         Reset config.json (or + state.json) to defaults
  nihira-shell run                   Start the Quickshell Dynamic Island
  nihira-shell reload                Restart the Quickshell Dynamic Island
  nihira-shell stop                  Stop the running Dynamic Island
  nihira-shell ipc <fn> [args...]    Send an IPC call to the running shell
  nihira-shell theme list [--json]     List available themes
  nihira-shell theme set <id>          Switch theme live (overrides wallpaper accent)
  nihira-shell theme link-wallpaper    Toggle restoring wallpaper on theme switch (on|off)
  nihira-shell theme extract <img>     Extract dominant accent color from a wallpaper
  nihira-shell wallpaper list|set    List/apply wallpapers from standalone folder
  nihira-shell calc <expr>           Evaluate math / percentages / unit conversions
  nihira-shell clip list|select|copy Unified clipboard adapter (clipse / cliphist)
  nihira-shell doctor [--lua|--conf] Check dependencies & print Hyprland snippets
  nihira-shell version               Show version
`)
}

func filepathBase(p string) string {
	idx := strings.LastIndex(p, "/")
	if idx >= 0 {
		return p[idx+1:]
	}
	return p
}

func die(err error) {
	fmt.Fprintln(os.Stderr, "error:", err)
	os.Exit(1)
}

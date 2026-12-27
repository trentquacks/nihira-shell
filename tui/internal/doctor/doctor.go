package doctor

import (
	"fmt"
	"os"
	"os/exec"
	"strings"
)

type Status string

const (
	StatusOK   Status = "ok"
	StatusWarn Status = "warn"
	StatusMiss Status = "missing"
)

type Check struct {
	Category string
	Name     string
	Status   Status
	Detail   string
}

type sysProbe struct {
	lookPath     func(string) (string, error)
	fileExists   func(string) bool
	procRunning  func(string) bool
	cmdFirstLine func(string, ...string) string
	cmdOutput    func(string, ...string) string
	hasEntries   func(string) bool
	getenv       func(string) string
}

func defaultProbe() sysProbe {
	return sysProbe{
		lookPath: exec.LookPath,
		fileExists: func(path string) bool {
			info, err := os.Stat(path)
			return err == nil && !info.IsDir()
		},
		procRunning: func(name string) bool {
			return exec.Command("pgrep", "-x", name).Run() == nil
		},
		cmdFirstLine: cmdFirstLine,
		cmdOutput: func(bin string, args ...string) string {
			out, _ := exec.Command(bin, args...).Output()
			return string(out)
		},
		hasEntries: hasEntries,
		getenv:     os.Getenv,
	}
}

func RunAll() []Check {
	return runAll(defaultProbe())
}

func runAll(p sysProbe) []Check {
	var checks []Check

	// Core runtime
	qsPath, qsErr := lookFirst(p, "qs", "quickshell")
	if qsErr == nil {
		ver := cleanQuickshellVersion(p.cmdFirstLine(qsPath, "--version"))
		if ver == "" {
			ver = qsPath
		}
		checks = append(checks, Check{"Core", "Quickshell (0.3+)", StatusOK, ver})
	} else {
		checks = append(checks, Check{"Core", "Quickshell (0.3+)", StatusMiss, "Install via: sudo pacman -S quickshell"})
	}

	if _, err := p.lookPath("hyprctl"); err == nil {
		sig := p.getenv("HYPRLAND_INSTANCE_SIGNATURE")
		detail := "installed"
		if sig != "" {
			detail = "active session"
		}
		checks = append(checks, Check{"Core", "Hyprland", StatusOK, detail})
	} else {
		checks = append(checks, Check{"Core", "Hyprland", StatusMiss, "hyprctl not found in PATH"})
	}

	// Typography
	fcList := ""
	if _, err := p.lookPath("fc-list"); err == nil {
		fcList = strings.ToLower(p.cmdOutput("fc-list", ":", "family"))
	}
	if strings.Contains(fcList, "sf pro rounded") {
		checks = append(checks, Check{"Fonts", "SF Pro Rounded", StatusOK, "installed"})
	} else if strings.Contains(fcList, "sf pro") {
		checks = append(checks, Check{"Fonts", "SF Pro Rounded", StatusOK, "SF Pro installed"})
	} else if strings.Contains(fcList, "inter") {
		checks = append(checks, Check{"Fonts", "SF Pro Rounded", StatusWarn, "falling back to Inter (optional: otf-apple-sf-pro)"})
	} else {
		checks = append(checks, Check{"Fonts", "SF Pro Rounded", StatusWarn, "not installed (install SF Pro Rounded or Inter)"})
	}

	if strings.Contains(fcList, "jetbrainsmono") || strings.Contains(fcList, "space mono") {
		checks = append(checks, Check{"Fonts", "Monospace Font", StatusOK, "installed"})
	} else {
		checks = append(checks, Check{"Fonts", "Monospace Font", StatusWarn, "optional: install ttf-jetbrains-mono-nerd"})
	}

	checks = append(checks, Check{"Assets", "UI Icons", StatusOK, "bundled SVG icons"})

	// Optional backends (auto-detected)
	checks = append(checks, checkAny(p, "Media / Display", "Wallpaper daemon", []string{"awww", "swww", "hyprpaper"}, "optional: install awww or swww"))
	checks = append(checks, checkAny(p, "Media / Display", "Audio FFT capture", []string{"parec", "pw-cat"}, "optional: install pipewire-pulse / pipewire"))
	checks = append(checks, checkAny(p, "Media / Display", "Night Light", []string{"hyprsunset"}, "optional: install hyprsunset"))
	checks = append(checks, checkAny(p, "Media / Display", "Brightness", []string{"brightnessctl", "ddcutil"}, "auto-hides on desktop"))

	// Native Quickshell D-Bus integrations (no nmcli / bluetoothctl CLI wrappers required)
	checks = append(checks, checkDaemon(
		p,
		"System",
		"Network (D-Bus)",
		"NetworkManager",
		"NetworkManager",
		[]string{"/usr/bin/NetworkManager", "/usr/sbin/NetworkManager"},
		"optional: install networkmanager",
	))
	checks = append(checks, checkDaemon(
		p,
		"System",
		"Bluetooth (D-Bus)",
		"bluetoothd",
		"BlueZ",
		[]string{"/usr/lib/bluetooth/bluetoothd", "/usr/libexec/bluetooth/bluetoothd", "/usr/sbin/bluetoothd"},
		"optional: install bluez",
	))

	// Built-in wl-clipboard history (no external clipse / cliphist daemon required)
	checks = append(checks, checkAll(p, "Launcher", "Clipboard", []string{"wl-paste", "wl-copy"}, "wl-clipboard (native)", "install wl-clipboard"))

	// Hardware capability probe
	if p.hasEntries("/sys/class/power_supply") {
		checks = append(checks, Check{"Hardware", "Battery", StatusOK, "battery detected"})
	} else {
		checks = append(checks, Check{"Hardware", "Battery", StatusOK, "desktop (auto-hidden)"})
	}

	// Conflicting notification daemons
	for _, daemon := range []string{"wayle", "dunst", "mako", "swaync"} {
		if p.procRunning(daemon) {
			checks = append(checks, Check{"Session", "Active daemon: " + daemon, StatusWarn, "stop before switching notifications"})
		}
	}

	return checks
}

func HyprlandLuaSnippet() string {
	return `-- nihira-shell (add to ~/.config/hypr/hyprland.lua)
-- Autostart (when ready to make it your primary shell):
-- hl.exec_cmd("nihira-shell run")

-- Floating window rule for the Go Bubble Tea TUI configurator
hl.window_rule({
    name   = "nihira-shell-tui-float",
    match  = { class = "^(nihira-shell-tui)$" },
    float  = true,
    size   = { 960, 640 },
    center = true,
})

-- Glass-mode blur for the Dynamic Island layer
hl.layer_rule({
    name         = "nihira-shell-island-blur",
    match        = { namespace = "^(nihira-shell-island)$" },
    blur         = true,
    blur_popups  = true,
    xray         = true,
    ignore_alpha = 0.25,
})

-- GlobalShortcuts (zero-latency native Hyprland protocol)
hl.bind("SUPER + COMMA",         hl.dsp.global("nihira-shell:settings"))
hl.bind("SUPER + SHIFT + A",     hl.dsp.global("nihira-shell:controlcenter"))
hl.bind("SUPER + SHIFT + M",     hl.dsp.global("nihira-shell:media"))
hl.bind("SUPER + P",             hl.dsp.global("nihira-shell:launcher"))
hl.bind("SUPER + SHIFT + V",     hl.dsp.global("nihira-shell:clipboard"))
hl.bind("SUPER + SHIFT + T",     hl.dsp.global("nihira-shell:theme"))
hl.bind("SUPER + SHIFT + W",     hl.dsp.global("nihira-shell:wallpaper"))
hl.bind("SUPER + SHIFT + G",     hl.dsp.global("nihira-shell:toggleGlass"))
hl.bind("SUPER + SHIFT + H",     hl.dsp.global("nihira-shell:toggleAutoHide"))
hl.bind("SUPER + L",             hl.dsp.global("nihira-shell:lock"))
hl.bind("CTRL + ALT + DELETE",   hl.dsp.global("nihira-shell:power"))

-- Optional brightness binds (auto-OSD works with brightnessctl too; use CLI for DDC monitors):
-- hl.bind("XF86MonBrightnessUp",   hl.dsp.exec_cmd("nihira-shell brightness up 5"),   { locked = true, repeating = true })
-- hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("nihira-shell brightness down 5"), { locked = true, repeating = true })`
}

func HyprlandConfSnippet() string {
	return `# nihira-shell (for classic ~/.config/hypr/hyprland.conf)
# exec-once = nihira-shell run

windowrulev2 = float, class:^(nihira-shell-tui)$
windowrulev2 = size 960 640, class:^(nihira-shell-tui)$
windowrulev2 = center, class:^(nihira-shell-tui)$

layerrule = blur, nihira-shell-island
layerrule = ignorealpha 0.25, nihira-shell-island

bind = SUPER, COMMA, global, nihira-shell:settings
bind = SUPER SHIFT, A, global, nihira-shell:controlcenter
bind = SUPER SHIFT, M, global, nihira-shell:media
bind = SUPER, P, global, nihira-shell:launcher
bind = SUPER SHIFT, V, global, nihira-shell:clipboard
bind = SUPER SHIFT, T, global, nihira-shell:theme
bind = SUPER SHIFT, W, global, nihira-shell:wallpaper
bind = SUPER SHIFT, G, global, nihira-shell:toggleGlass
bind = SUPER SHIFT, H, global, nihira-shell:toggleAutoHide
bind = SUPER, L, global, nihira-shell:lock
bind = CTRL ALT, DELETE, global, nihira-shell:power

# Optional brightness binds (auto-OSD also works with brightnessctl directly):
# bindel = , XF86MonBrightnessUp, exec, nihira-shell brightness up 5
# bindel = , XF86MonBrightnessDown, exec, nihira-shell brightness down 5`
}

func lookFirst(p sysProbe, bins ...string) (string, error) {
	for _, b := range bins {
		if path, err := p.lookPath(b); err == nil {
			return path, nil
		}
	}
	return "", fmt.Errorf("not found")
}

func cmdFirstLine(bin string, args ...string) string {
	out, err := exec.Command(bin, args...).CombinedOutput()
	if err != nil && len(out) == 0 {
		return ""
	}
	lines := strings.Split(strings.TrimSpace(string(out)), "\n")
	if len(lines) == 0 {
		return ""
	}
	return strings.TrimSpace(lines[0])
}

func checkAny(p sysProbe, category, label string, bins []string, fallbackMsg string) Check {
	var found []string
	for _, b := range bins {
		if _, err := p.lookPath(b); err == nil {
			found = append(found, b)
		}
	}
	if len(found) > 0 {
		return Check{category, label, StatusOK, strings.Join(found, ", ")}
	}
	return Check{category, label, StatusWarn, fallbackMsg}
}

func checkAll(p sysProbe, category, label string, bins []string, okDetail, fallbackMsg string) Check {
	var missing []string
	for _, b := range bins {
		if _, err := p.lookPath(b); err != nil {
			missing = append(missing, b)
		}
	}
	if len(missing) == 0 {
		return Check{category, label, StatusOK, okDetail}
	}
	return Check{category, label, StatusWarn, fmt.Sprintf("missing %s (%s)", strings.Join(missing, ", "), fallbackMsg)}
}

func checkDaemon(p sysProbe, category, label, procName, prettyName string, paths []string, fallbackMsg string) Check {
	if p.procRunning(procName) {
		return Check{category, label, StatusOK, prettyName + " active"}
	}
	if _, err := p.lookPath(procName); err == nil {
		return Check{category, label, StatusWarn, prettyName + " (inactive)"}
	}
	for _, path := range paths {
		if p.fileExists(path) {
			return Check{category, label, StatusWarn, prettyName + " (inactive)"}
		}
	}
	return Check{category, label, StatusWarn, fallbackMsg}
}

func hasEntries(dir string) bool {
	entries, err := os.ReadDir(dir)
	return err == nil && len(entries) > 0
}

func cleanQuickshellVersion(raw string) string {
	s := strings.TrimSpace(raw)
	if idx := strings.Index(s, " (revision"); idx > 0 {
		return strings.TrimSpace(s[:idx])
	}
	return s
}

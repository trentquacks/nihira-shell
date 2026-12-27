package doctor

import (
	"errors"
	"strings"
	"testing"
)

func mockProbe(bins map[string]bool, files map[string]bool, procs map[string]bool, fonts string, env map[string]string, hasBattery bool) sysProbe {
	return sysProbe{
		lookPath: func(bin string) (string, error) {
			if bins[bin] {
				return "/usr/bin/" + bin, nil
			}
			return "", errors.New("not found")
		},
		fileExists: func(path string) bool {
			return files[path]
		},
		procRunning: func(name string) bool {
			return procs[name]
		},
		cmdFirstLine: func(bin string, args ...string) string {
			if strings.HasSuffix(bin, "qs") {
				return "quickshell 0.3.0"
			}
			return ""
		},
		cmdOutput: func(bin string, args ...string) string {
			if bin == "fc-list" {
				return fonts
			}
			return ""
		},
		hasEntries: func(dir string) bool {
			return hasBattery && dir == "/sys/class/power_supply"
		},
		getenv: func(k string) string {
			return env[k]
		},
	}
}

func findCheck(t *testing.T, checks []Check, name string) Check {
	t.Helper()
	for _, c := range checks {
		if c.Name == name {
			return c
		}
	}
	t.Fatalf("check %q not found in %+v", name, checks)
	return Check{}
}

func TestRunAllNativeDBusChecksNoCLIWrappers(t *testing.T) {
	// Neither nmcli nor bluetoothctl is installed, but NetworkManager and bluetoothd are active.
	p := mockProbe(
		map[string]bool{
			"qs":         true,
			"hyprctl":    true,
			"fc-list":    true,
			"awww":       true,
			"parec":      true,
			"hyprsunset": true,
			"wl-copy":    true,
			"wl-paste":   true,
		},
		map[string]bool{},
		map[string]bool{
			"NetworkManager": true,
			"bluetoothd":     true,
		},
		"SF Pro Rounded\nJetBrainsMono Nerd Font\n",
		map[string]string{"HYPRLAND_INSTANCE_SIGNATURE": "sig123"},
		false,
	)

	checks := runAll(p)

	netChk := findCheck(t, checks, "Network (D-Bus)")
	if netChk.Status != StatusOK || !strings.Contains(netChk.Detail, "NetworkManager active") {
		t.Fatalf("unexpected network check: %+v", netChk)
	}
	btChk := findCheck(t, checks, "Bluetooth (D-Bus)")
	if btChk.Status != StatusOK || !strings.Contains(btChk.Detail, "BlueZ active") {
		t.Fatalf("unexpected bluetooth check: %+v", btChk)
	}
	clipChk := findCheck(t, checks, "Clipboard")
	if clipChk.Status != StatusOK || clipChk.Detail != "wl-clipboard (native)" {
		t.Fatalf("unexpected clipboard check: %+v", clipChk)
	}
	for _, c := range checks {
		for _, deprecated := range []string{"nmcli", "bluetoothctl", "clipse", "cliphist"} {
			if strings.Contains(c.Detail, deprecated) || strings.Contains(c.Name, deprecated) {
				t.Fatalf("doctor still references deprecated tool %q: %+v", deprecated, c)
			}
		}
	}
}

func TestCheckDaemonInstalledButInactiveAndMissing(t *testing.T) {
	pInstalled := mockProbe(
		map[string]bool{},
		map[string]bool{"/usr/lib/bluetooth/bluetoothd": true},
		map[string]bool{},
		"",
		map[string]string{},
		false,
	)
	chk := checkDaemon(pInstalled, "System", "Bluetooth (D-Bus)", "bluetoothd", "BlueZ", []string{"/usr/lib/bluetooth/bluetoothd"}, "optional: install bluez")
	if chk.Status != StatusWarn || !strings.Contains(chk.Detail, "inactive") {
		t.Fatalf("expected installed-inactive warning, got %+v", chk)
	}

	pMissing := mockProbe(map[string]bool{}, map[string]bool{}, map[string]bool{}, "", map[string]string{}, false)
	chkMiss := checkDaemon(pMissing, "System", "Bluetooth (D-Bus)", "bluetoothd", "BlueZ", []string{"/usr/lib/bluetooth/bluetoothd"}, "optional: install bluez")
	if chkMiss.Status != StatusWarn || chkMiss.Detail != "optional: install bluez" {
		t.Fatalf("expected fallback install hint, got %+v", chkMiss)
	}
}

func TestCheckAllPartialAndComplete(t *testing.T) {
	pBoth := mockProbe(map[string]bool{"wl-paste": true, "wl-copy": true}, nil, nil, "", nil, false)
	okChk := checkAll(pBoth, "Launcher", "Clipboard", []string{"wl-paste", "wl-copy"}, "wl-clipboard (built-in)", "install wl-clipboard")
	if okChk.Status != StatusOK || okChk.Detail != "wl-clipboard (built-in)" {
		t.Fatalf("expected OK checkAll, got %+v", okChk)
	}

	pOne := mockProbe(map[string]bool{"wl-copy": true}, nil, nil, "", nil, false)
	warnChk := checkAll(pOne, "Launcher", "Clipboard", []string{"wl-paste", "wl-copy"}, "wl-clipboard (built-in)", "install wl-clipboard")
	if warnChk.Status != StatusWarn || !strings.Contains(warnChk.Detail, "wl-paste") {
		t.Fatalf("expected partial missing wl-paste warning, got %+v", warnChk)
	}
}

func TestRunAllMissingCoreAndConflictingDaemon(t *testing.T) {
	p := mockProbe(map[string]bool{}, nil, map[string]bool{"dunst": true}, "", map[string]string{}, true)
	checks := runAll(p)

	qsChk := findCheck(t, checks, "Quickshell (0.3+)")
	if qsChk.Status != StatusMiss {
		t.Fatalf("expected missing quickshell, got %+v", qsChk)
	}
	hyprChk := findCheck(t, checks, "Hyprland")
	if hyprChk.Status != StatusMiss {
		t.Fatalf("expected missing hyprland, got %+v", hyprChk)
	}
	dunstChk := findCheck(t, checks, "Active daemon: dunst")
	if dunstChk.Status != StatusWarn {
		t.Fatalf("expected conflicting daemon warning, got %+v", dunstChk)
	}
	batChk := findCheck(t, checks, "Battery")
	if batChk.Status != StatusOK || !strings.Contains(batChk.Detail, "battery") {
		t.Fatalf("expected laptop battery detected, got %+v", batChk)
	}
}

func TestHyprlandSnippetsContainRequiredRules(t *testing.T) {
	lua := HyprlandLuaSnippet()
	for _, want := range []string{"nihira-shell-tui", "nihira-shell-island", "ignore_alpha = 0.25", "nihira-shell:clipboard", "nihira-shell:toggleAutoHide"} {
		if !strings.Contains(lua, want) {
			t.Fatalf("HyprlandLuaSnippet missing %q", want)
		}
	}

	conf := HyprlandConfSnippet()
	for _, want := range []string{"nihira-shell-tui", "ignorealpha 0.25, nihira-shell-island", "nihira-shell:clipboard", "nihira-shell:toggleAutoHide"} {
		if !strings.Contains(conf, want) {
			t.Fatalf("HyprlandConfSnippet missing %q", want)
		}
	}
	if got := cleanQuickshellVersion("Quickshell 0.3.2 (revision , distributed by Arch Linux)"); got != "Quickshell 0.3.2" {
		t.Fatalf("cleanQuickshellVersion failed: got %q", got)
	}
}

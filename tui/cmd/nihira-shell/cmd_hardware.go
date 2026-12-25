package main

import (
	"context"
	"fmt"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"time"

	"github.com/wuki/nihira-shell/tui/internal/audio"
)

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

func pickBacklightDir() string {
	return pickBacklightDirFrom("/sys/class/backlight")
}

func pickBacklightDirFrom(baseDir string) string {
	dirs, _ := filepath.Glob(filepath.Join(baseDir, "*"))
	if len(dirs) == 0 {
		return ""
	}
	bestDir := ""
	bestScore := -1
	for _, d := range dirs {
		maxBytes, err := os.ReadFile(filepath.Join(d, "max_brightness"))
		if err != nil {
			continue
		}
		maxVal, err := strconv.Atoi(strings.TrimSpace(string(maxBytes)))
		if err != nil || maxVal <= 0 {
			continue
		}
		score := 1
		if typeBytes, err := os.ReadFile(filepath.Join(d, "type")); err == nil {
			switch strings.TrimSpace(string(typeBytes)) {
			case "raw":
				score = 30
			case "platform":
				score = 20
			case "firmware":
				score = 10
			}
		}
		if score > bestScore {
			bestScore = score
			bestDir = d
		}
	}
	return bestDir
}

func readBacklightRatio(dir string) (float64, bool) {
	if dir == "" {
		return 0, false
	}
	maxBytes, err := os.ReadFile(filepath.Join(dir, "max_brightness"))
	if err != nil {
		return 0, false
	}
	maxVal, err := strconv.ParseFloat(strings.TrimSpace(string(maxBytes)), 64)
	if err != nil || maxVal <= 0 {
		return 0, false
	}
	curBytes, err := os.ReadFile(filepath.Join(dir, "actual_brightness"))
	if err != nil {
		curBytes, err = os.ReadFile(filepath.Join(dir, "brightness"))
		if err != nil {
			return 0, false
		}
	}
	curVal, err := strconv.ParseFloat(strings.TrimSpace(string(curBytes)), 64)
	if err != nil {
		return 0, false
	}
	ratio := curVal / maxVal
	if ratio < 0 {
		ratio = 0
	}
	if ratio > 1 {
		ratio = 1
	}
	return ratio, true
}

func runBrightnessWatch() {
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	dir := pickBacklightDir()
	last := -1.0
	if ratio, ok := readBacklightRatio(dir); ok {
		last = ratio
		if _, err := fmt.Printf("%.4f\n", ratio); err != nil {
			return
		}
	} else {
		if _, err := fmt.Println("none"); err != nil {
			return
		}
	}

	// True 3s idle sleep on desktops without a backlight (50x fewer wakeups than 60ms polling);
	// switches dynamically to 60ms when a sysfs backlight device is present.
	interval := 60 * time.Millisecond
	if dir == "" {
		interval = 3 * time.Second
	}
	ticker := time.NewTicker(interval)
	defer ticker.Stop()

	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			if dir == "" {
				dir = pickBacklightDir()
				if dir == "" {
					continue
				}
				ticker.Reset(60 * time.Millisecond)
			}
			ratio, ok := readBacklightRatio(dir)
			if !ok {
				dir = pickBacklightDir()
				if dir == "" {
					ticker.Reset(3 * time.Second)
				}
				continue
			}
			diff := ratio - last
			if diff < 0 {
				diff = -diff
			}
			if last < 0 || diff >= 0.0025 {
				last = ratio
				if _, err := fmt.Printf("%.4f\n", ratio); err != nil {
					return
				}
			}
		}
	}
}

func runBrightnessCmd(args []string) {
	sub := "get"
	if len(args) > 0 {
		sub = args[0]
	}

	dir := pickBacklightDir()
	_, bErr := exec.LookPath("brightnessctl")
	hasBrightnessctl := bErr == nil
	_, dErr := exec.LookPath("ddcutil")
	hasDdcutil := dErr == nil

	if sub == "get" {
		if ratio, ok := readBacklightRatio(dir); ok {
			fmt.Printf("%d\n", int(ratio*100+0.5))
			return
		}
		if hasDdcutil {
			out, err := exec.Command("ddcutil", "getvcp", "10", "--terse").Output()
			if err == nil {
				parts := strings.Fields(strings.TrimSpace(string(out)))
				if len(parts) >= 5 {
					fmt.Println(parts[3])
					return
				}
			}
		}
		fmt.Println("none")
		return
	}

	step := 5
	if len(args) >= 2 {
		if n, err := strconv.Atoi(strings.TrimSuffix(args[1], "%")); err == nil && n >= 0 {
			step = n
		}
	}

	triggerOSD := func(ratio float64) {
		if ratio < 0 {
			ratio = 0
		}
		if ratio > 1 {
			ratio = 1
		}
		_ = exec.Command("qs", "ipc", "-c", "nihira-shell", "call", "nihira-shell", "osd", "brightness", "", fmt.Sprintf("%.4f", ratio)).Run()
	}

	// Laptop backlight path via brightnessctl (preferred) or direct sysfs write
	if dir != "" {
		if hasBrightnessctl {
			var bArgs []string
			switch sub {
			case "up":
				bArgs = []string{"-e4", "-n2", "set", fmt.Sprintf("%d%%+", step)}
			case "down":
				bArgs = []string{"-e4", "-n2", "set", fmt.Sprintf("%d%%-", step)}
			case "set":
				if step < 1 {
					step = 1
				}
				if step > 100 {
					step = 100
				}
				bArgs = []string{"set", fmt.Sprintf("%d%%", step)}
			default:
				die(fmt.Errorf("unknown brightness action %q (expected get|up|down|set)", sub))
			}
			if err := exec.Command("brightnessctl", bArgs...).Run(); err != nil {
				die(err)
			}
			if ratio, ok := readBacklightRatio(dir); ok && sub != "set" {
				triggerOSD(ratio)
			}
			return
		}
		maxBytes, err := os.ReadFile(filepath.Join(dir, "max_brightness"))
		if err == nil {
			maxVal, _ := strconv.ParseFloat(strings.TrimSpace(string(maxBytes)), 64)
			curRatio, _ := readBacklightRatio(dir)
			target := curRatio
			switch sub {
			case "up":
				target = curRatio + float64(step)/100.0
			case "down":
				target = curRatio - float64(step)/100.0
			case "set":
				target = float64(step) / 100.0
			}
			if target < 0.01 {
				target = 0.01
			}
			if target > 1.0 {
				target = 1.0
			}
			raw := int(target*maxVal + 0.5)
			if raw < 1 {
				raw = 1
			}
			if err := os.WriteFile(filepath.Join(dir, "brightness"), []byte(strconv.Itoa(raw)), 0o644); err != nil {
				die(err)
			}
			if sub != "set" {
				triggerOSD(target)
			}
			return
		}
	}

	// Desktop external monitor path via ddcutil
	if hasDdcutil {
		var dArgs []string
		switch sub {
		case "up":
			dArgs = []string{"setvcp", "10", "+", strconv.Itoa(step)}
		case "down":
			dArgs = []string{"setvcp", "10", "-", strconv.Itoa(step)}
		case "set":
			if step > 100 {
				step = 100
			}
			dArgs = []string{"setvcp", "10", strconv.Itoa(step)}
		default:
			die(fmt.Errorf("unknown brightness action %q (expected get|up|down|set)", sub))
		}
		if err := exec.Command("ddcutil", dArgs...).Run(); err != nil {
			die(err)
		}
		if out, err := exec.Command("ddcutil", "getvcp", "10", "--terse").Output(); err == nil {
			parts := strings.Fields(strings.TrimSpace(string(out)))
			if len(parts) >= 5 {
				cur, _ := strconv.ParseFloat(parts[3], 64)
				maxV, _ := strconv.ParseFloat(parts[4], 64)
				if maxV > 0 {
					triggerOSD(cur / maxV)
				}
			}
		}
		return
	}

	die(fmt.Errorf("no backlight device (/sys/class/backlight) or ddcutil found"))
}

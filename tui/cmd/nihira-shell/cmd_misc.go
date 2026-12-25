package main

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"os/signal"
	"strconv"
	"strings"
	"syscall"

	"github.com/wuki/nihira-shell/tui/internal/clip"
	"github.com/wuki/nihira-shell/tui/internal/config"
	"github.com/wuki/nihira-shell/tui/internal/doctor"
)

func runClip(args []string) {
	if len(args) == 0 {
		die(fmt.Errorf("usage: nihira-shell clip [watch | ingest | list | select <id> | delete <id> | pin <id> | clear [--all] | copy <text>]"))
	}
	cfg, _ := config.Load()
	maxItems := cfg.Launcher.ClipboardMaxItems
	if maxItems <= 0 {
		maxItems = clip.DefaultMaxItems
	}

	switch args[0] {
	case "watch":
		limit := maxItems
		dir := ""
		for i := 1; i < len(args); i++ {
			switch args[i] {
			case "--limit":
				if i+1 < len(args) {
					if n, err := strconv.Atoi(args[i+1]); err == nil && n > 0 {
						limit = n
					}
					i++
				}
			case "--dir":
				if i+1 < len(args) {
					dir = args[i+1]
					i++
				}
			}
		}
		store := clip.NewStore(dir, limit)
		ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
		defer stop()
		if err := clip.Watch(ctx, store, limit, os.Stdout); err != nil {
			die(err)
		}

	case "ingest":
		dir := ""
		capItems := maxItems
		for i := 1; i < len(args); i++ {
			switch args[i] {
			case "--dir":
				if i+1 < len(args) {
					dir = args[i+1]
					i++
				}
			case "--max-items":
				if i+1 < len(args) {
					if n, err := strconv.Atoi(args[i+1]); err == nil && n > 0 {
						capItems = n
					}
					i++
				}
			}
		}
		// Close stdin immediately so wl-paste --watch does not block piping an unrequested default MIME.
		_ = os.Stdin.Close()
		store := clip.NewStore(dir, capItems)
		ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
		defer stop()
		if _, err := clip.Ingest(ctx, store, os.Getenv("CLIPBOARD_STATE")); err != nil {
			die(err)
		}

	case "list":
		query := ""
		limit := maxItems
		dir := ""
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
			case "--dir":
				if i+1 < len(args) {
					dir = args[i+1]
					i++
				}
			}
		}
		store := clip.NewStore(dir, maxItems)
		entries, err := store.List(query, limit)
		if err != nil {
			die(err)
		}
		b, _ := json.Marshal(entries)
		fmt.Println(string(b))

	case "select":
		if len(args) < 2 {
			die(fmt.Errorf("usage: nihira-shell clip select <id>"))
		}
		id := args[len(args)-1]
		store := clip.NewStore("", maxItems)
		if err := store.Select(id); err != nil {
			die(err)
		}

	case "delete":
		if len(args) < 2 {
			die(fmt.Errorf("usage: nihira-shell clip delete <id>"))
		}
		id := args[len(args)-1]
		store := clip.NewStore("", maxItems)
		if _, err := store.Delete(id); err != nil {
			die(err)
		}

	case "pin":
		if len(args) < 2 {
			die(fmt.Errorf("usage: nihira-shell clip pin <id>"))
		}
		store := clip.NewStore("", maxItems)
		if _, err := store.TogglePin(args[1]); err != nil {
			die(err)
		}

	case "clear":
		includePinned := false
		for _, a := range args[1:] {
			if a == "--all" {
				includePinned = true
			}
		}
		store := clip.NewStore("", maxItems)
		if _, err := store.Clear(includePinned); err != nil {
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

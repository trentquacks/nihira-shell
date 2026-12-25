# nihira-shell

Dynamic Island shell for Hyprland. Built with Quickshell and Go.

## Preview

![nihira-shell island preview](docs/previews/island-overview.gif)

More previews and full feature list (media visualizers, app launcher, clipboard, control center, theme picker, wallpaper picker, power menu, lock screen, TUI): [docs/FEATURES.md](docs/FEATURES.md)

## Install

### Dependencies

Required:
- `quickshell` (0.3+, provides `qs`)
- `hyprland`
- `go` (1.26+, to build the CLI/TUI)

Optional (auto-detected by `nihira-shell doctor`):
- Wallpaper backend: `awww` (preferred), `swww`, or `hyprpaper`
- Audio and FFT visualizers: `pipewire`, `pipewire-pulse` (`parec` or `pw-cat`)
- Clipboard history: `wl-clipboard` (`wl-paste`, `wl-copy`)
- Night light: `hyprsunset`
- Brightness: `brightnessctl` (laptop) or `ddcutil` (external monitor)
- Wi-Fi and Bluetooth subpages: `networkmanager`, `bluez`
- Fonts: `SF Pro Rounded` (falls back to `Inter`), `JetBrainsMono Nerd Font`
- Extras: `hyprlock` (optional lock backend), `hyprshutdown` (optional logout prompt)

Arch quick install:

```bash
# required
sudo pacman -S quickshell hyprland go

# optional (pick what you use)
sudo pacman -S pipewire pipewire-pulse wl-clipboard hyprsunset brightnessctl networkmanager bluez
```

### Build and install

```bash
git clone https://github.com/trentquacks/nihira-shell.git
cd nihira-shell
./install.sh
```

Other install flags:

```bash
./install.sh --dev                  # symlink binary & QML directly from repo
./install.sh --uninstall            # remove binary & quickshell copy, keep config
./install.sh --uninstall --purge    # remove everything including config & state
```

Make sure `~/.local/bin` is in your `PATH`.

## How to Run

Start shell:

```bash
nihira-shell run
```

For autostart, add `exec-once = nihira-shell run` (or `hl.exec_cmd("nihira-shell run")` in Lua).

## Setup
Check dependencies:

```bash
nihira-shell doctor
```

For default keybinds and layer rules for you to copy on hyprland.lua/conf

```bash
nihira-shell doctor --conf   # for hyprland.conf
nihira-shell doctor --lua    # for hyprland.lua
```

TUI settings

```bash
nihira-shell
```
## Commands

### CLI

| Command                                                              | What it does                                           |
| :------------------------------------------------------------------- | :----------------------------------------------------- |
| `nihira-shell` / `nihira-shell settings`                             | Open TUI configurator                                  |
| `nihira-shell open-settings`                                         | Open TUI in floating terminal window                   |
| `nihira-shell init`                                                  | Create default `~/.config/nihira-shell` files          |
| `nihira-shell reset [--all]`                                         | Reset `config.json` (`--all` also resets `state.json`) |
| `nihira-shell run`                                                   | Start Dynamic Island shell                             |
| `nihira-shell reload`                                                | Restart shell                                          |
| `nihira-shell stop`                                                  | Stop shell                                             |
| `nihira-shell ipc <fn> [args...]`                                    | Send IPC call to running shell                         |
| `nihira-shell theme list [--json]`                                   | List themes                                            |
| `nihira-shell theme set <id\|wallpaper>`                             | Switch theme live or pull accent from wallpaper        |
| `nihira-shell theme sync [--surface solid\|glass] [--trigger <why>]` | Run `onThemeChange` hook now                           |
| `nihira-shell theme link-wallpaper <on\|off>`                        | Restore per-theme wallpaper on theme switch            |
| `nihira-shell theme extract <image> [--apply]`                       | Extract dominant hex accent from image                 |
| `nihira-shell theme extract-palette <src> [count] [--vibrant]`       | Extract color palette JSON from image/url/`wallpaper`  |
| `nihira-shell wallpaper list [--json]`                               | List wallpapers in configured folder                   |
| `nihira-shell wallpaper set <image>`                                 | Set wallpaper via configured backend                   |
| `nihira-shell wallpaper current`                                     | Print active wallpaper path                            |
| `nihira-shell wallpaper open-dir`                                    | Open wallpaper folder                                  |
| `nihira-shell brightness [get\|up\|down\|set] [n]`                   | Get or change brightness + show OSD                    |
| `nihira-shell clip <watch\|list\|select\|delete\|pin\|clear\|copy>`  | Built-in `wl-clipboard` history CLI                    |
| `nihira-shell doctor [--conf\|--lua]`                                | Check deps or print Hyprland snippets                  |
| `nihira-shell version`                                               | Print version                                          |

### IPC

Call with `nihira-shell ipc <fn> [args...]`:

- `ping`, `reloadConfig`, `close`
- `toggle <mode>` (`idle`, `hover`, `controlCenter`, `mediaPlayer`, `launcher`, `clipboard`, `themePicker`, `wallpaperPicker`, `powerMenu`)
- `openLauncher [launcher|clipboard]`
- `toggleGlass`
- `osd <type> <text> <value>`
- `notify <summary> <body> <appName>` / `notifyCritical <summary> <body> <appName>` / `clearNotifications`
- `settings`, `lock`, `power`

### Hyprland GlobalShortcuts

Bind with `global, nihira-shell:<name>` (printed by `nihira-shell doctor --conf` / `--lua`):

`settings`, `controlcenter`, `media`, `launcher`, `clipboard`, `theme`, `wallpaper`, `toggleGlass`, `nightlight`, `lock`, `power`

## Theme Hooks

Set `hooks.onThemeChange` in `~/.config/nihira-shell/config.json` (or inside TUI under `Wallpaper & Hooks`) to run your own script on theme switch, accent change, or Solid/Glass toggle (`NIHIRA_TRIGGER=theme|surface|accent`).

Full guide and starter scripts: [docs/THEME_HOOKS.md](docs/THEME_HOOKS.md)

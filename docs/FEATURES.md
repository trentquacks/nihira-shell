# Features

Back to [README.md](../README.md).

## Island and Hover Bar

![Island overview](previews/island-overview.gif)

Optional OLED **Auto-Hide Island** (off by default, configurable in TUI under `Island` with optional `Auto-Hide Delay`, or toggled live via `nihira-shell ipc toggleAutoHide` / `nihira-shell:toggleAutoHide`) contracts the idle pill cleanly to `0x0` and reveals on top-center edge hover, OSDs, notifications, or panels.

## Media Playback and Visualizers

Media card has controls:
`Space` play/pause, `Left`/`Right` seek or prev/next with `Shift`, `P`/`N` track switch, `Esc` close.

Pick `orbs`, `waves`, or `off` separately for Expanded Card and Hover Bar.

Color source:
- `album` - extracted from current album cover
- `wallpaper` - extracted from current wallpaper
- `rainbow` - shifting hue spectrum
- `theme` - active theme swatches

### Beat Orbs

![Beat Orbs visualizer](previews/media-orbs.gif)

### Fluid Waves

![Fluid Waves visualizer](previews/media-waves.gif)

Liquid waves has slight reactivity to music.

## App Launcher

![App Launcher](previews/launcher.gif)

Keys: `Up`/`Down`, `Ctrl+J/K`, `Ctrl+N/P`, `Enter` launch, `Esc` clear/close.

## Clipboard History

![Clipboard History](previews/clipboard.gif)

Keys: `Enter` copy, `Alt+P` pin, `Del` / `Ctrl+D` / right-click delete, `Ctrl+Shift+Del` two-step clear unpinned.

## Control Center

![Control Center](previews/control-center.gif)

## Theme Picker

![Theme Picker](previews/theme-picker.gif)

- 9 bundled themes: `catppuccin-mocha`, `dracula`, `everforest-dark`, `flat-blue`, `nord`, `oled-obsidian`, `rose-pine`, `tokyo-night-day`, `tokyo-night-moon`.
- Plus dynamic `Wallpaper Accent`
- Picking a theme, changing accent, or toggling Solid/Glass fires `hooks.onThemeChange` with `NIHIRA_TRIGGER` (`theme`, `accent`, `surface`). See [THEME_HOOKS.md](THEME_HOOKS.md).

## Wallpaper Picker

![Wallpaper Picker](previews/wallpaper-picker.gif)

Optional `linkToTheme` restores each theme's last wallpaper when switching themes.

## OSD, Notifications, and Power Menu

![OSD, Notifications, and Power Menu](previews/power-osd.gif)

## Lock Screen

![Lock Screen](previews/lockscreen.gif)

## TUI Configurator

![TUI Configurator](previews/tui-settings.gif)

Run `nihira-shell` or `nihira-shell open-settings`. Live-syncs to `~/.config/nihira-shell/config.json`.

- 9 tabs: Appearance, Island, Media, Motion, Control Center, Launcher, Themes, Wallpaper & Hooks, Doctor.
- Keys: `1`-`9` or `Tab`/`Shift+Tab` switch tabs, `j`/`k` move, `h`/`l` or `Enter` edit, `g` toggle Solid/Glass, `x` reset field, `X` reset tab, `Ctrl+R` reset all, `r` reload shell, `q` quit.

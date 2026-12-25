# Theme Hooks

Back to [README.md](../README.md).

You can hook any script to run when `nihira-shell` changes theme, toggles Solid/Glass, or updates accent. Use it to keep Kitty, GTK, Hyprland, Neovim, or whatever else in sync.

## 1. Set the Hook

Edit `~/.config/nihira-shell/config.json`:

```json
{
  "hooks": {
    "onThemeChange": "~/bin/my-theme-hook"
  }
}
```

Or set it inside the TUI: run `nihira-shell`, go to tab `8 Wallpaper & Hooks`, edit `onThemeChange Hook`.

Make your script executable:

```bash
chmod +x ~/bin/my-theme-hook
```

Command runs via `sh -c`. Reading `NIHIRA_*` env vars inside your script is the safest way (no quoting gotchas).

## 2. When It Runs (`NIHIRA_TRIGGER`)

Every hook call receives `NIHIRA_TRIGGER` (and `{trigger}`) telling you why it fired:

| Trigger | When it fires |
| :--- | :--- |
| `theme` | Picking a theme in Theme Picker, TUI Themes tab, or `nihira-shell theme set <id>` |
| `surface` | Toggling Solid/Glass via `nihira-shell:toggleGlass`, `nihira-shell ipc toggleGlass`, TUI `g`, or TUI `surfaceMode` |
| `accent` | Selecting `Wallpaper Accent` (`nihira-shell theme set wallpaper` / TUI), editing `accentOverride`, `nihira-shell theme extract <img> --apply`, or changing wallpaper while `accentFromWallpaper` is on |
| `sync` | Manual `nihira-shell theme sync` (default trigger) |
| `startup` | Custom trigger for compositor boot: `nihira-shell theme sync --trigger startup` |

Note: sliding `glassOpacity` in the TUI does not fire the hook (avoids hook spam while dragging).

## 3. Placeholders and Env Vars

### Environment variables (recommended)

Always exported to the hook process:

| Variable | Value |
| :--- | :--- |
| `NIHIRA_THEME` | Theme ID (e.g. `tokyo-night-moon`) |
| `NIHIRA_MODE` | `dark` or `light` |
| `NIHIRA_SURFACE` | `solid` or `glass` |
| `NIHIRA_ACCENT` | Resolved `#rrggbb` accent hex |
| `NIHIRA_GLASS_OPACITY` | `glassOpacity` formatted `0.78` |
| `NIHIRA_TRIGGER` | `theme`, `surface`, `accent`, `sync`, `startup` (or custom `--trigger`) |

### Command placeholders

Also replaced inside `hooks.onThemeChange` (sanitized before passing to `sh -c`):

`{id}`, `{mode}`, `{surface}`, `{accent}`, `{opacity}`, `{trigger}`

If you pass `{accent}` on the command line, quote it (`"{accent}"`) or use `$NIHIRA_ACCENT` in your script, since unquoted `#` starts a shell comment in `sh`.

Accent resolution order: `appearance.accentOverride` -> `state.extractedAccent` (if `accentFromWallpaper` is true) -> theme JSON `colors.accent`.

## 4. Test Your Hook

Normal switches run the hook async in the background. To test synchronously and see stdout/stderr:

```bash
nihira-shell theme sync
nihira-shell theme sync --surface glass --trigger surface   # test Glass toggle hook
nihira-shell theme sync --trigger startup                   # safe for Hyprland startup
```

Tip: if your hook reloads Hyprland (`hyprctl reload`), skip reloading when `NIHIRA_TRIGGER=startup` so calling `nihira-shell theme sync --trigger startup` inside Hyprland autostart does not loop.

## 5. Read Full Theme Colors Directly

No need to maintain duplicate theme files. Read `~/.config/nihira-shell/themes/${NIHIRA_THEME}.json` directly.

Available color keys in `colors`:

`bgSolid`, `bgGlass`, `surface`, `surfaceElevated`, `surfaceHover`, `border`, `fg`, `fgMuted`, `fgDim`, `accent`, `accentFg`, `red`, `orange`, `yellow`, `green`, `cyan`, `blue`, `purple` (plus `swatches` array).

## 6. Starter Examples

### Kitty + Hyprland border (handles both theme switch and Glass toggle)

Save as `~/bin/my-theme-hook` and set `"onThemeChange": "~/bin/my-theme-hook"`:

```bash
#!/usr/bin/env bash
set -euo pipefail

THEME_FILE="$HOME/.config/nihira-shell/themes/${NIHIRA_THEME}.json"
[[ -f "$THEME_FILE" ]] || exit 0

if [[ "$NIHIRA_SURFACE" == "glass" ]]; then
  BG=$(jq -r '.colors.bgGlass' "$THEME_FILE")
  OPACITY="$NIHIRA_GLASS_OPACITY"
else
  BG=$(jq -r '.colors.bgSolid' "$THEME_FILE")
  OPACITY="1.0"
fi

FG=$(jq -r '.colors.fg' "$THEME_FILE")
ACCENT="${NIHIRA_ACCENT}"

# 1. Write Kitty include file and reload running Kitty windows
# Works on both theme switch (NIHIRA_TRIGGER=theme) and Glass toggle (NIHIRA_TRIGGER=surface)
mkdir -p "$HOME/.config/kitty/themes"
cat > "$HOME/.config/kitty/themes/current.conf" <<EOF
background $BG
foreground $FG
active_tab_background $ACCENT
background_opacity $OPACITY
EOF
pkill -USR1 kitty 2>/dev/null || true

# 2. Update Hyprland active border live (skip during startup sync)
if [[ "${NIHIRA_TRIGGER:-}" != "startup" ]] && command -v hyprctl >/dev/null 2>&1; then
  HEX="${ACCENT#\#}"
  hyprctl keyword general:col.active_border "rgb(${HEX})" >/dev/null 2>&1 || true
fi
```

Add `include themes/current.conf` to `~/.config/kitty/kitty.conf`.

### Glass-only fast path (Bash)

If your script does heavy work on full theme changes, branch on `NIHIRA_TRIGGER`:

```bash
if [[ "$NIHIRA_TRIGGER" == "surface" ]]; then
  # Only flip opacity / blur rules on Solid <-> Glass toggle
  exit 0
fi
```

### GTK dark/light toggle (Bash)

```bash
#!/usr/bin/env bash
set -euo pipefail

if [[ "$NIHIRA_MODE" == "light" ]]; then
  gsettings set org.gnome.desktop.interface color-scheme 'prefer-light'
else
  gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark'
fi
```

## 7. Add a Custom Theme

Drop a JSON file in `~/.config/nihira-shell/themes/<my-theme>.json`. It shows up in Theme Picker and TUI automatically.

```json
{
  "id": "my-theme",
  "name": "My Theme",
  "mode": "dark",
  "colors": {
    "bgSolid": "#07080d",
    "bgGlass": "#0c0f1a",
    "surface": "#151826",
    "surfaceElevated": "#1e2236",
    "surfaceHover": "#292f4a",
    "border": "#c8d3f5",
    "fg": "#e2e8ff",
    "fgMuted": "#8b95c4",
    "fgDim": "#58618a",
    "accent": "#82aaff",
    "accentFg": "#0b0d17",
    "red": "#ff757f",
    "orange": "#ff966c",
    "yellow": "#ffc777",
    "green": "#c3e88d",
    "cyan": "#86e1fc",
    "blue": "#82aaff",
    "purple": "#c099ff"
  },
  "swatches": ["#ff757f", "#ffc777", "#c3e88d", "#86e1fc", "#82aaff", "#c099ff"]
}
```

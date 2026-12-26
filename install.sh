#!/usr/bin/env bash
set -euo pipefail

REPO_URL="${NIHIRA_REPO_URL:-https://github.com/trentquacks/nihira-shell.git}"
DEV_MODE="false"
UNINSTALL_MODE="false"
PURGE_CONFIG="false"

for arg in "$@"; do
  case "$arg" in
    --dev)       DEV_MODE="true" ;;
    --uninstall) UNINSTALL_MODE="true" ;;
    --purge)     PURGE_CONFIG="true" ;;
    *)
      echo "Usage: $0 [--dev | --uninstall [--purge]]" >&2
      exit 1
      ;;
  esac
done

BIN_DIR="${HOME}/.local/bin"
QS_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/quickshell/nihira-shell"
CFG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/nihira-shell"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/nihira-shell"
THEMES_DIR="${CFG_DIR}/themes"
WALLPAPERS_DIR="${CFG_DIR}/wallpapers"

if [[ "$UNINSTALL_MODE" == "true" ]]; then
  rm -f "$BIN_DIR/nihira-shell" "$BIN_DIR/nihira"
  rm -rf "$QS_DIR"
  echo "Removed binary and Quickshell config:"
  echo "  $BIN_DIR/nihira-shell"
  echo "  $QS_DIR"
  if [[ "$PURGE_CONFIG" == "true" ]]; then
    rm -rf "$CFG_DIR" "$STATE_DIR"
    echo "Purged user config and state directories:"
    echo "  $CFG_DIR"
    echo "  $STATE_DIR"
  else
    echo "Preserved user config & state in $CFG_DIR and $STATE_DIR (pass --purge to remove)"
  fi
  exit 0
fi

ROOT_DIR=""
if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
  ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fi

TMP_CLONE=""
cleanup() {
  if [[ -n "$TMP_CLONE" && -d "$TMP_CLONE" ]]; then
    rm -rf "$TMP_CLONE"
  fi
}
trap cleanup EXIT

# Support single-line remote install: curl -fsSL <raw-url>/install.sh | bash
if [[ -z "$ROOT_DIR" || ! -f "$ROOT_DIR/tui/go.mod" || ! -d "$ROOT_DIR/shell" ]]; then
  if [[ "$DEV_MODE" == "true" ]]; then
    echo "error: --dev requires running from a local git clone of nihira-shell" >&2
    exit 1
  fi
  if ! command -v git >/dev/null 2>&1; then
    echo "error: git is required for remote install" >&2
    exit 1
  fi
  TMP_CLONE="$(mktemp -d)"
  echo "Cloning nihira-shell..."
  git clone --depth 1 "$REPO_URL" "$TMP_CLONE/nihira-shell"
  ROOT_DIR="$TMP_CLONE/nihira-shell"
fi

mkdir -p "$BIN_DIR" "$(dirname "$QS_DIR")" "$THEMES_DIR" "$WALLPAPERS_DIR"

if [[ ! -x "$ROOT_DIR/bin/nihira-shell" ]]; then
  if ! command -v go >/dev/null 2>&1; then
    echo "error: go (1.26+) is required to build nihira-shell" >&2
    exit 1
  fi
  echo "Building nihira-shell CLI/TUI..."
  (cd "$ROOT_DIR/tui" && go build -o "$ROOT_DIR/bin/nihira-shell" ./cmd/nihira-shell)
fi

if [[ "$DEV_MODE" == "true" ]]; then
  ln -sfn "$ROOT_DIR/bin/nihira-shell" "$BIN_DIR/nihira-shell"
  rm -rf "$QS_DIR"
  ln -sfn "$ROOT_DIR/shell" "$QS_DIR"
else
  install -m 755 "$ROOT_DIR/bin/nihira-shell" "$BIN_DIR/nihira-shell"
  rm -rf "$QS_DIR"
  cp -r "$ROOT_DIR/shell" "$QS_DIR"
fi

# Clean up legacy short symlink if present
if [[ -L "$BIN_DIR/nihira" ]]; then
  rm -f "$BIN_DIR/nihira"
fi

# Install bundled themes without clobbering user customizations unless --dev
for f in "$ROOT_DIR"/themes/*.json; do
  base="$(basename "$f")"
  if [[ "$DEV_MODE" == "true" || ! -f "$THEMES_DIR/$base" ]]; then
    cp "$f" "$THEMES_DIR/$base"
  fi
done

"$BIN_DIR/nihira-shell" init >/dev/null 2>&1 || true

echo "Installed nihira-shell!"
echo "  Binary:     $BIN_DIR/nihira-shell"
echo "  Quickshell: $QS_DIR"
echo "  Config:     $CFG_DIR/config.json"
if [[ ":$PATH:" != *":$BIN_DIR:"* ]]; then
  echo ""
  echo "Note: add $BIN_DIR to your PATH (e.g. export PATH=\"\$HOME/.local/bin:\$PATH\")"
fi
echo ""
echo "Next steps:"
echo "  nihira-shell doctor     # verify dependencies & print Hyprland keybinds"
echo "  nihira-shell run        # start the Dynamic Island shell"
echo "  nihira-shell settings   # open the interactive TUI configurator"

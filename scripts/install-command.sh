#!/usr/bin/env bash
# Install a global command (keyword) that launches the Firebase bootstrap TUI from anywhere.
#
# Usage:
#   ./scripts/install-command.sh
#   FIREBASE_BOOTSTRAP_CMD=fgs ./scripts/install-command.sh
#   ./scripts/install-command.sh --name fgs
#   ./scripts/install-command.sh --name fgs --uninstall

set -euo pipefail

resolve_script_dir() {
  local src="${BASH_SOURCE[0]}"
  while [ -L "$src" ]; do
    local dir
    dir="$(cd -P "$(dirname "$src")" && pwd)"
    src="$(readlink "$src")"
    [[ "$src" != /* ]] && src="$dir/$src"
  done
  cd -P "$(dirname "$src")" && pwd
}

SCRIPT_DIR="$(resolve_script_dir)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=lib.sh
. "$SCRIPT_DIR/lib.sh"

CMD_NAME="${FIREBASE_BOOTSTRAP_CMD:-firebase-bootstrap}"
BIN_DIR="${FIREBASE_BOOTSTRAP_BIN_DIR:-$HOME/.local/bin}"
ACTION="install"

usage() {
  cat <<USAGE
Usage: $(basename "$0") [--name NAME] [--bin-dir DIR] [--uninstall]

Installs a symlink so you can launch the Firebase Google Sign-In TUI from anywhere.

Options:
  --name NAME       Command/keyword name (default: \$FIREBASE_BOOTSTRAP_CMD or "firebase-bootstrap")
  --bin-dir DIR     Install directory (default: \$FIREBASE_BOOTSTRAP_BIN_DIR or ~/.local/bin)
  --uninstall       Remove the installed command
  -h, --help        Show this help

Environment variables:
  FIREBASE_BOOTSTRAP_CMD      Keyword/command name
  FIREBASE_BOOTSTRAP_BIN_DIR  Where to place the command

Examples:
  ./scripts/install-command.sh
  FIREBASE_BOOTSTRAP_CMD=fgs ./scripts/install-command.sh
  ./scripts/install-command.sh --name fgs
  ./scripts/install-command.sh --name fgs --uninstall
USAGE
}

while [ $# -gt 0 ]; do
  case "$1" in
    --name) CMD_NAME="$2"; shift 2 ;;
    --bin-dir) BIN_DIR="$2"; shift 2 ;;
    --uninstall) ACTION="uninstall"; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "Unknown argument: $1 (use --help)" ;;
  esac
done

TARGET="$BIN_DIR/$CMD_NAME"
SOURCE="$ROOT_DIR/bootstrap"

# Basic name validation (safe keyword)
if ! printf "%s" "$CMD_NAME" | grep -Eq '^[A-Za-z0-9._-]+$'; then
  die "Invalid command name '$CMD_NAME'. Use letters, numbers, dot, underscore, or hyphen."
fi

if [ "$ACTION" = "uninstall" ]; then
  if [ -L "$TARGET" ] || [ -f "$TARGET" ]; then
    rm -f "$TARGET"
    ok "Removed: $TARGET"
  else
    warn "Nothing to remove at: $TARGET"
  fi
  exit 0
fi

[ -x "$SOURCE" ] || die "Bootstrap entrypoint not found or not executable: $SOURCE"
mkdir -p "$BIN_DIR"

# Refuse to overwrite a real non-symlink file unexpectedly.
if [ -e "$TARGET" ] && [ ! -L "$TARGET" ]; then
  die "$TARGET already exists and is not a symlink. Remove it manually or choose a different --name."
fi

ln -sfn "$SOURCE" "$TARGET"
ok "Installed command: $CMD_NAME"
printf "  %s -> %s\n" "$TARGET" "$SOURCE"

case ":$PATH:" in
  *":$BIN_DIR:"*)
    ok "$BIN_DIR is already in PATH"
    ;;
  *)
    warn "$BIN_DIR is not in PATH."
    printf "\nAdd this to your shell config (~/.bashrc, ~/.zshrc, etc.):\n"
    printf "  export PATH=\"%s:\$PATH\"\n" "$BIN_DIR"
    printf "\nThen reload your shell (or run: source ~/.bashrc)\n"
    ;;
esac

printf "\nRun it from anywhere:\n"
printf "  %s\n" "$CMD_NAME"
printf "\nTo uninstall:\n"
printf "  FIREBASE_BOOTSTRAP_CMD=%s %s --uninstall\n" "$CMD_NAME" "$SCRIPT_DIR/install-command.sh"

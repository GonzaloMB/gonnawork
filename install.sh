#!/usr/bin/env bash
set -euo pipefail

REPO="$(cd "$(dirname "$0")" && pwd)"
STAMP="$(date +%Y%m%d-%H%M%S)"
HERDR="${HERDR_APP_HOME:-$HOME/.config/herdr-app}"
GHOSTTY_DIR="$HOME/Library/Application Support/com.mitchellh.ghostty"
CLAUDE_MODS=(progress thumbnails paste)
UNPREFIXED_HERDR_MODS=(gitgraph glass-changes glass-files neon-agents neon-pane neon-tabs ports skills)
CLAUDE_MULTI="curl -fsSL https://raw.githubusercontent.com/GonzaloMB/claude-multi/main/install.sh | zsh"
TARGETS="all, brew, dotfiles, herdr, colima, claude, mods"

say()  { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!!\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31mxx\033[0m %s\n' "$*" >&2; exit 1; }

backup() {
  local dest=$1 kept
  if [[ -L $dest || -e $dest ]]; then
    kept="$dest.backup-$STAMP"
    if [[ $dest == "$HERDR/mods/"* ]]; then
      mkdir -p "$HERDR/backups"
      kept="$HERDR/backups/$(basename "$dest").backup-$STAMP"
    fi
    mv "$dest" "$kept"
    warn "kept your old $(basename "$dest") as $kept"
  fi
}

link() {
  local src="$REPO/$1" dest=$2
  mkdir -p "$(dirname "$dest")"
  [[ -L $dest && "$(readlink "$dest")" == "$src" ]] && return
  backup "$dest"
  ln -s "$src" "$dest"
  say "linked $dest"
}

place() {
  local src="$REPO/$1" dest=$2
  mkdir -p "$(dirname "$dest")"
  if [[ -e $dest ]] && diff -rq "$src" "$dest" >/dev/null 2>&1; then return; fi
  backup "$dest"
  cp -R "$src" "$dest"
  say "copied $dest"
}

check_system() {
  [[ $(uname -s) == Darwin ]] || die "gonnawork is for macOS."
  [[ $(uname -m) == arm64 ]] || warn "built on Apple Silicon; Herdr only ships macOS builds for arm64."
  local major; major=$(sw_vers -productVersion | cut -d. -f1)
  (( major >= 14 )) || warn "tested on macOS 15; yours is $(sw_vers -productVersion)."
}

do_brew() {
  if ! command -v brew >/dev/null 2>&1; then
    say "installing Homebrew"
    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  fi
  eval "$(/opt/homebrew/bin/brew shellenv 2>/dev/null || true)"
  say "installing the Brewfile (this takes a while the first time)"
  brew bundle --file "$REPO/Brewfile"
}

do_dotfiles() {
  link zsh/.zshrc              "$HOME/.zshrc"
  link zsh/.zshenv             "$HOME/.zshenv"
  link starship/starship.toml  "$HOME/.config/starship.toml"
  link fastfetch/config.jsonc  "$HOME/.config/fastfetch/config.jsonc"
  link ghostty/config          "$GHOSTTY_DIR/config.ghostty"
  link glow/glow.yml           "$HOME/Library/Preferences/glow/glow.yml"
  link nvim                    "$HOME/.config/nvim"
}

do_herdr() {
  if [[ ! -f $HERDR/AGENTS.md ]]; then
    warn "open Herdr once (it creates $HERDR), then run: ./install.sh herdr"
    return
  fi
  for mod in "$REPO"/herdr/mods/*/; do
    place "herdr/mods/$(basename "$mod")" "$HERDR/mods/$(basename "$mod")"
  done
  local old
  for old in "${UNPREFIXED_HERDR_MODS[@]}"; do
    [[ -d $HERDR/mods/$old && -d $REPO/herdr/mods/gonnawork-$old ]] && backup "$HERDR/mods/$old"
  done
  place herdr/themes/gonnawork-neon.json           "$HERDR/themes/gonnawork-neon.json"
  place herdr/backgrounds/gonnawork-glass.jpg      "$HERDR/backgrounds/gonnawork-glass.jpg"
  place herdr/layouts/gonnawork-neon.json          "$HERDR/layouts/gonnawork-neon.json"
  place herdr/layouts/gonnawork-neon-blur.json     "$HERDR/layouts/gonnawork-neon-blur.json"
  if command -v herdr-app >/dev/null 2>&1; then
    for mod in "$REPO"/herdr/mods/*/; do
      herdr-app check "$HERDR/mods/$(basename "$mod")" >/dev/null || warn "herdr-app check failed for $(basename "$mod")"
    done
    herdr-app do layout.switch '{"name":"gonnawork-neon-blur"}' >/dev/null 2>&1 && say "Herdr is on the gonnawork-neon-blur layout (real glass; ctrl+shift+L switches layouts)" || true
  fi
}

do_colima() {
  place colima/colima.yaml "$HOME/.colima/default/colima.yaml"
  say "start Docker's VM with: colima start"
}

do_claude() {
  mkdir -p "$HOME/.claude"
  [[ -f $HOME/.claude/settings.json ]] && cp "$HOME/.claude/settings.json" "$HOME/.claude/settings.json.backup-$STAMP"
  python3 - "$REPO/claude/settings.json" "$HOME/.claude/settings.json" <<'PY'
import json, os, sys
src, dest = sys.argv[1], sys.argv[2]
new = json.load(open(src))
cur = json.load(open(dest)) if os.path.exists(dest) and open(dest).read().strip() else {}
deny = cur.setdefault("permissions", {}).setdefault("deny", [])
for rule in new.get("permissions", {}).get("deny", []):
    if rule not in deny: deny.append(rule)
for k, v in new.items():
    if k == "permissions": continue
    if isinstance(v, dict): cur.setdefault(k, {}).update(v)
    else: cur.setdefault(k, v)
open(dest, "w").write(json.dumps(cur, indent=2) + "\n")
PY
  say "merged Claude Code settings"
}

do_mods() {
  if ! command -v claude >/dev/null 2>&1; then
    warn "Claude Code isn't installed: run ./install.sh brew, then ./install.sh mods"
    return
  fi
  local plugin market installed failed=0
  installed=$(claude plugin list --json </dev/null 2>/dev/null || true)
  for plugin in "${CLAUDE_MODS[@]}"; do
    market="claude-$plugin"
    if [[ $installed == *"\"$plugin@$market\""* ]]; then
      { claude plugin marketplace update "$market" && claude plugin update "$plugin@$market"; } </dev/null ||
        { warn "could not update the $plugin mod"; failed=1; }
    else
      claude plugin install "$plugin" --marketplace "GonzaloMB/$market" </dev/null ||
        { warn "could not install the $plugin mod"; failed=1; }
    fi
  done
  if (( failed )); then
    warn "not every mod is in place: run ./install.sh mods again"
  else
    say "Claude Code mods: open a new session to load them"
  fi
}

recommend_mods() {
  local answer=""
  say "recommended Claude Code mods: ${CLAUDE_MODS[*]} (they never call the model)"
  if [[ -t 0 ]]; then
    read -r -p "    install them now? [y/N] " answer || answer=""
  fi
  if [[ $answer == [yY]* ]]; then
    do_mods
  else
    say "install them any time with: ./install.sh mods"
  fi
  say "more than one Claude account? claude-multi: $CLAUDE_MULTI"
}

check_system
targets=("$@")
(( ${#targets[@]} )) || targets=(all)
for t in "${targets[@]}"; do
  case $t in
    all)      do_brew; do_dotfiles; do_herdr; do_colima; do_claude; recommend_mods ;;
    brew)     do_brew ;;
    dotfiles) do_dotfiles ;;
    herdr)    do_herdr ;;
    colima)   do_colima ;;
    claude)   do_claude ;;
    mods)     do_mods ;;
    *)        die "unknown target: $t ($TARGETS)" ;;
  esac
done
say "done. Open a new terminal to load the shell config."

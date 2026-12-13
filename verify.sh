#!/usr/bin/env bash
# verify.sh: Smoke test of the macOS developer setup.
#
# Package/dotfile declarations themselves are validated structurally by
# `nix flake check --no-build` (run as part of this script) — that's the
# primary contract now, not this file. What's left here is what Nix can't
# express: is everything actually wired up on THIS machine right now, GUI
# app presence, and the handful of things bootstrap.sh and the helper scripts
# still manage directly (git identity, asdf runtimes, npm globals, agent skills).
#
# Exit code 0 if all critical checks pass; 1 if any fail (with summary).
#
# Usage:
#   ./verify.sh

# shellcheck disable=SC2317  # helpers called indirectly via loops
# shellcheck disable=SC2088  # tildes in display labels are intentional

set -uo pipefail
# Deliberately NOT set -e — continue past individual failures for a full report.

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# On Linux the same command is the Omarchy setup; everything below is the Mac's.
[[ "$(uname -s)" == Linux ]] && exec "$DOTFILES_DIR/platforms/omarchy/verify.sh" "$@"

PASS=0; FAIL=0; WARN=0
FAILURES=()

# ── Output helpers ────────────────────────────────────────────────────────────
pass()   { printf "\033[0;32m  ✓\033[0m  %s\n"  "$*"; PASS=$((PASS+1)); }
fail()   { printf "\033[0;31m  ✗\033[0m  %s\n"  "$*"; FAIL=$((FAIL+1)); FAILURES+=("$*"); }
warn_m() { printf "\033[0;33m  !\033[0m  %s\n"  "$*"; WARN=$((WARN+1)); }
info()   { printf "\n\033[1;36m━━  %s\033[0m\n" "$*"; }

# ── Check helpers ─────────────────────────────────────────────────────────────

check_command() {
  local cmd="$1" label="${2:-$1}"
  if command -v "$cmd" >/dev/null 2>&1; then
    pass "$label on PATH"
  else
    fail "$label not found on PATH"
  fi
}

# Verify a command resolves to the install channel that declares it, so a
# stray copy from another channel can't silently shadow it.
check_from() {
  local cmd="$1" dir="$2" label="${3:-$1}" got
  got="$(command -v "$cmd" 2>/dev/null)"
  if [[ -z "$got" ]]; then
    fail "$label not found on PATH"
  elif [[ "$got" == "$dir"/* ]]; then
    pass "$label ($got)"
  else
    fail "$label resolves to $got, expected under $dir"
  fi
}

# Verify a path resolves (through any number of symlink hops, e.g. the
# mkOutOfStoreSymlink -> nix-store -> repo chain home-manager creates) back
# into this repo. Used for "edit-in-place" files whose real content lives here.
check_resolves_to_repo() {
  local path="$1" label="${2:-$path}"
  if [[ -e "$path" ]]; then
    local resolved; resolved=$(realpath "$path" 2>/dev/null || echo "")
    if [[ "$resolved" == "$DOTFILES_DIR"* ]]; then
      pass "$label → $resolved"
    else
      warn_m "$label exists but resolves outside dotfiles repo: $resolved"
    fi
  else
    fail "$label missing"
  fi
}

# Same as check_resolves_to_repo, but for symlink targets that depend on
# machine-specific state outside this repo (e.g. an external workspace
# checkout that isn't guaranteed to exist on every machine this repo is
# cloned onto). A missing target here is a warn, not a hard fail.
check_resolves_to_repo_optional() {
  local path="$1" label="${2:-$path}"
  if [[ -e "$path" ]]; then
    local resolved; resolved=$(realpath "$path" 2>/dev/null || echo "")
    if [[ "$resolved" == "$DOTFILES_DIR"* ]]; then
      pass "$label → $resolved"
    else
      warn_m "$label exists but resolves outside dotfiles repo: $resolved"
    fi
  else
    warn_m "$label missing (optional: depends on external workspace)"
  fi
}

# Verify a home-manager-*generated* file exists (its real content is a
# Nix-store-managed file, not something in this repo, so we just check it's
# there rather than expecting it to resolve back into the repo).
check_nonempty() {
  local path="$1" label="${2:-$path}"
  if [[ -s "$path" ]]; then
    pass "$label exists and is non-empty"
  else
    fail "$label missing or empty"
  fi
}

# Verify a config file contains an expected pattern.
check_contains() {
  local file="$1" pattern="$2" label="$3"
  if [[ ! -f "$file" ]]; then
    fail "$label: file not found ($file)"
  elif grep -q "$pattern" "$file" 2>/dev/null; then
    pass "$label"
  else
    fail "$label  (expected pattern not found: $pattern)"
  fi
}

# Verify a file is valid JSON.
check_json() {
  local file="$1" label="${2:-$file}"
  if [[ ! -f "$file" ]]; then
    fail "$label: file not found"
  elif python3 -c "import json,sys; json.load(open(sys.argv[1]))" "$file" 2>/dev/null; then
    pass "$label is valid JSON"
  else
    fail "$label is not valid JSON"
  fi
}

echo
printf "\033[1;36m══  macOS Developer Setup: Verification  ══\033[0m\n"

# ── 1. Nix / nix-darwin / Homebrew ────────────────────────────────────────────
info "1. Nix / nix-darwin / Homebrew"
check_command nix "Nix"
if command -v darwin-rebuild >/dev/null 2>&1 || [[ -x /run/current-system/sw/bin/darwin-rebuild ]]; then
  pass "darwin-rebuild available"
else
  fail "darwin-rebuild not found — run ./bootstrap.sh"
fi
if command -v nix >/dev/null 2>&1; then
  info "Validating flake (nix flake check --no-build) …"
  if (cd "$DOTFILES_DIR" && nix flake check --no-build >/dev/null 2>&1); then
    pass "flake.nix / configuration.nix / home.nix evaluate cleanly"
  else
    fail "flake evaluation failed — run: nix flake check --no-build"
  fi
fi
check_command brew "Homebrew"
if command -v brew >/dev/null 2>&1; then
  prefix="$(brew --prefix)"
  if [[ "$prefix" == "/opt/homebrew" ]]; then
    pass "Homebrew prefix: /opt/homebrew (Apple Silicon)"
  else
    warn_m "Homebrew prefix: $prefix (expected /opt/homebrew on Apple Silicon)"
  fi
fi

# ── 2. Language Runtimes (asdf) ───────────────────────────────────────────────
info "2. Language Runtimes (asdf)"
check_command asdf "asdf"
if command -v asdf >/dev/null 2>&1; then
  for lang in nodejs python golang java; do
    if asdf current "$lang" >/dev/null 2>&1; then
      ver=$(asdf current "$lang" 2>/dev/null | awk -v l="$lang" '$1 == l {print $2}')
      tv_ver=$(grep "^${lang}" "$DOTFILES_DIR/home/.tool-versions" 2>/dev/null | awk '{print $2}')
      if [[ -n "$tv_ver" && "$ver" == "$tv_ver" ]]; then
        pass "asdf $lang: $ver (matches .tool-versions)"
      elif [[ -n "$tv_ver" ]]; then
        warn_m "asdf $lang: active=$ver, .tool-versions=$tv_ver (mismatch)"
      else
        pass "asdf $lang: $ver"
      fi
    else
      fail "asdf $lang not configured (run: ./bootstrap.sh)"
    fi
  done
  for bin in node python go java; do
    check_command "$bin" "$bin shim"
  done
fi

# ── 3. Shell Stack ────────────────────────────────────────────────────────────
info "3. Shell Stack"
if [[ "$SHELL" == *zsh* ]]; then
  pass "Login shell: zsh ($SHELL)"
else
  warn_m "Login shell is $SHELL (expected zsh) — run: chsh -s $(which zsh 2>/dev/null || echo zsh)"
fi
# Native home-manager zsh plugins — antidote was retired in favor of these.
check_contains "$HOME/.zshrc" "zsh-autosuggestions"     ".zshrc: autosuggestion enabled"
check_contains "$HOME/.zshrc" "zsh-syntax-highlighting" ".zshrc: syntax-highlighting enabled"
check_contains "$HOME/.zshrc" "starship init"           ".zshrc: initializes Starship"
check_contains "$HOME/.zshrc" "asdf"                    ".zshrc: initializes asdf shims"
check_contains "$HOME/.zshrc" "zoxide"                  ".zshrc: initializes zoxide"
check_contains "$HOME/.zshrc" "atuin"                   ".zshrc: initializes atuin"

# ── 4. CLI Tools (Homebrew: configuration.nix's homebrew.brews) ───────────────
info "4. CLI Tools (Homebrew)"
for tool in starship zoxide atuin fzf rg fd bat eza delta dust btop tldr jq tree wget \
            git gh lazygit nvim tree-sitter opencode herdr terraform stripe supabase; do
  check_from "$tool" /opt/homebrew/bin
done

# ── 4b. AI Coding CLIs ────────────────────────────────────────────────────────
info "4b. AI Coding CLIs"
check_from claude "$HOME/.local/bin" "claude (Claude Code, native installer)"
check_from agent  "$HOME/.local/bin" "agent (Cursor CLI, native installer)"
check_command codex "codex (OpenAI Codex CLI, cask)"
check_from agy /opt/homebrew/bin "agy (Antigravity CLI, cask)"
check_from pi "$HOME/.local/share/npm-global/bin" "pi (npm-globals)"
if "$DOTFILES_DIR/npm-globals.sh" check >/dev/null 2>&1; then
  pass "home/npm-globals.txt: all installed, pins match"
else
  fail "home/npm-globals.txt out of sync — run: ./npm-globals.sh check"
fi

# ── 5. Git & GitHub ───────────────────────────────────────────────────────────
info "5. Git & GitHub"
if command -v git >/dev/null 2>&1; then
  name=$(git config --get user.name  2>/dev/null || echo "")
  email=$(git config --get user.email 2>/dev/null || echo "")
  branch=$(git config --get init.defaultBranch 2>/dev/null || echo "")
  [[ -n "$name"   ]] && pass "git user.name: $name"   || fail "git user.name not set (run: ./bootstrap.sh)"
  [[ -n "$email"  ]] && pass "git user.email: $email"  || fail "git user.email not set (run: ./bootstrap.sh)"
  [[ -n "$branch" ]] && pass "git init.defaultBranch: $branch" \
                     || warn_m "git init.defaultBranch not set (will default to 'master')"
fi

# ── 6. Cloud Tools ────────────────────────────────────────────────────────────
info "6. Cloud Tools"
check_command gcloud "gcloud (Google Cloud CLI)"

# ── 7. Dotfile Wiring ─────────────────────────────────────────────────────────
info "7. Dotfile Wiring"

# Edit-in-place: real content lives in this repo, home-manager just symlinks
# (via mkOutOfStoreSymlink) so editing here takes effect without a rebuild.
check_resolves_to_repo "$HOME/.config/wezterm/wezterm.lua"          "~/.config/wezterm/wezterm.lua"
check_resolves_to_repo "$HOME/.config/ghostty/config"               "~/.config/ghostty/config"
check_resolves_to_repo "$HOME/.config/nvim/init.lua"                "~/.config/nvim/init.lua"
check_resolves_to_repo "$HOME/.config/linearmouse/linearmouse.json" "~/.config/linearmouse/linearmouse.json"
check_resolves_to_repo "$HOME/.config/herdr/config.toml"            "~/.config/herdr/config.toml"
check_resolves_to_repo "$HOME/.baby-menu/extensions"                "~/.baby-menu/extensions"
check_resolves_to_repo "$HOME/.baby-menu/preferences.json"          "~/.baby-menu/preferences.json"
check_resolves_to_repo "$HOME/.baby-menu/agents.json"               "~/.baby-menu/agents.json"
check_resolves_to_repo_optional "$HOME/Documents/workspace/my-matrix/a-utils/cheatsheets" "~/Documents/workspace/my-matrix/a-utils/cheatsheets (optional: external workspace)"
check_resolves_to_repo "$HOME/.tool-versions"                       "~/.tool-versions (-> home/.tool-versions)"
check_resolves_to_repo "$HOME/.claude/CLAUDE.md"                    "~/.claude/CLAUDE.md (-> home/AGENTS.md)"
check_resolves_to_repo "$HOME/.codex/AGENTS.md"                     "~/.codex/AGENTS.md"
check_resolves_to_repo "$HOME/.config/opencode/AGENTS.md"           "~/.config/opencode/AGENTS.md"
check_resolves_to_repo "$HOME/.pi/agent/AGENTS.md"                  "~/.pi/agent/AGENTS.md"
check_resolves_to_repo "$HOME/.gemini/AGENTS.md"                    "~/.gemini/AGENTS.md"
check_resolves_to_repo "$HOME/.claude/settings.json"                "~/.claude/settings.json"
check_resolves_to_repo "$HOME/.claude/statusline-command.sh"        "~/.claude/statusline-command.sh"
check_resolves_to_repo "$HOME/.agents/skills/smell"                 "~/.agents/skills/smell (-> home/skills/smell)"
check_resolves_to_repo "$HOME/.claude/skills/smell"                 "~/.claude/skills/smell (-> home/skills/smell)"
check_resolves_to_repo "$HOME/.gemini/config/skills/smell"          "~/.gemini/config/skills/smell (-> home/skills/smell)"
check_resolves_to_repo "$HOME/.agents/skills/commit-message"        "~/.agents/skills/commit-message (-> home/skills/commit-message)"
check_resolves_to_repo "$HOME/.claude/skills/commit-message"        "~/.claude/skills/commit-message (-> home/skills/commit-message)"
check_resolves_to_repo "$HOME/.gemini/config/skills/commit-message" "~/.gemini/config/skills/commit-message (-> home/skills/commit-message)"
check_resolves_to_repo "$HOME/.agents/skills/pr-description"        "~/.agents/skills/pr-description (-> home/skills/pr-description)"
check_resolves_to_repo "$HOME/.claude/skills/pr-description"        "~/.claude/skills/pr-description (-> home/skills/pr-description)"
check_resolves_to_repo "$HOME/.gemini/config/skills/pr-description" "~/.gemini/config/skills/pr-description (-> home/skills/pr-description)"
check_resolves_to_repo "$HOME/.agents/skills/architecture-plan"      "~/.agents/skills/architecture-plan (-> home/skills/architecture-plan)"
check_resolves_to_repo "$HOME/.claude/skills/architecture-plan"      "~/.claude/skills/architecture-plan (-> home/skills/architecture-plan)"
check_resolves_to_repo "$HOME/.gemini/config/skills/architecture-plan" "~/.gemini/config/skills/architecture-plan (-> home/skills/architecture-plan)"
if "$DOTFILES_DIR/agent-skills.sh" check >/dev/null 2>&1; then
  pass "home/agent-skills.txt: all installed"
else
  fail "home/agent-skills.txt out of sync; run: ./agent-skills.sh check"
fi

# home-manager-generated: real content is a Nix-store-managed file, not
# something in this repo — just check it exists.
check_nonempty "$HOME/.zshrc"                "~/.zshrc (home-manager generated)"
check_nonempty "$HOME/.config/starship.toml" "~/.config/starship.toml (home-manager generated)"

# ── 8. Config File Integrity ──────────────────────────────────────────────────
info "8. Config File Integrity"

GHOSTTY_CFG="$HOME/.config/ghostty/config"
check_contains "$GHOSTTY_CFG" "font-family"           "ghostty-config: font-family set"
check_contains "$GHOSTTY_CFG" "theme"                 "ghostty-config: theme set"
check_contains "$GHOSTTY_CFG" "config-file = shared.conf" "ghostty-config: loads shared.conf"
check_contains "$HOME/.config/ghostty/shared.conf" "term = xterm-256color" "ghostty shared.conf: term=xterm-256color (SSH safety)"

check_json "$HOME/.config/linearmouse/linearmouse.json" "linearmouse.json"
check_json "$HOME/.baby-menu/preferences.json" "baby-menu preferences.json"
check_json "$HOME/.baby-menu/agents.json" "baby-menu agents.json"
check_contains "$HOME/Library/Application Support/Mozilla/NativeMessagingHosts/com.8bit.bitwarden.json" "desktop_proxy" "Bitwarden Firefox manifest points at desktop_proxy"
check_nonempty "$HOME/.baby-menu/extensions/layout.tsx" "~/.baby-menu/extensions/layout.tsx"

check_contains "$HOME/.config/git/config" 'pager = "delta"' "~/.config/git/config: delta pager configured (home-manager)"

# ── 9. GUI Applications ───────────────────────────────────────────────────────
info "9. GUI Applications"
APPS=(
  "Ghostty"
  "WezTerm"
  "Visual Studio Code"
  "Grok Build"
  "Docker"
  "Google Chrome"
  "Firefox"
  "Rectangle"
  "AppCleaner"
  "Maccy"
  "LinearMouse"
  "Bitwarden"
  "OpenSuperWhisper"
  "Obsidian"
  "Granola"
  "Postman"
  "Baby Menu"
  "Whimsical"
  "Tailscale"
  "Claude"
  "ChatGPT"
  "Infinitary"
)
for app in "${APPS[@]}"; do
  if [[ -d "/Applications/$app.app" ]]; then
    pass "$app"
  else
    fail "$app not found in /Applications"
  fi
done

# ── 10. Nerd Fonts ─────────────────────────────────────────────────────────────
info "10. Nerd Fonts"
for font_pattern in "Hack" "JetBrainsMono" "FiraCode"; do
  label="${font_pattern} Nerd Font"
  # Home Manager nests fonts under ~/Library/Fonts/HomeManager/truetype/NerdFonts/<Font>/.
  if find -L "$HOME/Library/Fonts" /Library/Fonts -maxdepth 5 -type f -name "${font_pattern}*" -print -quit 2>/dev/null | grep -q .; then
    pass "$label"
  else
    warn_m "$label not detected (icons may render as boxes)"
  fi
done

# ── 11. fzf Integration ────────────────────────────────────────────────────────
info "11. fzf Integration"
check_contains "$HOME/.zshrc" "FZF_CTRL_T_OPTS" ".zshrc: fzf preview options configured"

# ── Summary ───────────────────────────────────────────────────────────────────
printf "\n\033[1;36m━━  Summary\033[0m\n"
printf "  \033[0;32m%d passed\033[0m   \033[0;33m%d warnings\033[0m   \033[0;31m%d failed\033[0m\n\n" \
  "$PASS" "$WARN" "$FAIL"

if [[ $FAIL -gt 0 ]]; then
  printf "\033[0;31mFailed checks:\033[0m\n"
  for f in "${FAILURES[@]}"; do
    printf "  \033[0;31m✗\033[0m  %s\n" "$f"
  done
  echo
  exit 1
fi

printf "\033[0;32mAll critical checks passed.\033[0m\n"
exit 0

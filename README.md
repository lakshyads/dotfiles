# macOS Developer Setup (2026)

A reproducible macOS development environment, managed with **nix-darwin** and **home-manager**, that also runs on **[Omarchy](https://omarchy.org)** (Arch Linux with Hyprland). Clone this repo onto a fresh Mac, run one script, and you get:

- A modern terminal stack (Ghostty + WezTerm) with an actively maintained cross-shell prompt (Starship)
- Language runtimes pinned per-project via asdf
- Rust-based CLI replacements for classic Unix tools, with `ls`, `cat`, `top`, and `du` aliased to theirs
- Code editors, containers, cloud tools, and developer utilities — declared once, applied atomically
- Coding-agent CLIs that share one set of global instructions (`home/AGENTS.md`) and skills (`home/skills/`)
- Everything wired together via `flake.nix`, `configuration.nix`, `home.nix`, and a bootstrap script

See [`docs/inventory.md`](docs/inventory.md) for the complete list of every installed tool, app, and runtime — including how each one is installed.

On Omarchy the same four commands (`./bootstrap.sh`, `./rebuild.sh`, `./update.sh`, `./verify.sh`) install the Linux equivalents through Omarchy's own commands and merge the personal settings over Omarchy's files — see [On Omarchy](#on-omarchy).

---

## Table of Contents

- [Quick Start](#quick-start)
  - [On Omarchy](#on-omarchy)
- [What the Setup Gives You](#what-the-setup-gives-you)
  - [Terminal & Shell](#terminal--shell)
  - [CLI Tools & Aliases](#cli-tools--aliases)
  - [Language Runtimes (via asdf)](#language-runtimes-via-asdf)
  - [Applications Installed](#applications-installed)
- [Manual Steps (After `./bootstrap.sh`)](#manual-steps-after-bootstrapsh)
  - [1. Grant Accessibility Permissions](#1-grant-accessibility-permissions-one-time-per-app)
  - [2. Configure Git Identity](#2-configure-git-identity)
  - [3. Authenticate GitHub CLI](#3-authenticate-github-cli)
  - [4. Launch Docker Desktop Once](#4-launch-docker-desktop-once)
  - [5. Sign Into GUI Apps](#5-sign-into-gui-apps)
  - [6. Authenticate Cloud CLIs](#6-authenticate-cloud-clis-as-needed)
  - [7. Authenticate Claude Code and Cursor CLI](#7-authenticate-claude-code-and-cursor-cli)
  - [8. Optional: Enable Atuin History Sync](#8-optional-enable-atuin-history-sync)
  - [9. Optional: Set Ghostty as Default Terminal](#9-optional-set-ghostty-as-default-terminal)
  - [10. Optional: Personalize Theme & Font](#10-optional-personalize-theme--font)
- [Daily Usage: Keybindings & Commands](#daily-usage-keybindings--commands)
- [Customization](#customization)
- [Updating Your Setup](#updating-your-setup)
  - [Apply config changes from another machine](#apply-config-changes-from-another-machine)
  - [Update everything](#update-everything)
  - [Update just Homebrew packages](#update-just-homebrew-packages)
  - [Roll back a bad switch](#roll-back-a-bad-switch)
  - [Update asdf plugins](#update-asdf-plugins)
- [Troubleshooting](#troubleshooting)
  - [`./bootstrap.sh` returns "permission denied"](#bootstrapsh-returns-permission-denied)
  - [`sudo: darwin-rebuild: command not found`](#sudo-darwin-rebuild-command-not-found)
  - ["command not found" on a tool that should exist](#command-not-found-on-a-tool-that-should-exist)
  - [Icons show as squares in Starship / eza](#icons-show-as-squares-in-starship--eza)
  - [Ghostty Quick Terminal doesn't respond](#ghostty-quick-terminal-doesnt-respond)
  - [SSH session looks broken](#ssh-session-looks-broken-vim--less-render-incorrectly)
  - [asdf says "No version is set"](#asdf-says-no-version-is-set-for-command-x)
  - [`darwin-rebuild switch` fails on a Homebrew step](#darwin-rebuild-switch-fails-on-a-homebrew-step)
  - [Atuin doesn't import my old history](#atuin-doesnt-import-my-old-history)
  - [Starting over on a single tool](#starting-over-on-a-single-tool)
- [Cheat Sheets & References](#cheat-sheets--references)
- [Repository Layout](#repository-layout)
- [Design Decisions (Short Version)](#design-decisions-short-version)

---

## Quick Start

On a fresh Mac:

```bash
# 1. macOS prompts for Xcode Command Line Tools on first `git` invocation.
#    If you want to trigger it explicitly:
xcode-select --install

# 2. Clone and bootstrap
git clone https://github.com/lakshyads/dotfiles.git ~/dotfiles
cd ~/dotfiles
chmod +x bootstrap.sh      # first time only; see note below
./bootstrap.sh
```

`bootstrap.sh` is the single entry point. In order, it:

1. Installs the Xcode Command Line Tools and Determinate Nix, if missing.
2. Symlinks the repo to `~/.dotfiles` (`home.nix` points every dotfile symlink through that path).
3. Checks the `user` in `flake.nix` against your macOS username and offers to fix it.
4. Runs the first `darwin-rebuild switch`: installs every CLI tool and GUI app through Homebrew (via nix-homebrew), applies macOS defaults, and wires up every dotfile symlink.
5. Registers asdf plugins and installs runtimes from `home/.tool-versions`, then installs global npm CLIs (`home/npm-globals.txt`) and third-party agent skills (`home/agent-skills.txt`).
6. Installs the Claude Code (`claude`) and Cursor (`agent`) CLIs with their own self-updating installers.
7. Prompts for your git default branch and identity.

It's designed to be re-run: some steps (Xcode CLT install, first Nix install) deliberately exit and ask you to re-run once they finish, since they need a fresh shell or a GUI installer to complete first. Pass `--full` to run without prompts (the username and git identity are reported, not asked):

```bash
./bootstrap.sh --full
```

Every step is idempotent — safe to re-run at any time. Already-applied steps are detected and skipped.

When it finishes, open Ghostty or WezTerm, run `exec zsh`, and you're in the new environment.

To verify everything installed correctly in a new shell:

```bash
./verify.sh
```

This runs non-destructive smoke tests: checks every CLI tool resolves to the channel that installs it, every dotfile symlink is wired correctly, every GUI app is installed, language runtimes match `home/.tool-versions`, npm globals and agent skills are in sync, fonts are detected, and Git is configured. It also runs `nix flake check --no-build` as its first check — that's the primary structural contract now (anything declared in `configuration.nix`/`home.nix` that fails to evaluate fails there first). Exit 0 on success, 1 with a failure summary otherwise.

After the first bootstrap, day-to-day changes to configuration go through:

```bash
./rebuild.sh              # build + apply configuration.nix / home.nix changes
./rebuild.sh --dry-run    # build only, validate before switching
```

### On Omarchy

Clone the repo anywhere, then run the same `./bootstrap.sh`. On Linux each of the four commands hands over to `platforms/omarchy/`, and every one of them first runs the read-only [compatibility check](docs/compat-check.md) and stops unless the machine is a current Omarchy install. Nix, Homebrew and asdf are not used there:

- What gets installed, and by which Omarchy command, is `platforms/omarchy/packages.tsv`.
- Personal settings are merged over Omarchy's own Ghostty, Claude Code, Herdr, Git and Bash files instead of replacing them (see [Customization](#customization) for which edits then need `./rebuild.sh`).
- `./bootstrap.sh` ends by printing the sign-ins only a person can do; the Mac's manual steps below do not apply.

The commands, who installs and updates what, the settings merges and the gotchas are in the [Omarchy cheat sheet](docs/cheatsheets/omarchy-cheatsheet.md).

> **Why `chmod +x`?** Depending on how you cloned or downloaded the repo, the executable bit on `bootstrap.sh` may not be preserved (macOS Gatekeeper strips it for quarantined files, and some git configs do too). Running `chmod +x bootstrap.sh` once fixes it permanently. If you cloned via plain `git clone` into a trusted directory, it may already be executable and this step is a no-op.

<p align="right"><a href="#table-of-contents">↑ Back to top</a></p>

---

## What the Setup Gives You

See [`docs/inventory.md`](docs/inventory.md) for a full list of what's provisioned automatically. Everything below is set up for you — no manual configuration required after running `./bootstrap.sh`.

### Terminal & Shell

- **Ghostty** and **WezTerm**, both themed `rose-pine-moon` with Hack Nerd Font. Ghostty is the fuller setup: 25M-line scrollback, split keybindings, and a Quick Terminal; WezTerm is a minimal, translucent alternative
- **Quick Terminal** (Ghostty's Quake-style dropdown) bound to ```Ctrl+` ```; see manual steps for required permission
- **Zsh** with native home-manager plugin support (autosuggestions, syntax-highlighting) — see [`home.nix`](home.nix)'s `programs.zsh` block
- **Starship** prompt showing directory, git branch + status, active language version, and command duration
- **Atuin** replacing `Ctrl+R` with a full-screen SQLite-backed history search
- **herdr**, a terminal-based agent multiplexer (tmux-style `Ctrl+B` prefix), for running multiple coding agent sessions side by side, plus a `wtnew` shell function that opens git worktrees as herdr sessions
- **Agent shortcuts**: short aliases for each coding-agent CLI, defined in `home.nix`'s `programs.zsh.shellAliases`

### CLI Tools & Aliases

Classic commands (`ls`, `cat`, `top`, `du`, `git`) are aliased to their modern replacements. Shell key bindings for history search and fuzzy file/directory picking are wired up. See [`docs/cheatsheets/modern-cli-cheatsheet.md`](docs/cheatsheets/modern-cli-cheatsheet.md) for the full alias map, key bindings, and usage reference.

### Language Runtimes (via asdf)

Versions are pinned in `home/.tool-versions` (linked to `~/.tool-versions`) — that is the only place versions are defined. On Omarchy, mise installs the same pins. Runtimes stay asdf-managed by design (not Nix-managed): asdf's per-project `.tool-versions` override, walking up the directory tree, is a workflow Nix doesn't replicate without a heavier devshell/direnv setup. See [`docs/inventory.md`](docs/inventory.md#language-runtimes) for the list of managed languages and [`docs/cheatsheets/asdf-cheatsheet.md`](docs/cheatsheets/asdf-cheatsheet.md) for version management commands.

### Applications Installed

See **[`docs/inventory.md`](docs/inventory.md)** for the full list of GUI apps, CLI tools, and language runtimes.

<p align="right"><a href="#table-of-contents">↑ Back to top</a></p>

---

## Manual Steps (After `./bootstrap.sh`)

These genuinely require human action, either because they need you to sign in, grant macOS permissions, or make personal choices. Work through them in order (on Omarchy, follow the sign-in list and Docker note `./bootstrap.sh` prints instead):

### 1. Grant Accessibility Permissions (one-time, per app)

Some apps need Accessibility permission to function. macOS will prompt on first launch, but you can pre-approve them:

**System Settings > Privacy & Security > Accessibility**, add:

- **Maccy**: required to read clipboard (app won't work without it)
- **Ghostty**: required only if you use the Quake-style Quick Terminal global hotkey (`Ctrl+\``)
- **Rectangle**: required for window snapping to work
- **LinearMouse**: required to intercept mouse events (side buttons, scroll customization)

### 2. Configure Git Identity

`./bootstrap.sh` already prompted you for this interactively. To change it later:

```bash
git config --global user.name "Your Name"
git config --global user.email "you@example.com"
git config --global init.defaultBranch main

# Optional but useful
git config --global pull.rebase true
git config --global rebase.autoStash true
```

Identity is deliberately kept out of home-manager: it lives in the mutable `~/.gitconfig`, so it can differ per machine. Shared settings (delta as the pager, `zdiff3` conflict style) live in `home/.config/git/delta.gitconfig`, which `home.nix`'s `programs.git` reads and writes to `~/.config/git/config` (on Omarchy, that file includes it instead). Full recommended git config and a workflow reference are in [`docs/cheatsheets/git-cheatsheet.md`](docs/cheatsheets/git-cheatsheet.md).

### 3. Authenticate GitHub CLI

```bash
gh auth login                   # follow prompts, choose SSH or HTTPS
```

### 4. Launch Docker Desktop Once

First launch triggers a macOS prompt to install a privileged helper. Click through it. After that, `docker` and `docker compose` work from any terminal.

On Omarchy there is no Docker Desktop, and this setup runs `docker` with `sudo`, Omarchy's default: see [Docker](docs/cheatsheets/omarchy-cheatsheet.md#docker) in the Omarchy cheat sheet.

Docker Desktop may try to append a CLI completions block to `~/.zshrc` on first launch. `~/.zshrc` is generated by home-manager, so that append doesn't survive a `./rebuild.sh`; the Docker completions path is already added in `home.nix`'s `programs.zsh.initContent`, so nothing is lost.

### 5. Sign Into GUI Apps

- **Chrome**: sign in, set as default browser if desired
- **Grok Build (Cursor) / VS Code**: sign in for settings sync
- **Maccy**: no account, but enable "Launch at Login" in its preferences
- See the [inventory section](docs/inventory.md) for other GUI apps that may require login or manual setup after first launch

### 6. Authenticate Cloud CLIs (as needed)

```bash
# Google Cloud
gcloud auth login
gcloud config set project <your-project-id>
gcloud auth application-default login   # for SDK libraries

# Skip if you don't use GCP
```

### 7. Authenticate Claude Code and Cursor CLI

```bash
claude          # first run opens browser for OAuth login
claude doctor   # verifies installation + auth
agent login     # Cursor CLI
```

Requires a paid Anthropic account (Pro, Max, Team, Enterprise, or Console with API credits). Both CLIs are installed by `bootstrap.sh` with their vendors' native installers and update themselves — see the [Claude Code cheat sheet](docs/cheatsheets/claude-code-cheatsheet.md#installation--authentication) and [Cursor CLI cheat sheet](docs/cheatsheets/cursor-cli-cheatsheet.md).

### 8. Optional: Enable Atuin History Sync

Atuin works fully offline by default. To sync history across machines (end-to-end encrypted):

```bash
atuin register -u <username> -e <email>
atuin key                    # save this somewhere safe (you'll need it on other machines)
```

Skip if you only use one Mac or don't want cloud sync.

### 9. Optional: Set Ghostty as Default Terminal

If you want `open .` and similar commands to open Ghostty instead of Terminal.app:

System Settings > Desktop & Dock > Scroll to "Default web browser / Default terminal". (Ghostty will offer to set itself as default on first launch.)

### 10. Optional: Personalize Theme & Font

The defaults are chosen carefully, but if you want to customize:

- **Ghostty theme:** edit `home/.config/ghostty/config`, change the `theme = ...` line. Preview options with `ghostty +list-themes`.
- **Font:** Hack Nerd Font is the primary terminal font (Ghostty + WezTerm). JetBrains Mono and Fira Code Nerd Fonts are also installed (via `home.nix`'s `home.packages`) as alternatives — to switch, change `font-family` in `home/.config/ghostty/config` and `config.font` in `home/.config/wezterm/wezterm.lua` to `JetBrainsMono Nerd Font` or `FiraCode Nerd Font`. Both files are edit-in-place, so no rebuild is needed.
- **Starship prompt:** edit `home/.config/starship.toml`, then run `./rebuild.sh` on the Mac (Omarchy reads the file directly).
- **Shell aliases:** edit `home.nix`'s `programs.zsh.shellAliases`, then run `./rebuild.sh`.

The config files under `home/` (terminal, editor, herdr, LinearMouse, Baby Menu, Claude Code settings, agent instructions and skills) are edit-in-place — home-manager symlinks them into place (`mkOutOfStoreSymlink`), so edits take effect immediately, no rebuild needed. The manifests (`home/npm-globals.txt`, `home/agent-skills.txt`, `home/.tool-versions`) need their install step, and anything in `configuration.nix` or `home.nix` (packages, shell aliases, a new symlink) requires `./rebuild.sh` to apply. So do the three files `home.nix` reads in at build time on the Mac: `home/.config/starship.toml`, `home/.config/git/delta.gitconfig` and `home/.config/shell/wtnew.sh`.

On Omarchy, `home/.claude/settings.json`, `home/.config/herdr/config.toml` and `home.nix`'s shell aliases are merged into Omarchy's own files, so they need `./rebuild.sh` there; the Starship, Git, `wtnew` and shared Ghostty files are read in place. See [Personal settings over Omarchy's](docs/cheatsheets/omarchy-cheatsheet.md#personal-settings-over-omarchys).

<p align="right"><a href="#table-of-contents">↑ Back to top</a></p>

---

## Daily Usage: Keybindings & Commands

| What you need | Where to look |
|---|---|
| Terminal keybindings (tabs, splits, Quick Terminal) | [`docs/cheatsheets/ghostty-cheatsheet.md`](docs/cheatsheets/ghostty-cheatsheet.md) |
| Shell history search, fuzzy file/dir picker, autosuggestions | [`docs/cheatsheets/modern-cli-cheatsheet.md`](docs/cheatsheets/modern-cli-cheatsheet.md) |
| Directory jumping (`z`) | [`docs/cheatsheets/modern-cli-cheatsheet.md`](docs/cheatsheets/modern-cli-cheatsheet.md#jumping-to-directories-zoxide) |
| `rg`, `fd`, `bat`, `eza`, `dust`, `btop` usage | [`docs/cheatsheets/modern-cli-cheatsheet.md`](docs/cheatsheets/modern-cli-cheatsheet.md) |
| Git TUI (`lg`) | [`docs/cheatsheets/lazygit-cheatsheet.md`](docs/cheatsheets/lazygit-cheatsheet.md) |
| Language runtime commands (`asdf current`, `asdf install`) | [`docs/cheatsheets/asdf-cheatsheet.md`](docs/cheatsheets/asdf-cheatsheet.md) |
| Nix / nix-darwin / home-manager commands (`darwin-rebuild`, rollback, GC) | [`docs/cheatsheets/nix-cheatsheet.md`](docs/cheatsheets/nix-cheatsheet.md) |

> **On Mac, `Alt` = `Option` (⌥).** fzf and readline docs use "Alt" historically.

<p align="right"><a href="#table-of-contents">↑ Back to top</a></p>

---

## Customization

This repo is meant to be forked and personalized. The files worth editing:

| File | What it controls |
|---|---|
| `configuration.nix` | System defaults, and every Homebrew package: all CLI tools (`homebrew.brews`, including asdf + its build deps) and GUI apps (`homebrew.casks`). Run `./rebuild.sh` after editing. |
| `home.nix` | Config only: zsh aliases/keybinds/plugins and shell init (`programs.zsh`), the Starship prompt and git config read from their plain files below, every dotfile symlink (`home.file`), plus fonts. Run `./rebuild.sh` after editing. |
| `home/.config/starship.toml`, `home/.config/git/delta.gitconfig`, `home/.config/shell/wtnew.sh` | Starship prompt, git's delta and conflict settings, and the `wtnew` shell function, shared with Omarchy. On the Mac `home.nix` reads them, so run `./rebuild.sh` after editing. |
| `home/npm-globals.txt` | Global npm CLIs (e.g. `pi`, the `*-axi` agent CLIs). `./rebuild.sh` installs anything new; `./update.sh` upgrades unpinned ones. |
| `home/agent-skills.txt` | Third-party agent skills installed with `npx skills` (e.g. `lavish`). `./rebuild.sh` installs anything new; `./update.sh` updates them all. |
| `home/.tool-versions` | Language runtime versions. Edit and run `./bootstrap.sh` (registers asdf plugins + runs `asdf install`); on Omarchy, `./rebuild.sh` installs them with mise. |
| `home/.config/wezterm/wezterm.lua` | WezTerm terminal appearance. Edit-in-place, no rebuild needed. |
| `home/.config/ghostty/config`, `shared.conf` | Ghostty terminal: `config` holds the Mac-only settings (font, theme, titlebar, splits, quick terminal, auto-update) and loads `shared.conf`, the settings Omarchy's Ghostty loads too. Edit-in-place, no rebuild needed. Reload in-app with `Cmd+Shift+,`. |
| `home/.config/nvim/` | Neovim config (lazy.nvim plugin specs under `lua/plugins/`). Edit-in-place, no rebuild needed. |
| `home/.config/herdr/config.toml` | herdr (terminal agent multiplexer) keybindings. Edit-in-place on the Mac, no rebuild needed; merged into Omarchy's file by `./rebuild.sh`. |
| `home/.config/linearmouse/linearmouse.json` | Mouse settings (side buttons, scroll direction, acceleration). Edit via the LinearMouse GUI; changes write back to the file automatically. |
| `home/.baby-menu/` | Baby Menu extensions, preferences, and custom agents. Agent edits write through the symlink; DB/caches stay under `~/.baby-menu/` only. |
| `home/AGENTS.md` | Shared agent instructions, symlinked into Claude Code, Codex, opencode, Pi, and Antigravity CLI. Cursor can read personal rules from `~/.cursor/rules/*.mdc`, but these instructions are deliberately not wired there. |
| `home/skills/` | The repo's own agent skills (`smell`, `commit-message`, `pr-description`, `architecture-plan`), symlinked into every agent's skills folder — see [`docs/inventory.md`](docs/inventory.md#shared-agent-skills). |
| `home/.claude/` | Claude Code `settings.json` (model, hooks, plugins, statusline) and `statusline-command.sh`. Edit-in-place on the Mac; on Omarchy `settings.json` is merged into Omarchy's file by `./rebuild.sh`. |
| `platforms/omarchy/packages.tsv` | How each Mac declaration is treated on Omarchy (included, an alternative, or which Omarchy command installs it). Add or remove a row whenever a declaration is added or removed; `./rebuild.sh` installs it on Omarchy. |

After any changes, commit them to your dotfiles repo. Other machines pick up changes with `git pull && ./rebuild.sh` (or `./bootstrap.sh` on a machine that hasn't been bootstrapped yet).

<p align="right"><a href="#table-of-contents">↑ Back to top</a></p>

---

## Updating Your Setup

On Omarchy, `./update.sh` runs `omarchy update`, which also runs this repo's post-update hook, then names any managed app the Omarchy channel holds back; see [Updates](docs/cheatsheets/omarchy-cheatsheet.md#updates) in the Omarchy cheat sheet. The rest of this section is the Mac's.

### Apply config changes from another machine

```bash
git pull
./rebuild.sh
```

`darwin-rebuild switch` (what `./rebuild.sh` runs) re-applies `configuration.nix` and `home.nix` in one atomic step: any newly declared Homebrew packages, any config or dotfile symlink changes; `./rebuild.sh` then installs anything new in `home/npm-globals.txt` and `home/agent-skills.txt`. `configuration.nix`'s `homebrew` block is what `darwin-rebuild switch` reads (the root `Brewfile` is a retired stub). Rebuild only installs what's missing and never upgrades or downgrades — it does **not** keep packages at latest (`onActivation.autoUpdate` only refreshes Homebrew's metadata).

For runtime version changes in `home/.tool-versions`:

```bash
./bootstrap.sh    # re-registers asdf plugins and runs `asdf install` for anything new in .tool-versions
```

### Update everything

To bump the Nix flake's own pins (nixpkgs, nix-darwin, home-manager, nix-homebrew) and upgrade Homebrew packages, the self-updating CLIs (`claude`, `agent`), asdf plugins, global npm CLIs (`home/npm-globals.txt`), and third-party agent skills (`home/agent-skills.txt`) all in one pass:

```bash
./update.sh    # then ./rebuild.sh to apply the new flake.lock, and commit it
```

### Update just Homebrew packages

Homebrew's own package *versions* (not the declared list, which comes from `configuration.nix`) update via `brew upgrade <tool>` for one tool, or the Homebrew section of `./update.sh` (`brew update`, `brew upgrade --greedy`, `brew cleanup`) for all of them. This is independent of `./rebuild.sh` — it updates the installed version of whatever `configuration.nix` already declares, it doesn't change what's declared.

### Roll back a bad switch

One of the reasons for the Nix migration — a bad `./rebuild.sh` is a one-command undo:

```bash
sudo /run/current-system/sw/bin/darwin-rebuild --rollback
```

See [`docs/cheatsheets/nix-cheatsheet.md`](docs/cheatsheets/nix-cheatsheet.md) for generation management and garbage collection.

### Update asdf plugins

```bash
asdf plugin update --all
```

<p align="right"><a href="#table-of-contents">↑ Back to top</a></p>

---

## Troubleshooting

### `./bootstrap.sh` returns "permission denied"

The executable bit wasn't preserved. One-time fix:

```bash
chmod +x bootstrap.sh
./bootstrap.sh
```

To make the fix permanent so other machines cloning the repo don't hit this, commit the mode change:

```bash
chmod +x bootstrap.sh
git add bootstrap.sh          # `git status` should show "mode change 100644 → 100755"
git commit -m "chore: make bootstrap.sh executable"
git push
```

### `sudo: darwin-rebuild: command not found`

`sudo` resets `PATH` and doesn't include where nix-darwin installs `darwin-rebuild`. Use the full path, or just use `./rebuild.sh` (already handles this):

```bash
sudo /run/current-system/sw/bin/darwin-rebuild switch --flake .#mac
```

### "command not found" on a tool that should exist

1. Did you run `./bootstrap.sh` (or `./rebuild.sh` if already bootstrapped)? It's what wires up `~/.zshrc`, PATH, and every dotfile symlink.
2. Did you restart your shell after install? Run `exec zsh` or open a new tab.
3. Check the tool is actually declared: `grep <tool> configuration.nix home.nix`.
4. For language tools (node, python, go): run `asdf current` to verify the active version is installed.

### Icons show as squares in Starship / eza

Your terminal isn't using a Nerd Font. Check `home/.config/ghostty/config`:

```
font-family = Hack Nerd Font
```

The spaces matter. See [`docs/cheatsheets/ghostty-cheatsheet.md`](docs/cheatsheets/ghostty-cheatsheet.md#themes--fonts) for details.

### Ghostty Quick Terminal doesn't respond

Accessibility permission not granted. Go to System Settings > Privacy & Security > Accessibility, add Ghostty, restart Ghostty.

### SSH session looks broken (vim / less render incorrectly)

The remote host doesn't have Ghostty's terminfo. Your `home/.config/ghostty/shared.conf` (loaded by `config`) already sets `term = xterm-256color` to avoid this, but if you removed that line, re-add it.

### asdf says "No version is set for command X"

The `.tool-versions` file references a version that isn't installed yet:

```bash
asdf install
```

See [`docs/cheatsheets/asdf-cheatsheet.md`](docs/cheatsheets/asdf-cheatsheet.md#troubleshooting) for deeper issues.

### `darwin-rebuild switch` fails on a Homebrew step

Usually means Homebrew itself needs repair:

```bash
sudo chown -R $(whoami) /opt/homebrew
brew doctor
```

See [`docs/cheatsheets/homebrew-cheatsheet.md`](docs/cheatsheets/homebrew-cheatsheet.md#common-pitfalls). Note: `brew doctor` will report this Homebrew install as "managed by Nix" (Tier 3) — that's expected since nix-homebrew owns it; ignore warnings that only apply to a plain native Homebrew install.

### Atuin doesn't import my old history

See [Shell History (atuin)](docs/cheatsheets/modern-cli-cheatsheet.md#shell-history-atuin) in the modern CLI cheat sheet.

### Starting over on a single tool

```bash
# Reinstall a Homebrew cask
brew reinstall --cask <app-name>

# Reset an asdf tool (version from .tool-versions)
asdf uninstall <language> <version>
asdf install

# Reload shell config without restarting
reload
```

<p align="right"><a href="#table-of-contents">↑ Back to top</a></p>

---

## Cheat Sheets & References

Full command references for the tools that get the most daily use. These live in `docs/cheatsheets/` so you can open them in-repo rather than fishing through web docs (this folder doubles as an Obsidian vault — see `home.nix`'s `Documents/workspace/my-matrix/a-utils/cheatsheets` symlink):

- **[Compatibility check](docs/compat-check.md)**: read-only report of how a macOS or Omarchy machine fits this repo, before anything is applied; the Omarchy setup runs it first
- **[Omarchy cheat sheet](docs/cheatsheets/omarchy-cheatsheet.md)**: the same four commands on Omarchy, who installs and updates what there, the post-update hook, gotchas
- **[Software inventory](docs/inventory.md)**: full list of GUI apps, CLI tools, and language runtimes — update this whenever `configuration.nix`, `home.nix`, or `home/.tool-versions` changes
- **[Nix cheat sheet](docs/cheatsheets/nix-cheatsheet.md)**: `darwin-rebuild` workflow, rollback, generations, garbage collection, the `homebrew.onActivation.cleanup` gotcha
- **[Homebrew cheat sheet](docs/cheatsheets/homebrew-cheatsheet.md)**: install, daily commands, nix-homebrew notes, FAQ, common pitfalls
- **[asdf cheat sheet](docs/cheatsheets/asdf-cheatsheet.md)**: plugin management, version commands, `.tool-versions` format, CI integration, troubleshooting
- **[Ghostty cheat sheet](docs/cheatsheets/ghostty-cheatsheet.md)**: default keybindings, config syntax, action reference, SSH terminfo fixes, themes and fonts
- **[Git cheat sheet](docs/cheatsheets/git-cheatsheet.md)**: daily workflow commands, branching, rebasing, undoing mistakes, stash, tags, `.gitignore` essentials, troubleshooting
- **[Lazygit cheat sheet](docs/cheatsheets/lazygit-cheatsheet.md)**: panel navigation, default keybindings, line-staging, interactive rebase workflows, custom commands
- **[Modern CLI tools cheat sheet](docs/cheatsheets/modern-cli-cheatsheet.md)**: ripgrep, fd, bat, eza, zoxide, fzf, atuin, delta, dust, btop, tldr. Usage per tool plus composition examples
- **[Vim cheat sheet](docs/cheatsheets/vim-cheat-sheet.md)**: modal editing 80/20 — motions, operators, the `[count]+operator+motion` formula
- **[Docker cheat sheet](docs/cheatsheets/docker-cheatsheet.md)**: images, containers, volumes, networks, Docker Compose, Dockerfile basics, disk cleanup, troubleshooting
- **[Claude Code cheat sheet](docs/cheatsheets/claude-code-cheatsheet.md)**: CLI flags, slash commands, keyboard shortcuts, permission modes, CLAUDE.md, hooks, MCP, subagents, models and cost
- **[Cursor CLI cheat sheet](docs/cheatsheets/cursor-cli-cheatsheet.md)**: agent modes (Agent/Plan/Ask), slash commands, cloud handoff, MCP integration, rules and skills, subagents
- **[Pi cheat sheet](docs/cheatsheets/pi-cheatsheet.md)**: minimal coding agent harness — CLI flags, slash commands, AGENTS.md/skills, packages and extensions
- **[Herdr cheat sheet](docs/cheatsheets/herdr-cheatsheet.md)**: session/workspace/tab/pane model, tmux-style keybindings, worktrees, agent integrations, socket API for scripting agents

Each is written as a skimmable reference, not a tutorial. Use them when you need to look something up.

<p align="right"><a href="#table-of-contents">↑ Back to top</a></p>

---

## Repository Layout

```
dotfiles/
├── README.md                  # this file (orientation + daily reference)
├── AGENTS.md                  # rules for coding agents working in this repo
├── CLAUDE.md                  # imports AGENTS.md for Claude Code
├── bootstrap.sh               # single entry point: fresh-machine bootstrap (idempotent)
├── rebuild.sh                 # daily use: re-apply configuration.nix/home.nix after editing
├── update.sh                  # update all package managers and tools
├── verify.sh                  # end-to-end smoke test (run after bootstrap.sh)
├── npm-globals.sh             # install/upgrade/check global npm CLIs from home/npm-globals.txt
├── agent-skills.sh            # install/update/check third-party agent skills from home/agent-skills.txt
├── compat-check.sh            # read-only macOS/Omarchy compatibility report (docs/compat-check.md)
├── flake.nix                  # Nix flake entry point (inputs, darwinConfigurations, the `user` line)
├── flake.lock                 # pinned input versions
├── configuration.nix          # system defaults + Homebrew (every CLI tool and GUI app)
├── home.nix                   # home-manager: config only — zsh/starship/git config, dotfile symlinks, fonts
├── Brewfile                   # RETIRED — pointer stub, superseded by configuration.nix
├── home/                      # edit-in-place source for home-manager's mkOutOfStoreSymlink files
│   ├── AGENTS.md              # shared agent instructions (Claude, Codex, opencode, Pi, Antigravity CLI)
│   ├── .tool-versions         # runtime versions (asdf on the Mac, mise on Omarchy)
│   ├── npm-globals.txt        # global npm CLIs (pi, *-axi, …)
│   ├── agent-skills.txt       # third-party agent skills (npx skills)
│   ├── skills/                # the repo's own agent skills (smell, commit-message, pr-description, architecture-plan)
│   ├── .claude/
│   │   ├── settings.json      # Claude Code settings (model, hooks, plugins, statusline)
│   │   └── statusline-command.sh
│   ├── .baby-menu/            # Baby Menu extensions + preferences + agents.json
│   └── .config/
│       ├── wezterm/wezterm.lua
│       ├── ghostty/           # config (Mac-only) + shared.conf (shared with Omarchy)
│       ├── starship.toml      # Starship prompt (Mac and Omarchy)
│       ├── git/delta.gitconfig  # delta pager and zdiff3 settings (Mac and Omarchy)
│       ├── shell/wtnew.sh     # wtnew, sourced by zsh on the Mac and Bash on Omarchy
│       ├── nvim/              # lazy.nvim config: init.lua, lua/{vim_config,keys,plugin}.lua, lua/plugins/
│       ├── herdr/config.toml
│       └── linearmouse/linearmouse.json
├── platforms/omarchy/         # what bootstrap/rebuild/update/verify.sh run on Linux (docs/cheatsheets/omarchy-cheatsheet.md)
│   ├── packages.tsv           # Omarchy treatment of each Mac declaration (read by compat-check.sh and rebuild.sh)
│   ├── bootstrap.sh, rebuild.sh, update.sh, verify.sh, lib.sh
│   ├── settings.sh            # how rebuild.sh merges personal settings over Omarchy's own files
│   ├── bashrc                 # the personal Bash layer ~/.bashrc sources on Omarchy
│   ├── post-update.sh         # hook omarchy update runs: npm globals, agent skills, Infinitary alpha
│   ├── infinitary-alpha.sh    # Infinitary alpha from its published Arch recipe, SHA-256 checked
│   └── mise.toml              # mise tools Omarchy installs at latest (the add-mise rows)
├── tests/                     # fixture tests: compat-check.test.sh, omarchy-setup.test.sh, shared fixtures.sh, omarchy-defaults/
└── docs/
    ├── inventory.md           # full list of installed apps, tools, and runtimes
    ├── compat-check.md        # what compat-check.sh reports, and its limits
    └── cheatsheets/           # one skimmable reference per tool (also an Obsidian vault folder)
        └── README.md          # cheatsheet index
```

<p align="right"><a href="#table-of-contents">↑ Back to top</a></p>

---

## Design Decisions (Short Version)

A few choices that drive the rest of the setup. Full context is in the cheat sheets, but the gist:

- **nix-darwin + home-manager over plain Homebrew + shell scripts**: declarative, atomically-applied config with one-command rollback (`darwin-rebuild --rollback`) beats an imperative install script with no undo. See [`docs/cheatsheets/nix-cheatsheet.md`](docs/cheatsheets/nix-cheatsheet.md).
- **Homebrew installs, Nix configures**: every CLI tool and GUI app is a Homebrew formula/cask declared in `configuration.nix` (via nix-homebrew), so an on-the-spot `brew upgrade <tool>` and `./update.sh` converge on the same state. Nix copies couldn't be upgraded individually and got shadowed by stray Homebrew copies. `home.nix` only manages config (zsh, Starship, git, symlinks) plus fonts.
- **Ghostty and WezTerm, both kept**: rather than picking one, both stay installed with a matching look (`rose-pine-moon` theme, Hack Nerd Font). Ghostty carries the keybindings and Quick Terminal; WezTerm stays a minimal alternative.
- **Native home-manager zsh plugins over Antidote**: `programs.zsh.autosuggestion`/`syntaxHighlighting` replace the Antidote plugin manager entirely — fewer moving parts, same behavior.
- **Starship over Powerlevel10k**: P10k is on life support; Starship is actively maintained and cross-shell.
- **asdf over pyenv/nvm/rbenv, and over Nix for runtimes**: one tool replaces all of them; single `.tool-versions` file per project. Kept outside Nix's management deliberately — asdf's per-project override (walking up the directory tree) is a workflow Nix doesn't replicate without a heavier devshell/direnv setup.
- **Zsh kept as login shell**: POSIX-compatible (unlike Fish) and already the macOS default.
- **Claude Code via the native installer, not the Homebrew cask**: it auto-updates in the background (channel set by `autoUpdatesChannel` in `home/.claude/settings.json`) and `claude update` works on the spot. The `claude` cask is only the desktop app.
- **Docker for all local databases**: `configuration.nix` intentionally omits `postgresql` / `redis` so they don't conflict with container-based local environments.

<p align="right"><a href="#table-of-contents">↑ Back to top</a></p>

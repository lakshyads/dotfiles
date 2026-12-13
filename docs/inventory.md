# Installed Software Inventory

> **Source of truth per install method:**
> - Every CLI tool (formulae) and GUI app (casks): `configuration.nix`'s `homebrew` block
> - Global npm CLIs: `home/npm-globals.txt` (installed by `./npm-globals.sh`)
> - Third-party agent skills: `home/agent-skills.txt` (installed by `./agent-skills.sh`)
> - Config only (zsh, Starship prompt, git config, symlinks) plus fonts and zsh completions: `home.nix`
> - Language runtime versions: `home/.tool-versions`
> - Self-updating native installers (Claude Code `claude`, Cursor `agent`): `bootstrap.sh`
>
> - How each entry is treated on Omarchy (included, an alternative, or which Omarchy command installs it): `platforms/omarchy/packages.tsv` — see the [Omarchy cheat sheet](cheatsheets/omarchy-cheatsheet.md)
>
> Update this file whenever any of the above change.

---

## Bootstrap (installed before everything else)

| Tool | Installed via | Notes |
|------|---------------|-------|
| Xcode Command Line Tools | `xcode-select --install` | Required for `git` and native compilation on macOS; installed by `bootstrap.sh` |
| Determinate Nix | `curl \| sh` (install.determinate.systems) | Nix package manager; installed by `bootstrap.sh` |
| Homebrew | Adopted by nix-homebrew (`autoMigrate = true` in `configuration.nix`) | Package manager for every CLI tool and GUI app; management itself is now declared in `configuration.nix`, not a separate bootstrap step |

---

## GUI Applications

All declared in `configuration.nix`'s `homebrew.casks` (applied via `darwin-rebuild switch`, i.e. `./bootstrap.sh` or `./rebuild.sh`).

| App | Installed via | Category | Notes |
|-----|---------------|----------|-------|
| Ghostty | `configuration.nix` (homebrew.casks) | Terminal | GPU-accelerated; replaces iTerm2 |
| WezTerm | `configuration.nix` (homebrew.casks) | Terminal | GPU-accelerated, cross-platform terminal emulator |
| Visual Studio Code | `configuration.nix` (homebrew.casks) | Editor | |
| Grok Build (formerly Cursor) | `configuration.nix` (homebrew.casks: `grok-build-app`) | Editor | AI-native code editor (renamed from `cursor`; installs `Grok Build.app` plus `cursor` and `grok-build` binaries). Can read personal rules from `~/.cursor/rules/*.mdc`; `home/AGENTS.md` is deliberately not wired there. Scans `~/.agents/skills` |
| Docker Desktop | `configuration.nix` (homebrew.casks) | Containers | Provides `docker` and `docker compose` CLIs — see [Docker cheat sheet](cheatsheets/docker-cheatsheet.md) |
| Google Chrome | `configuration.nix` (homebrew.casks) | Browser | |
| Firefox | `configuration.nix` (homebrew.casks) | Browser | |
| Google Cloud CLI | `configuration.nix` (homebrew.casks) | Cloud | Includes `gcloud`, `gsutil`, `bq`; kubectl installed on demand |
| Tailscale | `configuration.nix` (homebrew.casks: `tailscale-app`) | Networking | WireGuard-based mesh VPN (standalone app, self-updating). Also installs the `tailscale` CLI to `/usr/local/bin`. Sign in from the menu bar after first launch |
| Rectangle | `configuration.nix` (homebrew.casks) | Productivity | Keyboard-driven window tiling |
| AppCleaner | `configuration.nix` (homebrew.casks) | Productivity | Clean app uninstalls |
| Maccy | `configuration.nix` (homebrew.casks) | Productivity | Clipboard history (Cmd+Shift+C) |
| LinearMouse | `configuration.nix` (homebrew.casks) | Productivity | Mouse customization: side buttons, scroll, acceleration. Config write-back handled by `home.nix`'s `mkOutOfStoreSymlink` + `home.activation.backupLinearMouseConfig` |
| OpenSuperWhisper | `configuration.nix` (homebrew.casks) | Productivity | Open-source AI voice-to-text dictation (system-wide) |
| Obsidian | `configuration.nix` (homebrew.casks) | Productivity | Markdown-based knowledge base / note-taking. `docs/cheatsheets/` doubles as a vault folder — see `home.nix`'s `Documents/workspace/my-matrix/a-utils/cheatsheets` symlink |
| Bitwarden | `configuration.nix` (homebrew.casks) | Productivity | Password manager desktop app; unlocks the browser extensions with Touch ID. The Firefox native messaging manifest is seeded by `home.nix`'s `home.activation.bitwardenFirefoxManifest` when missing |
| Granola | `configuration.nix` (homebrew.casks) | Productivity | AI-powered notepad for meetings |
| Postman | `configuration.nix` (homebrew.casks) | API Testing | REST client |
| Baby Menu | `configuration.nix` (homebrew.casks: `kunchenguid/tap/baby-menu`) | Productivity | Agent-editable macOS menu bar — ask Claude/Codex (or a custom ACP agent) to add widgets. Extensions, `preferences.json`, and `agents.json` are edit-in-place via `home.nix`'s `mkOutOfStoreSymlink` + `home.activation.backupBabyMenuConfig` (`home/.baby-menu/`); SQLite DB and caches stay machine-local under `~/.baby-menu/` |
| Whimsical | `configuration.nix` (homebrew.casks) | Productivity | Visual workspace for flowcharts, wireframes, and docs |
| Claude (desktop) | `configuration.nix` (homebrew.casks: `claude`) | AI | Anthropic Claude desktop app |
| ChatGPT (desktop, includes Codex) | `configuration.nix` (homebrew.casks: `chatgpt`) | AI | OpenAI desktop app with ChatGPT and Codex (replaced the `codex-app` cask); global instructions symlinked from `home/AGENTS.md` to `~/.codex/AGENTS.md` |
| Infinitary | `configuration.nix` (homebrew.casks: `infinitary-labs/tap/infinitary@alpha`) | AI | Open-source AI studio desktop app (alpha channel) coordinating a crew of local coding agents; updates managed by Homebrew |

---

## CLI Tools & Utilities

### Version control & core utilities

Installed via `configuration.nix` (homebrew.brews), unless noted otherwise.

| Tool | Description |
|------|-------------|
| `git` | Version control; config written to `~/.config/git/config` by `home.nix`'s `programs.git` (`package = null`, so the binary is Homebrew's) |
| `gh` | GitHub CLI |
| `jq` | JSON processor |
| `tree` | Directory tree visualizer |
| `wget` | HTTP downloader |
| `nvim` (neovim) | Modal text editor — see `home/.config/nvim/` for the full lazy.nvim config |
| `tree-sitter` (formula `tree-sitter-cli`) | Parser generator CLI; nvim-treesitter shells out to it to compile Neovim's syntax parsers |

### Modern CLI replacements

Installed via `configuration.nix` (homebrew.brews), unless noted otherwise.

| Tool | Replaces | Description |
|------|----------|-------------|
| `rg` (ripgrep) | `grep` | Fast recursive search; respects `.gitignore` |
| `fd` | `find` | Intuitive file finder; parallel, regex by default |
| `bat` | `cat` | Syntax-highlighted file viewer with line numbers |
| `eza` | `ls` | Modern listing with icons, git status, tree view |
| `zoxide` (`z`) | `cd` | Learns habits; jump to dirs by partial name — shell init in `home.nix`'s `programs.zsh.initContent` |
| `fzf` | — | Fuzzy finder for history, files, branches, processes — shell integration in `home.nix`'s `programs.zsh.initContent` |
| `delta` | `diff` pager | Syntax-highlighted, side-by-side git diffs (formula `git-delta`); pager config in `home/.config/git/delta.gitconfig`, read by `home.nix`'s `programs.git.settings` on the Mac and included from `~/.config/git/config` on Omarchy |
| `lazygit` (`lg`) | — | Full terminal UI for git |
| `btop` | `top` / `htop` | Modern resource monitor with graphs |
| `dust` | `du` | Tree-based disk usage visualizer |
| `tldr` | `man` (common cases) | Simplified man pages with real examples (formula `tlrc`; the `tldr` formula is disabled) |
| `atuin` | `~/.zsh_history` | SQLite-backed shell history with search — shell init in `home.nix`'s `programs.zsh.initContent` |

### AI coding CLIs

| Tool | Installed via | Description |
|------|---------------|-------------|
| `claude` | Anthropic's native installer (`bootstrap.sh`, into `~/.local/bin`) | Anthropic Claude Code CLI. Auto-updates in the background (channel: `autoUpdatesChannel` in `home/.claude/settings.json`); `claude update` on the spot. Global config (`CLAUDE.md` from `home/AGENTS.md`, `settings.json`, `statusline-command.sh`) symlinked via home-manager into `~/.claude/` |
| `codex` | `configuration.nix` (homebrew.casks: `codex`) | OpenAI Codex CLI — coding agent in terminal |
| `opencode` | `configuration.nix` (homebrew.brews) | AI coding agent, built for the terminal |
| `pi` | npm (`@earendil-works/pi-coding-agent` in `home/npm-globals.txt`, installed by `./npm-globals.sh` into `~/.local/share/npm-global`) | Minimal coding agent harness ([pi.dev](https://pi.dev)); global instructions at `~/.pi/agent/AGENTS.md` |
| `agent` / `cursor-agent` | Cursor's native installer (`bootstrap.sh`, into `~/.local/bin`) | Cursor's agent CLI; self-updating, `agent update` on the spot — aliased to `aa` in `home.nix`'s `programs.zsh.shellAliases` |
| `agy` | `configuration.nix` (homebrew.casks: `antigravity-cli`) | Google Antigravity CLI: terminal interface for Antigravity agents. Auto-updates disabled so Homebrew (`brew upgrade --cask antigravity-cli` / `./update.sh`) manages upgrades. Global instructions symlinked from `home/AGENTS.md` to `~/.gemini/AGENTS.md`; repo skills symlinked into `~/.gemini/config/skills/` |

#### Agent-facing npm CLIs

All declared in `home/npm-globals.txt` and installed by `./npm-globals.sh` into `~/.local/share/npm-global`.

| Tool | Description |
|------|-------------|
| `gh-axi`, `lavish-axi`, `tasks-axi`, `quota-axi`, `chrome-devtools-axi` | Agent-facing CLIs; the Claude Code `SessionStart` hooks in `home/.claude/settings.json` call `gh-axi`, `chrome-devtools-axi`, and `lavish-axi` |
| `chrome-devtools-mcp` | Chrome DevTools MCP server for agents |
| `acpx` | Agent Client Protocol (ACP) CLI |

#### Shared agent skills

Claude Code, Codex CLI, Cursor, OpenCode, Pi, and Antigravity CLI all read the same open `SKILL.md` format (YAML frontmatter with `name`/`description`, then markdown instructions). Codex, Cursor, OpenCode, and Pi scan `~/.agents/skills` natively; Claude Code reads `~/.claude/skills` and Antigravity CLI reads `~/.gemini/config/skills`, so `home.nix` symlinks each skill into all three directories from one canonical copy in this repo's `home/skills/<name>/`.

| Skill | Canonical source | Symlinked into |
|-------|-------------------|-----------------|
| `smell` | `home/skills/smell/SKILL.md` | `~/.agents/skills/smell`, `~/.claude/skills/smell`, `~/.gemini/config/skills/smell` |
| `commit-message` | `home/skills/commit-message/SKILL.md` | `~/.agents/skills/commit-message`, `~/.claude/skills/commit-message`, `~/.gemini/config/skills/commit-message` |
| `pr-description` | `home/skills/pr-description/SKILL.md` | `~/.agents/skills/pr-description`, `~/.claude/skills/pr-description`, `~/.gemini/config/skills/pr-description` |
| `architecture-plan` | `home/skills/architecture-plan/SKILL.md` | `~/.agents/skills/architecture-plan`, `~/.claude/skills/architecture-plan`, `~/.gemini/config/skills/architecture-plan` |

Third-party skills are declared in `home/agent-skills.txt` and installed by `./agent-skills.sh` with `npx skills add <source> --skill <name> -g`: a real copy in `~/.agents/skills`, symlinked into `~/.claude/skills` and `~/.gemini/config/skills`. `./update.sh` runs `npx skills update -g`.

| Skill | Source repo | Notes |
|-------|-------------|-------|
| `lavish` | `kunchenguid/lavish-axi` | Discovery stub for the `lavish-axi` CLI, which it runs via `npx -y lavish-axi` |

Skills generated by other tools (e.g. `no-mistakes`) aren't managed by this repo.

See [git cheatsheet — Code smell review](cheatsheets/git-cheatsheet.md#code-smell-review), [git cheatsheet — Commit message conventions](cheatsheets/git-cheatsheet.md#commit-message-conventions), and [git cheatsheet — Pull request description conventions](cheatsheets/git-cheatsheet.md#pull-request-description-conventions) for usage. `architecture-plan` has no cheat sheet; its `SKILL.md` is the reference.

### Terminal multiplexing

| Tool | Installed via | Description |
|------|---------------|-------------|
| `herdr` | `configuration.nix` (homebrew.brews) | Agent multiplexer for the terminal (tmux-style `Ctrl+B` prefix bindings) — config in `home/.config/herdr/config.toml` |

### Cloud, infrastructure & payments CLIs

| Tool | Installed via | Description |
|------|---------------|-------------|
| `terraform` | `configuration.nix` (homebrew.brews, tap: `hashicorp/tap`) | Infrastructure-as-code CLI |
| `stripe` | `configuration.nix` (homebrew.brews: `stripe-cli`) | Stripe CLI: webhook testing, API calls |
| `supabase` | `configuration.nix` (homebrew.brews, tap: `supabase/tap`) | Supabase CLI: local dev stack, migrations, edge functions |

### Shell productivity

| Tool | Installed via | Description |
|------|---------------|-------------|
| `starship` | `configuration.nix` (homebrew.brews) | Cross-shell prompt (replaces Powerlevel10k); config in `home/.config/starship.toml`, generated into place by `home.nix` on the Mac and read through `STARSHIP_CONFIG` on Omarchy |

Zsh plugin management (autosuggestions, syntax-highlighting, completion) is native to home-manager now — see [Zsh plugins](#zsh-plugins) below. Antidote and `.zsh_plugins.txt` were retired.

### Zsh plugins

**Retired.** Antidote (the plugin manager) and `.zsh_plugins.txt` no longer exist. Their functionality is replaced by home-manager's native `programs.zsh` toggles, declared directly in `home.nix`:

| Former plugin | Now |
|--------|---------|
| `zsh-users/zsh-autosuggestions` | `programs.zsh.autosuggestion.enable = true` |
| `zsh-users/zsh-syntax-highlighting` | `programs.zsh.syntaxHighlighting.enable = true` |
| `zsh-users/zsh-completions` | `home.packages`' `zsh-completions` + `programs.zsh.enableCompletion = true`, with the extra completion fpath wired in `programs.zsh.initContent` |

### Language version manager

| Tool | Installed via | Description |
|------|---------------|-------------|
| `asdf` | `configuration.nix` (homebrew.brews) | Manages language runtimes via `.tool-versions`. Kept Homebrew-managed and outside Nix by design — see README's Design Decisions. |

### Post-install integration

| Tool | Installed via | Description |
|------|---------------|-------------|
| fzf key bindings | `source <(fzf --zsh)` in `home.nix`'s `programs.zsh.initContent` | Wires `Ctrl+T`, `Ctrl+R`, `Alt+C` into Zsh — no separate install script needed anymore |

### Build & compilation support

| Tool | Installed via | Required by |
|------|---------------|-------------|
| `coreutils` | `configuration.nix` (homebrew.brews) | asdf on macOS |
| `openssl@3` | `configuration.nix` (homebrew.brews) | Python and Node native modules |
| `readline` | `configuration.nix` (homebrew.brews) | Python build |
| `xz` | `configuration.nix` (homebrew.brews) | Python build |

### Developer fonts

Installed via `home.nix`'s `home.packages` (Nix nerd-fonts derivations), not Homebrew casks.

| Font | Use |
|------|-----|
| Hack Nerd Font | Primary system font (Ghostty + WezTerm default) |
| JetBrains Mono Nerd Font | Alternative — see README "Personalize Theme & Font" for how to switch |
| Fira Code Nerd Font | Alternative with strong ligatures |

---

## Language Runtimes

Managed by **asdf** on the Mac and by **mise** on Omarchy. Versions are declared in **`home/.tool-versions`** — that is the only source of truth for version numbers. Edit that file and run `./bootstrap.sh` (or `asdf install` directly) to add or change a version; on Omarchy, run `./rebuild.sh`. Deliberately kept outside Nix's management — see README's Design Decisions for why.

| Language | `.tool-versions` key |
|----------|----------------------|
| Node.js | `nodejs` |
| Python | `python` |
| Go | `golang` |
| Java | `java` |

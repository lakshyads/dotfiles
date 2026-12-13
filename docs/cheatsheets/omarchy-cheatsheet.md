---
tag:
  - type/cheatsheet
  - topic/omarchy
  - topic/package-management
related:
  - "[[homebrew-cheatsheet]]"
  - "[[asdf-cheatsheet]]"
  - "[[herdr-cheatsheet]]"
---

# Omarchy Cheat Sheet

How this repository runs on [Omarchy](https://omarchy.org) (Arch Linux with Hyprland), for example on the Linux side of a dual-boot Apple Silicon Mac. The same four commands work on both systems: on Linux each one hands over to `platforms/omarchy/<same name>`, and the Mac bodies are untouched. What gets installed is [`platforms/omarchy/packages.tsv`](../../platforms/omarchy/packages.tsv); the readiness report is [`docs/compat-check.md`](../compat-check.md).

---

## The four commands

```bash
cd ~/dotfiles                # wherever the checkout is
./compat-check.sh            # read-only report; every command below runs it first
./rebuild.sh --dry-run       # list every install and link; runs and writes nothing
./bootstrap.sh               # first run: ~/.dotfiles, Git identity if missing, rebuild, sign-in list, Docker note
./rebuild.sh                 # install what is missing, link and merge what is not; a second run does nothing
./update.sh                  # link the post-update hook, `omarchy update`, then name what the channel holds back
./verify.sh                  # exit 1 on a missing install, link or merge this setup owns, or a conflicting command
./verify.sh > ~/verify-report.txt 2>&1   # keep a report to share
```

Every command stops before changing anything unless `./compat-check.sh` exits 0, which it does only on a current Omarchy install. A legacy Omarchy Mac install, a package install with an old checkout still at `~/.local/share/omarchy`, or another Linux exits 2 and is left alone.

## Who installs what

| Treatment in `packages.tsv` | Installed by | Kept current by |
|---|---|---|
| `default` | Omarchy's base install (re-added by `omarchy pkg add` if removed) | `omarchy update` |
| `add-pacman` | one `omarchy pkg add <every missing package>` (one password prompt); a name missing from the local package index is left out with a warning, since one unknown name would stop the whole install | `omarchy update` |
| `add-agent` | `omarchy install ai cli <command>` (adds the account switcher, Herdr hooks and agent rules) | `omarchy update` |
| `add-aur` | `omarchy pkg aur add <package>` | `omarchy update` (AUR step) |
| `add-mise` | `mise install`, from [`platforms/omarchy/mise.toml`](../../platforms/omarchy/mise.toml), linked as `~/.config/mise/conf.d/dotfiles.toml` | `omarchy update` (`mise up`) |
| `add-recipe` | `platforms/omarchy/infinitary-alpha.sh install` | the post-update hook |
| `add-npm` | `./npm-globals.sh` (Node from mise) | the post-update hook |
| `alternative` | nothing: Omarchy ships another tool for the job | Omarchy |
| `web-or-mac` | nothing | - |

Runtime pins: `~/.tool-versions` links to `home/.tool-versions` and `rebuild.sh` runs `mise install` from the home folder, so mise installs the same versions asdf does on the Mac. mise reads asdf's names (`nodejs`, `golang`).

`rebuild.sh` also runs `omarchy default editor nvim` and links `~/.dotfiles`, the repo's own skills (into `~/.agents/skills`, `~/.claude/skills` and `~/.gemini/config/skills`), the Claude Code status line script and the hook. A file or folder already in the way is moved to `<name>.backup-<date>-<time>`, never deleted. Omarchy's own skill links stay.

## Personal settings over Omarchy's

Omarchy keeps writing to its own config files (theme sync, agent hooks, migrations), so `rebuild.sh` layers the personal settings on top of them instead of replacing them, on every run. Nothing under `/usr/share/omarchy` is touched. Before the first change to one of Omarchy's files, its original is kept once as `<file>.omarchy-default`; later runs never replace that copy.

| Omarchy file | What `rebuild.sh` does | Stays Omarchy's |
|---|---|---|
| `~/.config/ghostty/config` (only when Ghostty is installed) | appends one `config-file` line loading [`home/.config/ghostty/shared.conf`](../../home/.config/ghostty/shared.conf) last | font and colors (its theme and font menus); the Mac's titlebar, Cmd splits, quick terminal and auto-update are in the Mac-only `config` |
| `~/.claude/settings.json` | merges [`home/.claude/settings.json`](../../home/.claude/settings.json) in with `jq`: its keys win, each hook list keeps Omarchy's entries and adds the missing ones | `theme` (written by Omarchy's theme sync); `autoUpdatesChannel` is left out because pacman updates Claude Code. Never a link: Omarchy's theme sync replaces the file with `mv` |
| `~/.config/herdr/config.toml` | the repo's `[keys]` table replaces Omarchy's; every other repo key is set in its table | `[update] version_check = false` (pacman owns Herdr) and `[theme] name = "terminal"` (follows the Omarchy theme), plus Omarchy's comments and order |
| `~/.config/git/config` | appends an `[include]` of [`home/.config/git/delta.gitconfig`](../../home/.config/git/delta.gitconfig) | everything else; identity stays in `~/.gitconfig` |
| `~/.bashrc` | appends one guarded line sourcing [`platforms/omarchy/bashrc`](../../platforms/omarchy/bashrc): `home.nix`'s aliases (generated into `~/.local/state/dotfiles/aliases.bash` on every rebuild), the npm prefix on `PATH`, the Claude Code hooks variable, the Starship prompt from `home/.config/starship.toml`, fzf previews, `wtnew` and Atuin | Omarchy's Bash setup, which runs first; its agent account switcher stays first on `PATH` |
| `~/.agents/AGENTS.md` | becomes a link to `home/AGENTS.md`; any rules written in it are kept as a backup first (a file holding only Omarchy's header comment has none) | Omarchy's links from each agent's rules file to it, which now reach `home/AGENTS.md`. Antigravity's is `~/.gemini/config/AGENTS.md`; Antigravity reads that and the Mac's `~/.gemini/AGENTS.md` both, so no second link is made |
| `~/.config/nvim` | Omarchy's LazyVim folder moves whole to `~/.config/nvim-lazyvim` (`NVIM_APPNAME=nvim-lazyvim nvim` still opens it), then links to `home/.config/nvim` | - |

A setting removed from the repo's Claude Code or Herdr file is not removed from the merged file: the merge only adds and overrides. Remove it there by hand, or restore `<file>.omarchy-default` and run `./rebuild.sh`.

## Updates

`omarchy update` (also the menu's Update) runs every file in `~/.config/omarchy/hooks/post-update.d/` near its end. This repository's hook, [`platforms/omarchy/post-update.sh`](../../platforms/omarchy/post-update.sh), runs:

```bash
./npm-globals.sh update      # unpinned npm globals to latest ("already latest" when unchanged); pins stay
./agent-skills.sh update     # npx skills update -g, then any missing skill
platforms/omarchy/infinitary-alpha.sh update   # newer alpha recipe, checked, then makepkg -si
```

A failing hook only prints `Hook failed: …`; the rest of the update still runs. The hook never pulls this checkout and never changes a pin: run `git pull` and `./rebuild.sh` yourself for that.

### The channel caps versions

`omarchy update` upgrades pacman packages only as far as this machine's Omarchy channel holds them. The stable channel serves a snapshot that Omarchy moves forward from time to time, so an update can finish cleanly (`there is nothing to do`) while an app is behind its maker's release. `./rebuild.sh` never upgrades at all: it installs only what is missing.

`./update.sh` ends with a **Held back by the `<channel>` channel** section that names each package `packages.tsv` manages that is behind, and why:

- `the edge channel has <version>`: Omarchy has packaged it, but not on your channel yet. A later `omarchy update` brings it once the channel catches up.
- `<maker> has released <version>, which no Omarchy channel packages yet`: no channel has it, so no update can install it yet. Claude Desktop is read this way, from Anthropic's Debian package index; it cannot update itself on Linux.

The section only reads: it compares against a throwaway copy of the edge channel's databases, so it never asks for a password or changes the channel.

```bash
omarchy channel current           # stable, rc, edge or dev
omarchy channel set edge          # moves the whole system to edge (sudo); this setup stays on stable
```

Language runtimes are not capped by the channel: `mise up` keeps them at the versions in [`home/.tool-versions`](../../home/.tool-versions) and only reports newer ones. Change the pins there to move them.

## Docker

Omarchy ships Docker Engine, Compose and Buildx in place of Docker Desktop, and `docker.socket` starts the daemon on first use. **This setup runs `docker` with `sudo`**, Omarchy's default: Omarchy keeps every account out of the `docker` group, because that group can act as root without a password. Without `sudo`, `docker` and `docker compose` stop with `permission denied while trying to connect to the docker API at unix:///var/run/docker.sock`.

```bash
sudo docker ps
sudo docker compose up -d
```

arm64 images run natively. amd64 images run under emulation through `qemu-x86_64`, which Omarchy registers with the kernel: slower, and they see 4 KiB memory pages instead of the machine's 16 KiB.

```bash
sudo docker run --rm --platform linux/arm64 alpine sh -c 'echo "$(uname -m) page $(getconf PAGESIZE)"'   # aarch64 page 16384
sudo docker run --rm --platform linux/amd64 alpine sh -c 'echo "$(uname -m) page $(getconf PAGESIZE)"'   # x86_64 page 4096
```

`supabase start` reaches Docker as you, so it stops with the same permission denied. It needs Omarchy's Sudoless Docker; turn that on only if you need it, because any program running as you can then drive the daemon and, through a container, act as root on the machine:

```bash
omarchy setup security sudoless docker   # same as the menu's Setup > Security > Sudoless Docker; asks your password
# then reboot: the new group applies only to sessions started after it
docker info                              # answers without sudo once the reboot applied it
omarchy remove security sudoless docker  # back to Omarchy's default, also after a reboot
```

`./bootstrap.sh` ends with a Docker note saying this. `./verify.sh` shows a Docker row: information while `docker` runs with `sudo`, a warning while Sudoless Docker waits for a reboot, and ✓ once it is on. It never fails on Docker access.

## Omarchy commands used here

```bash
omarchy pkg add <pkg...>          # install Arch packages that are missing (sudo)
omarchy pkg aur add <pkg...>      # same, from the AUR through yay
omarchy install ai cli <agent>    # claude, codex, opencode, cursor-agent, agy, …
omarchy install ai cli --check <agent>   # exit 0 when installed
omarchy default editor nvim       # the editor Omarchy's launchers open
omarchy sudo docker               # exit 0 when docker needs sudo now; --configured: after the next reboot
omarchy update                    # packages, AUR, mise tools, migrations, then hooks
omarchy hook install post-update <file>  # Omarchy's own way to add a hook (rebuild.sh links instead)
```

## Infinitary alpha by hand

What `infinitary-alpha.sh` does, step by step, when you want to see it:

```bash
curl -fsSL https://downloads.getinfinitary.com/feeds/infinitary-builds.json |
  jq '.channels.alpha | {version, recipe: .systems.linux.arm64.arch}'
# then, with that url and sha256:
cd "$(mktemp -d)" && curl -fL -o PKGBUILD <url> &&
  printf '%s  %s\n' <sha256> PKGBUILD | sha256sum -c && makepkg -si
```

The script refuses a recipe whose SHA-256 does not match, or whose address is outside the release's own download folder. It records the installed recipe's checksum in `~/.local/state/dotfiles/infinitary-alpha.sha256`, so the hook rebuilds only when a new alpha is published.

## Gotchas

- **Pi**: Omarchy ships Pi as a package, so `npm-globals.sh` skips its npm entry on Linux; an npm copy would shadow it.
- **WezTerm**: not installed on Omarchy; Omarchy's default terminal runs Herdr. Its config link is Mac-only.
- **Herdr's merge is line by line**: a value spread over several lines in either file stops it, leaving the file as it is; `./compat-check.sh` then reports `~/.config/herdr` as a conflict.
- **Java and Python pins**: whether mise names the Java vendor build the same way and has a Python build for ARM Linux shows only on a real install; `./verify.sh` reports a pin mise could not install as missing.
- **Tests**: `tests/omarchy-setup.test.sh` runs the four commands against a throwaway Omarchy machine with stand-ins for every outside command, seeded with Omarchy's own default settings files from [`tests/omarchy-defaults/`](../../tests/omarchy-defaults/README.md). It proves the calls and file changes, not what Omarchy's commands do on a real boot.

# Compatibility check (`./compat-check.sh`)

A read-only report of how a machine fits these dotfiles, on **macOS** or **[Omarchy](https://omarchy.org)**. It shows what is already there, what Omarchy replaces, what could be added and what conflicts, before anything is changed, and it is the gate the Omarchy setup runs first.

```bash
./compat-check.sh          # readable report, grouped by section
./compat-check.sh --tsv    # one record per line: section, key, status, detail
tests/compat-check.test.sh # fixture tests (see below)
```

This check itself does not install, migrate, update or configure anything. On Linux, `bootstrap.sh`, `rebuild.sh`, `update.sh` and `verify.sh` hand over to their Omarchy versions in `platforms/omarchy/`, which run this check first and stop unless it exits 0; `verify.sh` there judges its `--tsv` records. How those commands install and update things is in the [Omarchy cheat sheet](cheatsheets/omarchy-cheatsheet.md).

---

## What it reports

| Section | What it tells you |
|---|---|
| Platform | macOS version, or the Linux distribution; CPU family: Apple Silicon (also under Rosetta), Intel Mac, other ARM (Snapdragon, generic), x86_64; memory page size (Apple Silicon Linux uses 16 KiB pages) |
| Omarchy | Edition (current, legacy or ambiguous), version, channel (stable, rc, edge, dev) and how old the local package index is |
| Software | Every Mac declaration (Homebrew formulae and casks in `configuration.nix`, the native installers in `bootstrap.sh`, `home/npm-globals.txt`) and third-party skills (`home/agent-skills.txt`). On macOS: installed or missing. On Omarchy: installed, available in the local package index, an Omarchy alternative, missing, not applicable, or unknown, judged by the row's treatment (a pacman package, an agent, an AUR package, a mise tool, a recipe-built package or an npm global) |
| Executables | For each command: which copy runs first on `PATH`, who owns it (Homebrew, a pacman package, npm, mise, asdf, `~/.local/bin`, Nix) and which other copies it hides. A mise tool's install folder and mise's shim for it are one copy, not a hidden second one: an interactive Omarchy terminal has both on `PATH` |
| Runtimes | The pins in `home/.tool-versions`: installed through asdf (Mac) or mise (Omarchy), and any mise config that declares a different version |
| Links | Every link `home.nix` declares, plus, on Linux, Omarchy's shared `~/.agents/AGENTS.md`, the mise tools file (`~/.config/mise/conf.d/dotfiles.toml`), the post-update hook (`~/.config/omarchy/hooks/post-update.d/dotfiles`), `~/.config/git/config` and `~/.bashrc`: linked into this checkout, missing, linked elsewhere, or an unmanaged file in the way. Mac-only links (Baby Menu, LinearMouse, WezTerm, the Obsidian vault) are marked as such on Linux. On Linux, `~/.gemini/AGENTS.md` is `ok` without its own link when Omarchy's `~/.gemini/config/AGENTS.md`, which Antigravity also reads, leads to `home/AGENTS.md`. On Linux, Ghostty, Herdr, Claude Code's `settings.json`, Git and Bash are merged into Omarchy's own files instead of linked: each is `ok` once `./rebuild.sh` would leave it as it is, compared with the same functions it writes with ([`platforms/omarchy/settings.sh`](../platforms/omarchy/settings.sh)), and Ghostty is `n/a` while it is not installed |

Statuses: `ok`, `installed`, `available`, `alternative`, `missing`, `n/a`, `info`, `warn`, `shadowed`, `conflict`, `ambiguous`, `legacy`, `unknown`, `unverified`.

The Omarchy treatment of each Mac entry lives in [`platforms/omarchy/packages.tsv`](../platforms/omarchy/packages.tsv). The Mac declarations stay the source of truth; that file only says, per entry, whether Omarchy includes it, offers an alternative, or where it comes from (its header lists the treatments). A declaration without a row, a row without a declaration, or an unrecognized treatment is reported as `unknown`, and the tests fail on it.

## How the edition is decided

Omarchy 4 installs as packages: `omarchy` (or `omarchy-dev` on edge) with its files in `/usr/share/omarchy`. The check reads the same local facts Omarchy's own commands use, without running them:

- **Version**: the `omarchy-dev` or `omarchy` package version in pacman's local database.
- **Channel**: edge when `omarchy-dev` and `omarchy-settings-dev` are installed; otherwise stable or rc from the Omarchy mirror in `/etc/pacman.d/mirrorlist`, cross-checked with the `pkgs.omarchy.org` server in `/etc/pacman.conf`; dev when `OMARCHY_PATH` points away from `/usr/share/omarchy`.
- **Legacy Omarchy Mac**: the markers Omarchy's updater warns about: an `[omarchy-aarch64]` repository, Arch Linux ARM's retired `[aur]` mirror, or a restricted `Usage` on `[omarchy]`. Omarchy's [Mac guide](https://omarchy.org/manual/mac-support/#coming-from-omarchy-mac) says such installs need a fresh install, not an upgrade.
- **Old checkouts**: a real git checkout at `~/.local/share/omarchy` (pre-4 Omarchy, legacy Omarchy Mac, or a fork). A link there to `/usr/share/omarchy` is what the upgrade to Omarchy 4 leaves behind and is not a problem.

The `omarchy-mac` package is installed on current Apple Silicon installs too, so it is reported but never decides the edition. A current package together with legacy markers or an old checkout is reported as `ambiguous`.

Exit code: `0` on macOS or a current Omarchy install; `2` when the edition is legacy, ambiguous, unknown or another Linux, which is where any later setup step must stop; `64` on a usage error.

## What it never does

- No network access, and no package index refresh: availability comes from the sync databases already on disk, read as they are, with their date shown.
- No package manager, version manager, installer, `sudo`, `omarchy` command, plugin or shell startup file is run or sourced. It reads files directly (pacman's `desc` and `files` records, `pacman.conf`, mise TOML files, `package.json` files, link targets) and calls only `uname`, `getconf`, `sw_vers`, `sysctl`, `tar` (to list a sync database) and, on Linux, `jq` (to compare Claude Code's settings with their merge).
- No account data: sign-in state, tokens, Git identity and remotes are not read, except an old Omarchy checkout's remote to tell its kind.
- Private details are redacted: the home folder prints as `~`, folders under it that are not dot-folders as `~/<private-path>`, this checkout as `<dotfiles>`, other users' homes as `/<user-home>`, and a fork's owner as `<other-owner>`. User, host and machine identifiers are never printed.

Executables are looked up on the `PATH` of the process that runs the check. A login shell can add more, so run it from the shell you normally use.

## Simulated versus real

The tests in `tests/compat-check.test.sh` (with the builders in `tests/fixtures.sh`, shared with `tests/omarchy-setup.test.sh`) build throwaway machines (a system root, a home folder and a `PATH`) in a temporary folder using Omarchy's real on-disk formats, and run the check against them. They cover fresh and existing installs, stable, rc and edge channels, legacy, ambiguous and unknown editions, Apple Silicon, Snapdragon, generic ARM and x86, Intel and Rosetta Macs, conflicts, shadowed commands and missing tools. Each run also proves the check is read-only: package managers, network clients and `sudo` are replaced by tripwires, and the fixture tree must be unchanged afterwards. `COMPAT_ROOT` and `COMPAT_PATH` are the seams the tests use; `TEST_BASH` runs the tests under another Bash, such as macOS's Bash 3.2.

Fixtures simulate a machine. These need a real Omarchy boot and are not proven by them:

- the actual edition, channel, page size and package owners on the installed system;
- whether Omarchy's sync databases and file lists look exactly as modeled;
- app launches, Docker access, ARM container images, browser integration, agent sign-in, and native code on 16 KiB pages.

## What acts on the report

The Omarchy setup installs, updates, links and merges what `packages.tsv`, its own link list and its settings merges name (see the [Omarchy cheat sheet](cheatsheets/omarchy-cheatsheet.md)); the Omarchy `verify.sh` fails on any of those rows that is not `ok`.

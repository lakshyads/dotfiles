# platforms/omarchy/settings.sh: how the personal settings sit on top of
# Omarchy's own files; sourced, never run.
#
# rebuild.sh writes what these functions print, and compat-check.sh compares
# it with what is there, so a file counts as merged exactly when a rebuild
# would leave it as it is. Every function here only reads and prints.
#
# The caller sets DOTFILES_DIR to the checkout before sourcing this file.
# Paths written into Omarchy's files go through ~/.dotfiles, as every link does.

# shellcheck shell=bash
# shellcheck disable=SC2034  # the SETTINGS_ constants are read by the scripts that source this

# Each block is appended once, at the end of Omarchy's file, so it loads
# after Omarchy's own settings. Its last line is how a later run finds it.
SETTINGS_GHOSTTY_BLOCK='# Personal Ghostty settings from the dotfiles checkout, loaded last (added by its ./rebuild.sh)
config-file = ?"~/.dotfiles/home/.config/ghostty/shared.conf"'
SETTINGS_GIT_BLOCK='# Shared delta settings from the dotfiles checkout (added by its ./rebuild.sh)
[include]
	path = ~/.dotfiles/home/.config/git/delta.gitconfig'
SETTINGS_BASHRC_BLOCK='# Personal shell settings from the dotfiles checkout (added by its ./rebuild.sh)
[[ -r ~/.dotfiles/platforms/omarchy/bashrc ]] && source ~/.dotfiles/platforms/omarchy/bashrc'

# Generated from home.nix at every rebuild; platforms/omarchy/bashrc sources it.
SETTINGS_ALIASES="$HOME/.local/state/dotfiles/aliases.bash"

# settings_append <file> <block>: the file with the block appended, or as it
# is when the block's last line is already in it. A missing file reads as empty.
settings_append() {
  local file="$1" block="$2"
  if [[ -f "$file" ]] && grep -qxF -- "${block##*$'\n'}" "$file"; then
    cat "$file"
    return
  fi
  if [[ -s "$file" ]]; then
    cat "$file"
    [[ -z "$(tail -c 1 "$file")" ]] || echo
    echo
  fi
  printf '%s\n' "$block"
}

# settings_claude <live settings.json> <repo settings.json>: the live file
# with the repo's settings merged in. The repo's keys win, objects merge key
# by key, each hook event's list keeps Omarchy's entries and adds the repo's
# missing ones, a theme already set stays (Omarchy's theme sync writes it),
# and autoUpdatesChannel is left out because pacman updates Claude Code. A
# missing live file reads as {}. Fails, printing nothing, on invalid JSON.
settings_claude() {
  local live="$1" mine="$2"
  [[ -s "$live" ]] || live=/dev/null
  jq -n --slurpfile l "$live" --slurpfile m "$mine" '
    ($l[0] // {}) as $live
    | ($m[0] | del(.autoUpdatesChannel)) as $mine
    | ($live * ($mine | del(.hooks)))
    | if $live | has("theme") then .theme = $live.theme else . end
    | (reduce (($mine.hooks // {}) | to_entries[]) as $e (($live.hooks // {});
        .[$e.key] = ((.[$e.key] // []) as $have
          | $have + [$e.value[] | select(. as $h | any($have[]; . == $h) | not)]))) as $hooks
    | if $hooks == {} then . else .hooks = $hooks end'
}

# settings_herdr <live config.toml> <repo config.toml>: Omarchy's Herdr config
# with the repo's [keys] table in place of Omarchy's and every other repo key
# set in its table, added after the table's last key, or in a new table at the
# end. Omarchy's comments and order stay. Two values always stay Omarchy's:
# [update] version_check, because pacman owns the Herdr binary, and [theme]
# name, which follows the terminal's Omarchy theme. Fails, printing nothing,
# on a line it cannot place, such as a value spread over several lines. A
# missing live file reads as empty, giving the repo's config alone.
settings_herdr() {
  local live="$1"
  [[ -f "$live" ]] || live=/dev/null
  awk '
    function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
    function table_of(line) { sub(/^[ \t]*\[+/, "", line); sub(/\].*$/, "", line); return trim(line) }
    function key_of(line) { sub(/=.*/, "", line); return trim(line) }
    function protected(t, k) { return (t == "update" && k == "version_check") || (t == "theme" && k == "name") }
    # Brackets outside quotes must balance, so a value is on one line.
    function balanced(line,   i, c, q, depth) {
      sub(/^[^=]*=/, "", line); depth = 0; q = ""
      for (i = 1; i <= length(line); i++) {
        c = substr(line, i, 1)
        if (q != "") { if (c == q) q = ""; continue }
        if (c == "\"" || c == "\047") q = c
        else if (c == "#") break
        else if (c == "[" || c == "{") depth++
        else if (c == "]" || c == "}") depth--
      }
      return depth == 0 && q == ""
    }
    function kind(line) {
      if (line ~ /^[ \t]*(#.*)?$/) return "blank"
      if (line ~ /^[ \t]*\[/) return "table"
      if (line ~ /^[ \t]*[A-Za-z0-9_."-]+[ \t]*=/) return balanced(line) ? "key" : "bad"
      return "bad"
    }
    function fail(why) { print "settings_herdr: " why > "/dev/stderr"; failed = 1; exit 1 }

    # Prints the buffered table: its lines up to its last key, the repo keys
    # it does not have yet, then its trailing comments and blank lines.
    function flush(   i, at, k) {
      if (cur == "keys") {
        if (!keys_done) for (i = 1; i <= nkeys_block; i++) out[++nout] = keys_block[i]
        keys_done = 1; nbuf = 0; return
      }
      at = lastkey
      if (at == 0) { at = (cur == "") ? 0 : 1; if (cur == "") for (i = 1; i <= nbuf; i++) if (buf[i] !~ /^[ \t]*$/) at = i }
      for (i = 1; i <= at; i++) out[++nout] = buf[i]
      for (i = 1; i <= nmine[cur]; i++) {
        k = mine_key[cur, i]
        if (!((cur, k) in used) && !protected(cur, k)) out[++nout] = mine_line[cur, k]
      }
      for (i = at + 1; i <= nbuf; i++) out[++nout] = buf[i]
      seen[cur] = 1; nbuf = 0; lastkey = 0
    }

    FNR == NR {
      k = kind($0)
      if (k == "bad") fail("cannot place line " FNR " of the repo file")
      if (k == "table") { t = table_of($0); if (!(t in mine_seen)) { mine_seen[t] = 1; mine_tables[++nmt] = t } }
      if (k == "table" && t == "keys") { in_keys = 1; keys_block[++nkeys_block] = $0; next }
      if (k == "table") { in_keys = 0; next }
      if (in_keys) { keys_block[++nkeys_block] = $0; next }
      if (k == "key") { kk = key_of($0); mine_line[t, kk] = $0; mine_key[t, ++nmine[t]] = kk }
      next
    }
    FNR == 1 { cur = ""; nbuf = 0; lastkey = 0; t = "" }
    {
      k = kind($0)
      if (k == "bad") fail("cannot place line " FNR " of the live file")
      if (k == "table") { flush(); cur = table_of($0); buf[++nbuf] = $0; next }
      if (cur == "keys") next
      if (k == "key") {
        kk = key_of($0)
        if ((cur, kk) in mine_line && !protected(cur, kk)) { buf[++nbuf] = mine_line[cur, kk]; used[cur, kk] = 1 }
        else buf[++nbuf] = $0
        lastkey = nbuf
        next
      }
      buf[++nbuf] = $0
    }
    END {
      if (failed) exit 1
      flush()
      for (i = 1; i <= nmt; i++) {
        t = mine_tables[i]
        if (t == "keys") { if (keys_done) continue; out[++nout] = ""; for (j = 1; j <= nkeys_block; j++) out[++nout] = keys_block[j]; continue }
        if (t in seen) continue
        out[++nout] = ""; out[++nout] = "[" t "]"
        for (j = 1; j <= nmine[t]; j++) if (!protected(t, mine_key[t, j])) out[++nout] = mine_line[t, mine_key[t, j]]
      }
      # Trailing blank lines from the repo [keys] block would otherwise grow by
      # one each time the block moves to the end.
      while (nout > 0 && out[nout] ~ /^[ \t]*$/) nout--
      for (i = 1; i <= nout; i++) print out[i]
    }
  ' "$2" "$live"
}

# settings_aliases <home.nix>: programs.zsh.shellAliases as Bash aliases,
# each value copied as written. reload runs exec zsh on the Mac; here it
# restarts Bash instead. A value with a quote or backslash is skipped and
# named, since copying it into Bash quoting could change what it runs.
settings_aliases() {
  awk '
    /^[ \t]*shellAliases[ \t]*=[ \t]*\{/ { on = 1; next }
    on && /^[ \t]*\};/ { exit }
    on && /^[ \t]*("[^"]+"|[A-Za-z0-9_.-]+)[ \t]*=[ \t]*".*";[ \t]*$/ {
      line = $0
      sub(/^[ \t]*/, "", line)
      name = line; sub(/[ \t]*=.*/, "", name); gsub(/"/, "", name)
      value = line; sub(/^[^=]*=[ \t]*"/, "", value); sub(/";[ \t]*$/, "", value)
      if (value ~ /[\\\047]/) { print "settings_aliases: skipped " name ": a quote or backslash in its value" > "/dev/stderr"; next }
      if (name == "reload" && value == "exec zsh") value = "exec bash"
      printf "alias -- %s=\047%s\047\n", name, value
    }
  ' "$1"
}

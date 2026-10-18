#!/usr/bin/env bash
# install.sh: install, update or remove the Claude (supervisor) + Gemini (implementer)
# orchestration in any git repository. Everything it installs is local tooling and is
# git-ignored, so it never ends up in a commit.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  install.sh [--git-exclude] [--no-agy-setup] <repo>   install or update
  install.sh --uninstall [--purge] <repo>              remove

Options:
  --git-exclude    write the ignore rules to .git/info/exclude (never committed, invisible)
                   instead of .gitignore
  --no-agy-setup   do not merge the read-only command allowlist into the Antigravity CLI
                   global settings (~/.gemini/antigravity-cli/settings.json)
  --uninstall      remove the orchestration files and ignore rules from <repo>
  --purge          with --uninstall, also delete the run history in .gemini-runs/
EOF
}

SRC=$(cd "$(dirname "${BASH_SOURCE[0]}")/template" && pwd)
MODE=install GIT_EXCLUDE=0 AGY_SETUP=1 PURGE=0 TARGET=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --git-exclude) GIT_EXCLUDE=1 ;;
    --no-agy-setup) AGY_SETUP=0 ;;
    --uninstall) MODE=uninstall ;;
    --purge) PURGE=1 ;;
    -h|--help) usage; exit 0 ;;
    -*) echo "error: unknown option $1" >&2; usage >&2; exit 2 ;;
    *) TARGET=$1 ;;
  esac
  shift
done
[[ -n "$TARGET" ]] || { usage >&2; exit 2; }
TARGET=$(cd "$TARGET" && pwd)
git -C "$TARGET" rev-parse --show-toplevel >/dev/null 2>&1 \
  || { echo "error: $TARGET is not a git repository. Run 'git init' there first." >&2; exit 1; }
[[ "$(git -C "$TARGET" rev-parse --show-toplevel)" == "$TARGET" ]] \
  || { echo "error: pass the repository root: $(git -C "$TARGET" rev-parse --show-toplevel)" >&2; exit 1; }
command -v jq >/dev/null || { echo "error: jq is required (sudo apt install jq)" >&2; exit 1; }

# Files overwritten on every update vs. files created once and then owned by the user.
PRESERVED=(.claude/gemini/config.env .claude/gemini/PROJECT.md)
mapfile -t MANAGED < <(cd "$SRC" && find .claude/gemini .claude/skills/gemini-implement -type f | sed 's|^\./||' | sort)

# Paths that must never be committed.
IGNORED=(CLAUDE.local.md .claude/settings.local.json .claude/gemini/ .claude/skills/gemini-implement/ .gemini-runs/)
IGNORE_BEGIN="# >>> claude-gemini-orchestration: local AI tooling, never commit >>>"
IGNORE_END="# <<< claude-gemini-orchestration <<<"
MD_BEGIN="<!-- claude-gemini-orchestration:start"
MD_END="<!-- claude-gemini-orchestration:end -->"

GITIGNORE="$TARGET/.gitignore"
EXCLUDE=$(cd "$TARGET" && realpath -m "$(git rev-parse --git-path info/exclude)")
SETTINGS_LOCAL="$TARGET/.claude/settings.local.json"
OUR_RULES=$(jq -c '.permissions.allow + ["Write(.gemini-runs/**)"]' "$SRC/.claude/settings.local.json")

say() { printf '  %-9s %s\n' "$1" "$2"; }

is_tracked() { [[ -n $(git -C "$TARGET" ls-files -- "$1") ]]; }

# Remove the managed block (between markers) from a Markdown file; delete the file if empty.
remove_md_block() {
  local f=$1
  [[ -f "$f" ]] && grep -qF "$MD_BEGIN" "$f" || return 0
  awk -v b="$MD_BEGIN" -v e="$MD_END" 'index($0,b)==1{skip=1} !skip{print} skip&&index($0,e)==1{skip=0}' "$f" \
    | sed -e :a -e '/^\n*$/{$d;N;ba' -e '}' >"$f.tmp"
  if [[ -z $(tr -d '[:space:]' <"$f.tmp") ]] && ! is_tracked "${f#"$TARGET"/}"; then
    rm -f "$f" "$f.tmp"; say remove "${f#"$TARGET"/}"
  else
    mv "$f.tmp" "$f"; say clean "${f#"$TARGET"/} (orchestration block removed)"
  fi
}

# Remove the ignore block (and the v1 one-liner) from an ignore file; delete it if we left it empty.
remove_ignore_block() {
  local f=$1
  [[ -f "$f" ]] || return 0
  grep -qF -e "$IGNORE_BEGIN" -e "# Claude/Gemini orchestration run artifacts" "$f" || return 0
  awk -v b="$IGNORE_BEGIN" -v e="$IGNORE_END" '
    $0==b {skip=1; next}
    skip && $0==e {skip=0; next}
    skip {next}
    $0=="# Claude/Gemini orchestration run artifacts" {legacy=1; next}
    legacy && $0==".gemini-runs/" {legacy=0; next}
    {legacy=0; print}' "$f" | sed -e :a -e '/^\n*$/{$d;N;ba' -e '}' >"$f.tmp"
  if [[ "$f" == "$GITIGNORE" && -z $(tr -d '[:space:]' <"$f.tmp") ]] && ! is_tracked .gitignore; then
    rm -f "$f" "$f.tmp"; say remove ".gitignore"
  else
    mv "$f.tmp" "$f"
  fi
}

add_ignore_block() {
  local f=$1
  mkdir -p "$(dirname "$f")"
  [[ -s "$f" && -n $(tail -c1 "$f") ]] && echo >>"$f"
  [[ -s "$f" ]] && echo >>"$f"
  {
    echo "$IGNORE_BEGIN"
    echo "# Local AI orchestration (Claude supervises, Gemini implements). Installed by"
    echo "# install.sh from the claude-gemini skeleton. These files are personal tooling and"
    echo "# must NOT be committed."
    printf '%s\n' "${IGNORED[@]}"
    echo "$IGNORE_END"
  } >>"$f"
}

# Remove our permission rules from a Claude settings file; delete the file if nothing is left.
remove_rules() {
  local f=$1
  [[ -f "$f" ]] || return 0
  jq -e --argjson ours "$OUR_RULES" '(.permissions.allow // []) | any(. as $r | $ours | index($r))' "$f" >/dev/null 2>&1 || return 0
  jq --argjson ours "$OUR_RULES" '
      .permissions.allow = ((.permissions.allow // []) - $ours)
      | if .permissions.allow == [] then del(.permissions.allow) else . end
      | if .permissions == {} then del(.permissions) else . end' "$f" >"$f.tmp"
  if [[ $(jq -c . "$f.tmp") == "{}" ]] && ! is_tracked "${f#"$TARGET"/}"; then
    rm -f "$f" "$f.tmp"; say remove "${f#"$TARGET"/}"
  else
    mv "$f.tmp" "$f"; say clean "${f#"$TARGET"/} (orchestration permissions removed)"
  fi
}

prune_empty_dirs() {
  for d in .claude/skills .claude; do rmdir "$TARGET/$d" 2>/dev/null || true; done
}

if [[ "$MODE" == uninstall ]]; then
  echo "Uninstalling from $TARGET"
  rm -rf "$TARGET/.claude/gemini" "$TARGET/.claude/skills/gemini-implement"
  say remove ".claude/gemini/ .claude/skills/gemini-implement/"
  remove_md_block "$TARGET/CLAUDE.local.md"
  remove_md_block "$TARGET/CLAUDE.md"
  remove_rules "$SETTINGS_LOCAL"
  remove_rules "$TARGET/.claude/settings.json"
  if [[ $PURGE -eq 1 ]]; then
    rm -rf "$TARGET/.gemini-runs"; say remove ".gemini-runs/"
    remove_ignore_block "$GITIGNORE"; remove_ignore_block "$EXCLUDE"
  else
    echo "  note      .gemini-runs/ kept (run history) and still ignored; use --purge to delete it"
  fi
  prune_empty_dirs
  echo "Done. The read-only allowlist in ~/.gemini/antigravity-cli/settings.json was left in place."
  exit 0
fi

echo "Installing into $TARGET"

# 1. Migrate from v1, which wrote into tracked files (CLAUDE.md, .claude/settings.json).
remove_md_block "$TARGET/CLAUDE.md"
remove_rules "$TARGET/.claude/settings.json"

# 2. Skeleton files.
for rel in "${MANAGED[@]}"; do
  dst="$TARGET/$rel"
  mkdir -p "$(dirname "$dst")"
  if [[ " ${PRESERVED[*]} " == *" $rel "* && -e "$dst" ]]; then
    say keep "$rel"
  else
    [[ -e "$dst" ]] && say update "$rel" || say install "$rel"
    cp "$SRC/$rel" "$dst"
  fi
done
chmod +x "$TARGET/.claude/gemini/bin/gemini-run"

# 3. Claude instructions: CLAUDE.local.md is loaded automatically and is personal by convention.
remove_md_block "$TARGET/CLAUDE.local.md" >/dev/null
[[ -s "$TARGET/CLAUDE.local.md" ]] || : >"$TARGET/CLAUDE.local.md"
cat "$SRC/CLAUDE.local.md" >>"$TARGET/CLAUDE.local.md"
say write "CLAUDE.local.md"

# 4. Claude permissions in the personal settings file (merged, never replaces your rules).
if [[ -f "$SETTINGS_LOCAL" ]]; then
  jq -s '.[0] as $a | .[1] as $b | ($a * $b)
         | .permissions.allow = ((($a.permissions.allow // []) + ($b.permissions.allow // []))
                                 | map(select(. != "Write(.gemini-runs/**)")) | unique)' \
     "$SETTINGS_LOCAL" "$SRC/.claude/settings.local.json" >"$SETTINGS_LOCAL.tmp"
  mv "$SETTINGS_LOCAL.tmp" "$SETTINGS_LOCAL"
  say merge ".claude/settings.local.json"
else
  cp "$SRC/.claude/settings.local.json" "$SETTINGS_LOCAL"
  say install ".claude/settings.local.json"
fi

# 5. Ignore rules (replace any previous block, in either location).
remove_ignore_block "$GITIGNORE"
remove_ignore_block "$EXCLUDE"
if [[ $GIT_EXCLUDE -eq 1 ]]; then
  add_ignore_block "$EXCLUDE"; say write ".git/info/exclude (ignore rules)"
else
  [[ -f "$GITIGNORE" ]] && say update ".gitignore (ignore rules)" || say create ".gitignore (ignore rules)"
  add_ignore_block "$GITIGNORE"
fi

# 6. Verify that nothing installed can be committed.
PROBLEMS=0
for p in CLAUDE.local.md .claude/settings.local.json .claude/gemini/ORCHESTRATION.md \
         .claude/skills/gemini-implement/SKILL.md .gemini-runs/probe; do
  if ! git -C "$TARGET" check-ignore -q --no-index "$p"; then
    echo "  WARNING   $p is not ignored by git" >&2; PROBLEMS=1
  fi
done
TRACKED=$(git -C "$TARGET" ls-files -- "${IGNORED[@]}")
if [[ -n "$TRACKED" ]]; then
  echo "  WARNING   these files are already tracked by git and would still be committed:" >&2
  printf '            %s\n' $TRACKED >&2
  echo "            untrack them (keeping the files) with: git rm -r --cached <path>" >&2
  PROBLEMS=1
fi
[[ $PROBLEMS -eq 0 ]] && say verify "all orchestration files are ignored by git"

# 7. Antigravity CLI: allow read-only shell commands, so headless turns are not aborted.
if [[ $AGY_SETUP -eq 1 ]]; then
  AGY_SETTINGS="$HOME/.gemini/antigravity-cli/settings.json"
  RULES=$(grep -vE '^[[:space:]]*(#|$)' "$SRC/.claude/gemini/agy-allow.txt" | jq -R '"command(" + . + ")"' | jq -sc .)
  mkdir -p "$(dirname "$AGY_SETTINGS")"
  [[ -s "$AGY_SETTINGS" ]] || echo '{}' >"$AGY_SETTINGS"
  MISSING=$(jq -r --argjson r "$RULES" '$r - (.permissions.allow // []) | .[]' "$AGY_SETTINGS")
  if [[ -n "$MISSING" ]]; then
    cp -p "$AGY_SETTINGS" "$AGY_SETTINGS.bak-claude-gemini"
    jq --argjson r "$RULES" '.permissions.allow = (((.permissions.allow // []) + $r) | unique)' \
       "$AGY_SETTINGS" >"$AGY_SETTINGS.tmp"
    cat "$AGY_SETTINGS.tmp" >"$AGY_SETTINGS" && rm -f "$AGY_SETTINGS.tmp"
    say agy "added $(wc -l <<<"$MISSING") read-only command rules to $AGY_SETTINGS"
    say agy "backup: $AGY_SETTINGS.bak-claude-gemini"
  else
    say agy "read-only command rules already present"
  fi
fi

prune_empty_dirs
echo
command -v agy >/dev/null || echo "warning: 'agy' (Antigravity CLI) not found in PATH."
echo "Done. Open Claude Code in $TARGET and describe what you want implemented."

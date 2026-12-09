#!/usr/bin/env bash
# FFS LOCKED SPLASH guard (rule: ~/.claude/rules/ffs-splash-lock.md, skill: ffs-splash).
# Fails when a file imports @shopify/react-native-skia, or when a splash file
# (app/index.tsx, app/splash.tsx, any *Splash* screen, RayCanvas, rayShaderSource)
# picks a path with Platform.OS / Platform.select. One GL splash everywhere, no Skia.
#
# Files listed in scripts/ffs-splash-guard-baseline.txt are known drift that predates
# this guard. They are allowed until removed, nothing new may join them. When you
# clean one up, delete its line. Run: npm run check:splash  (or bash this file).
set -euo pipefail
die() { echo "ffs-splash-guard: ERROR: $*" >&2; exit 2; }
command -v git >/dev/null 2>&1 || die "git is not available"
if ! root="$(git rev-parse --show-toplevel)"; then
  die "cannot resolve Git worktree root"
fi
[ -n "$root" ] && cd -- "$root" || die "cannot enter Git worktree root"
# Inspect the index/worktree explicitly; a broken repository is never a clean scan.
git --no-optional-locks status --porcelain >/dev/null || die "cannot inspect Git worktree status"

git_matches() {
  local status
  if git grep "$@"; then
    return 0
  else
    status=$?
    # grep's no-match status is expected; all other failures are fatal.
    [ "$status" -eq 1 ] && return 0
    die "git grep failed (exit $status); splash scan incomplete"
  fi
}

baseline_file="scripts/ffs-splash-guard-baseline.txt"
baseline=""
[ -f "$baseline_file" ] && baseline="$(grep -v '^\s*#' "$baseline_file" | sed '/^\s*$/d' | tr -d '\r')"

skia="$(git_matches --untracked -l -E "['\"]@shopify/react-native-skia['\"/]" -- \
  '*.ts' '*.tsx' '*.js' '*.jsx' '*.mjs' '*.cjs' ':!**/node_modules/**')"

split="$(git_matches --untracked -l -E "Platform\.(OS|select)" -- \
  'app/index.tsx' 'app/splash.tsx' \
  '**/app/index.tsx' '**/app/splash.tsx' '**/*Splash*.tsx' '**/*Splash*.ts' \
  '**/RayCanvas.tsx' '**/rayShaderSource.ts' ':!**/node_modules/**')"

fail=0
report() { # kind, list
  local f
  while IFS= read -r f; do
    [ -z "$f" ] && continue
    if printf '%s\n' "$baseline" | grep -qxF "$1 $f"; then continue; fi
    echo "FAIL [$1] $f"
    fail=1
  done <<< "$2"
}
report skia "$skia"
report split "$split"

# Baseline lines that no longer match: nudge to delete them so the list only shrinks.
while IFS= read -r line; do
  [ -z "$line" ] && continue
  kind="${line%% *}"; f="${line#* }"
  case "$kind" in
    skia)  list="$skia" ;;
    split) list="$split" ;;
    *) echo "FAIL bad baseline line: $line"; fail=1; continue ;;
  esac
  printf '%s\n' "$list" | grep -qxF "$f" || echo "note: baseline entry is clean now, delete it: $line"
done <<< "$baseline"

if [ "$fail" -ne 0 ]; then
  echo
  echo "FFS splash lock: no Skia imports and no Platform.OS splash split. Use the GL SplashScreen from the ffs-splash skill."
  exit 1
fi
echo "ffs-splash-guard: OK (no new Skia imports or splash Platform splits)"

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
cd "$(git rev-parse --show-toplevel)"

baseline_file="scripts/ffs-splash-guard-baseline.txt"
baseline=""
[ -f "$baseline_file" ] && baseline="$(grep -v '^\s*#' "$baseline_file" | sed '/^\s*$/d' | tr -d '\r')"

skia="$(git grep --untracked -l -E "['\"]@shopify/react-native-skia['\"/]" -- \
  '*.ts' '*.tsx' '*.js' '*.jsx' '*.mjs' '*.cjs' ':!**/node_modules/**' || true)"

split="$(git grep --untracked -l -E "Platform\.(OS|select)" -- \
  '**/app/index.tsx' '**/app/splash.tsx' '**/*Splash*.tsx' '**/*Splash*.ts' \
  '**/RayCanvas.tsx' '**/rayShaderSource.ts' ':!**/node_modules/**' || true)"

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

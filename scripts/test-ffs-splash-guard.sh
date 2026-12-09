#!/usr/bin/env bash
# Self-contained fixtures only: never modify the caller's index or splash files.
set -euo pipefail
source_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
scratch="$(mktemp -d /tmp/ffs-splash-guard.XXXXXXXX)"
trap 'case "$scratch" in /tmp/ffs-splash-guard.*) rm -rf -- "$scratch" ;; esac' EXIT
# Do not inherit a parent worktree/index into the disposable repositories.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
mkdir -p "$scratch/repo/scripts" "$scratch/repo/app" "$scratch/nonrepo"
cp "$source_dir/ffs-splash-guard.sh" "$scratch/repo/scripts/"
cd "$scratch/repo"
git init -q
git config user.name 'Guard regression test'
git config user.email 'guard-test@example.invalid'
printf 'export default {};\n' > app/index.tsx
git add .
git -c core.hooksPath=/dev/null commit -qm 'Clean fixture'
guard="$PWD/scripts/ffs-splash-guard.sh"
expect() {
  local wanted="$1" label="$2" pattern="$3" status=0
  shift 3
  "$@" > "$scratch/output" 2>&1 || status=$?
  if { [ "$wanted" = pass ] && [ "$status" -ne 0 ]; } ||
     { [ "$wanted" = fail ] && [ "$status" -eq 0 ]; } ||
     ! grep -qF "$pattern" "$scratch/output"; then
    echo "FAIL: $label (exit $status)" >&2
    cat "$scratch/output" >&2
    exit 1
  fi
  if [ "$wanted" = fail ] && grep -qF 'ffs-splash-guard: OK' "$scratch/output"; then
    echo "FAIL: $label printed a success message" >&2
    exit 1
  fi
  echo "PASS: $label (exit $status)"
}
expect pass 'clean repository / grep no matches' 'ffs-splash-guard: OK' bash "$guard"

for state in modified staged untracked; do
  for kind in skia os select; do
    git reset -q --hard HEAD
    file=app/index.tsx
    if [ "$state" = untracked ]; then file=app/TestSplash.tsx; fi
    case "$kind" in
      skia) printf "import { Canvas } from '@shopify/react-native-skia';\n" > "$file"; rule=skia ;;
      os) printf 'const platform = Platform.OS;\n' > "$file"; rule=split ;;
      select) printf 'const platform = Platform.select({});\n' > "$file"; rule=split ;;
    esac
    if [ "$state" = staged ]; then git add -- "$file"; fi
    expect fail "$state $kind violation" "FAIL [$rule] $file" bash "$guard"
    if [ "$state" = untracked ]; then rm -- "$file"; fi
  done
done
git reset -q --hard HEAD

# Baseline entries remain exact kind/path exemptions; clean entries remain notes.
printf 'const platform = Platform.OS;\n' > app/index.tsx
printf '# Fixture baseline\r\nsplit app/index.tsx\r\n' > scripts/ffs-splash-guard-baseline.txt
expect pass 'exact baseline exemption with CRLF' 'ffs-splash-guard: OK' bash "$guard"
printf 'skia app/index.tsx\n' > scripts/ffs-splash-guard-baseline.txt
expect fail 'baseline kind must match' 'FAIL [split] app/index.tsx' bash "$guard"
git reset -q --hard HEAD
printf 'split app/index.tsx\n' > scripts/ffs-splash-guard-baseline.txt
expect pass 'stale baseline note' 'note: baseline entry is clean now' bash "$guard"
rm -- scripts/ffs-splash-guard-baseline.txt

expect fail 'invalid GIT_DIR' 'cannot resolve Git worktree root' env GIT_DIR="$scratch/missing" bash "$guard"
(cd "$scratch/nonrepo"; expect fail 'non-repository' 'cannot resolve Git worktree root' bash "$guard")
printf 'corrupt index\n' > "$scratch/bad-index"
expect fail 'corrupt index' 'cannot inspect Git worktree status' env GIT_INDEX_FILE="$scratch/bad-index" bash "$guard"

# Inject errors after successful root/status checks, including either grep scan.
git() {
  case "${GUARD_FAULT:-}:$*" in
    invocation:*) return 127 ;;
    status:*status*) return 128 ;;
    skia:grep*shopify*|split:grep*Platform*) return 128 ;;
  esac
  command git "$@"
}
export -f git
for fault in invocation status skia split; do
  expect fail "git $fault failure" 'ffs-splash-guard: ERROR:' env GUARD_FAULT="$fault" bash "$guard"
done
echo "All splash guard regression tests passed."

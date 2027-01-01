#!/usr/bin/env bash
#
# Unified syntax, ShellCheck, and test suite runner for local dev, Docker, and CI.
#

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
cd "$REPO_ROOT"

RUNNER_TMP="$(mktemp -d)"
cleanup_runner_tmp() {
  [ -n "${RUNNER_TMP:-}" ] && rm -rf "$RUNNER_TMP"
}
trap cleanup_runner_tmp EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

usage() {
  cat >&2 <<EOF
Usage: $0 [--require-shellcheck]
EOF
}

run_find_sorted_nul() {
  local out_file="$1"
  shift
  local raw_file="$RUNNER_TMP/find.raw"
  rm -f "$raw_file" "$out_file"

  if ! find "$@" -print0 > "$raw_file"; then
    printf 'Error: File enumeration failed: find %s\n' "$*" >&2
    return 1
  fi

  if ! LC_ALL=C sort -z < "$raw_file" > "$out_file"; then
    printf 'Error: Sorting enumerated files failed\n' >&2
    return 1
  fi
}

require_shellcheck=0
while [ "$#" -gt 0 ]; do
  case "$1" in
    --require-shellcheck)
      require_shellcheck=1
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      printf 'Error: Unknown option: %s\n' "$1" >&2
      usage
      exit 1
      ;;
  esac
  shift
done

posix_sh_files=()
for f in shell/*.sh; do
  [ -f "$f" ] && posix_sh_files+=("$f")
done

bash_files=()
for f in install.sh uninstall.sh bash/.bashrc bash/.bash_profile bash/*.bash; do
  [ -f "$f" ] && bash_files+=("$f")
done

bash_enum_file="$RUNNER_TMP/bash_files.nul"
run_find_sorted_nul "$bash_enum_file" ./scripts ./tests -type f -name '*.sh' ! -path './tests/fixtures/*'
while IFS= read -r -d '' f; do
  bash_files+=("${f#./}")
done < "$bash_enum_file"

if [ "${#bash_files[@]}" -eq 0 ]; then
  printf 'Error: No Bash scripts discovered for validation\n' >&2
  exit 1
fi

printf '==> Checking POSIX sh syntax (%d files)\n' "${#posix_sh_files[@]}"
for f in "${posix_sh_files[@]}"; do
  sh -n "$f"
done

printf '==> Checking Bash syntax (%d files)\n' "${#bash_files[@]}"
for f in "${bash_files[@]}"; do
  bash -n "$f"
done

shellcheck_targets=("${posix_sh_files[@]+"${posix_sh_files[@]}"}" "${bash_files[@]}")
if command -v shellcheck >/dev/null 2>&1; then
  printf '==> Running ShellCheck (%d files)\n' "${#shellcheck_targets[@]}"
  shellcheck "${shellcheck_targets[@]}"
elif [ "$require_shellcheck" -eq 1 ]; then
  printf 'Error: shellcheck is required (--require-shellcheck) but not installed\n' >&2
  exit 1
else
  printf '==> Skipping ShellCheck (not installed; pass --require-shellcheck to enforce)\n'
fi

if ! command -v zsh >/dev/null 2>&1; then
  printf 'Error: zsh is required to run syntax checks and test suites\n' >&2
  exit 1
fi

zsh_files=()
for f in zsh/.zshenv zsh/.zshrc zsh/*.zsh bin/motd; do
  [ -f "$f" ] || continue
  case "$(basename "$f")" in
    *secret*.zsh) continue ;;
  esac
  zsh_files+=("$f")
done

if [ "${#zsh_files[@]}" -eq 0 ]; then
  printf 'Error: No Zsh files discovered for validation\n' >&2
  exit 1
fi

printf '==> Checking Zsh syntax (%d files)\n' "${#zsh_files[@]}"
for f in "${zsh_files[@]}"; do
  zsh -n "$f"
done

test_suites=()
suites_enum_file="$RUNNER_TMP/test_suites.nul"
run_find_sorted_nul "$suites_enum_file" ./tests -maxdepth 1 -type f -name 'test_*.sh'
while IFS= read -r -d '' f; do
  test_suites+=("${f#./}")
done < "$suites_enum_file"

if [ "${#test_suites[@]}" -eq 0 ]; then
  printf 'Error: No test suites found matching tests/test_*.sh\n' >&2
  exit 1
fi

printf '==> Running test suites (%d suites)\n' "${#test_suites[@]}"
for suite in "${test_suites[@]}"; do
  printf -- '--- %s ---\n' "$suite"
  "./$suite"
done

printf '==> All checks and test suites passed!\n'

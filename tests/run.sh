#!/usr/bin/env bash
#
# Unified syntax, ShellCheck, and test suite runner for local dev, Docker, and CI.
#

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
cd "$REPO_ROOT"

usage() {
  cat >&2 <<EOF
Usage: $0 [--require-shellcheck]
EOF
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

while IFS= read -r -d '' f; do
  bash_files+=("${f#./}")
done < <(find ./scripts ./tests -type f -name '*.sh' ! -path './tests/fixtures/*' -print0 | LC_ALL=C sort -z)

printf '==> Checking POSIX sh syntax (%d files)\n' "${#posix_sh_files[@]}"
for f in "${posix_sh_files[@]}"; do
  sh -n "$f"
done

printf '==> Checking Bash syntax (%d files)\n' "${#bash_files[@]}"
for f in "${bash_files[@]}"; do
  bash -n "$f"
done

shellcheck_targets=("${posix_sh_files[@]}" "${bash_files[@]}")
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

printf '==> Checking Zsh syntax (%d files)\n' "${#zsh_files[@]}"
for f in "${zsh_files[@]}"; do
  zsh -n "$f"
done

test_suites=()
while IFS= read -r -d '' f; do
  test_suites+=("${f#./}")
done < <(find ./tests -maxdepth 1 -type f -name 'test_*.sh' -print0 | LC_ALL=C sort -z)

printf '==> Running test suites (%d suites)\n' "${#test_suites[@]}"
for suite in "${test_suites[@]}"; do
  printf -- '--- %s ---\n' "$suite"
  "./$suite"
done

printf '==> All checks and test suites passed!\n'

#!/usr/bin/env bash
#
# Regression tests for tests/run.sh failure handling and suite discovery.
#

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
TEST_DIR="$(mktemp -d)"
trap 'rm -rf "$TEST_DIR"' EXIT

assert_pass() {
  printf 'PASS: %s\n' "$1"
}

assert_fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

setup_mini_repo() {
  local repo="$1"
  mkdir -p "$repo/shell" "$repo/scripts" "$repo/tests" "$repo/zsh"
  printf '#!/bin/sh\n:\n' > "$repo/shell/env.sh"
  printf '#!/usr/bin/env bash\n:\n' > "$repo/scripts/helper.sh"
  printf '# zsh\n:\n' > "$repo/zsh/.zshenv"
  cp "$REPO_ROOT/tests/run.sh" "$repo/tests/run.sh"
  chmod +x "$repo/tests/run.sh"
}

test_partial_find_failure_aborts_runner() {
  local repo="$TEST_DIR/repo_find_fail"
  local fake_bin="$TEST_DIR/fake_find_bin"
  local real_find
  real_find="$(command -v find)"

  setup_mini_repo "$repo"
  mkdir -p "$fake_bin"

  printf '#!/usr/bin/env bash\nexit 0\n' > "$repo/tests/test_1_pass.sh"
  printf '#!/usr/bin/env bash\nexit 1\n' > "$repo/tests/test_2_fail.sh"
  chmod +x "$repo/tests/test_1_pass.sh" "$repo/tests/test_2_fail.sh"

  # Baseline: normal find runs both suites and fails on test_2_fail.sh.
  if "$repo/tests/run.sh" >/dev/null 2>&1; then
    assert_fail "runner exits non-zero when a discovered test suite fails"
  else
    assert_pass "runner exits non-zero when a discovered test suite fails"
  fi

  # Simulate find failing mid-enumeration during test_*.sh discovery after emitting 1 passing suite.
  cat > "$fake_bin/find" <<EOF
#!/usr/bin/env sh
case "\$*" in
  *test_\\*.sh*)
    printf './tests/test_1_pass.sh\0'
    exit 1
    ;;
  *)
    exec "$real_find" "\$@"
    ;;
esac
EOF
  chmod +x "$fake_bin/find"

  local out_file="$TEST_DIR/partial_suite.out"
  if PATH="$fake_bin:$PATH" "$repo/tests/run.sh" >"$out_file" 2>&1; then
    assert_fail "runner exits non-zero when test suite find fails after partial output"
  else
    assert_pass "runner exits non-zero when test suite find fails after partial output"
  fi

  if grep -qF "All checks and test suites passed!" "$out_file"; then
    assert_fail "runner must not report success on partial test enumeration failure"
  else
    assert_pass "runner does not report success on partial test enumeration failure"
  fi

  # Simulate find failing mid-enumeration during Bash script discovery.
  cat > "$fake_bin/find" <<'EOF'
#!/usr/bin/env sh
printf './tests/run.sh\0'
exit 1
EOF
  chmod +x "$fake_bin/find"

  if PATH="$fake_bin:$PATH" "$repo/tests/run.sh" >"$out_file" 2>&1; then
    assert_fail "runner exits non-zero when Bash script find fails after partial output"
  else
    assert_pass "runner exits non-zero when Bash script find fails after partial output"
  fi
}

test_zero_suites_fails_runner() {
  local repo="$TEST_DIR/repo_zero_suites"
  setup_mini_repo "$repo"

  local out_file="$TEST_DIR/zero_suites.out"
  if "$repo/tests/run.sh" >"$out_file" 2>&1; then
    assert_fail "runner exits non-zero when zero test suites exist"
  else
    assert_pass "runner exits non-zero when zero test suites exist"
  fi

  if grep -qF "No test suites found" "$out_file"; then
    assert_pass "runner prints clear error when zero test suites exist"
  else
    assert_fail "runner prints clear error when zero test suites exist"
  fi
}

test_require_shellcheck_flag() {
  local repo="$TEST_DIR/repo_no_shellcheck"
  local min_bin="$TEST_DIR/min_bin"
  setup_mini_repo "$repo"
  printf '#!/usr/bin/env bash\nexit 0\n' > "$repo/tests/test_ok.sh"
  chmod +x "$repo/tests/test_ok.sh"
  mkdir -p "$min_bin"

  local util util_path
  for util in bash sh zsh find sort mktemp rm dirname basename cd pwd cat; do
    util_path="$(command -v "$util" 2>/dev/null || true)"
    if [ -n "$util_path" ] && [ -x "$util_path" ]; then
      ln -sf "$util_path" "$min_bin/$util"
    fi
  done

  if PATH="$min_bin" "$min_bin/bash" "$repo/tests/run.sh" --require-shellcheck >/dev/null 2>&1; then
    assert_fail "runner fails with --require-shellcheck when shellcheck is absent"
  else
    assert_pass "runner fails with --require-shellcheck when shellcheck is absent"
  fi
}

test_partial_find_failure_aborts_runner
test_zero_suites_fails_runner
test_require_shellcheck_flag

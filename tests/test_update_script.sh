#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
cd "$REPO_ROOT"

# --- Test Setup ---
TEST_DIR=$(mktemp -d)
trap 'rm -rf "$TEST_DIR"' EXIT

# --- Test Utilities ---
assert_pass() {
  echo "✅ PASS: $1"
}

assert_fail() {
  echo "❌ FAIL: $1"
  exit 1
}

get_mode() {
  local file="$1"
  local mode=""
  if mode=$(stat -c '%a' "$file" 2>/dev/null) && [[ "$mode" =~ ^[0-7]{3,4}$ ]]; then
    printf '%s\n' "$mode"
    return 0
  fi
  stat -f '%Lp' "$file"
}

assert_contains() {
  local file_path="$1"
  local expected_content="$2"
  local test_name="$3"
  if grep -qF -- "$expected_content" "$file_path"; then
    assert_pass "$test_name"
  else
    echo "Expected to find: '$expected_content' in '$file_path'"
    assert_fail "$test_name"
  fi
}

# --- Test Cases ---
test_script_existence() {
  local test_name="Script existence and permissions"
  local script_path="scripts/update_zsh_docs.sh"
  if [ -f "$script_path" ] && [ -x "$script_path" ]; then
    assert_pass "$test_name"
  else
    assert_fail "$test_name"
  fi
}

test_plugin_list_generation() {
  local test_name="--plugins-only flag"
  local expected_plugins_md
  expected_plugins_md=$(cat <<'EOF'
- [test-user/test-plugin-1](https://github.com/test-user/test-plugin-1): Test description 1
- [test-user/test-plugin-2](https://github.com/test-user/test-plugin-2): Test description 2
EOF
)
  local output
  output=$(./scripts/update_zsh_docs.sh --plugins-only "tests/fixtures/plugins.toml")
  if [ "$output" = "$expected_plugins_md" ]; then
    assert_pass "$test_name"
  else
    echo "Expected output:"
    echo "$expected_plugins_md"
    echo "Actual output:"
    echo "$output"
    assert_fail "$test_name"
  fi
}

test_alias_list_generation() {
  local test_name="--aliases-only flag"
  local expected_aliases_md
  expected_aliases_md=$(cat <<'EOF'
#### Category 1

| Alias | Command | Description |
| :--- | :--- | :--- |
| `t1` | `test command 1` | description 1 |
| `t2` | `test command 2` | description 2 |

#### Category 2

| Alias | Command | Description |
| :--- | :--- | :--- |
| `t3` | `test command 3` | description 3 |
EOF
)
  local output
  output=$(./scripts/update_zsh_docs.sh --aliases-only "tests/fixtures/30_aliases.zsh")
  if diff -w <(echo "$expected_aliases_md") <(echo "$output") >/dev/null; then
    assert_pass "$test_name"
  else
    echo "Expected output:"
    echo "$expected_aliases_md"
    echo "Actual output:"
    echo "$output"
    echo "Diff:"
    diff -w <(echo "$expected_aliases_md") <(echo "$output") || true
    assert_fail "$test_name"
  fi
}

test_readme_update() {
  local test_name="README.md full update"
  local temp_readme="$TEST_DIR/README.md"
  cp "tests/fixtures/README.md" "$temp_readme"
  chmod 644 "$temp_readme"

  local expected_section_content
  expected_section_content=$(cat <<'EOF'
## Zsh設定
### Plugins
- [test-user/test-plugin-1](https://github.com/test-user/test-plugin-1): Test description 1
- [test-user/test-plugin-2](https://github.com/test-user/test-plugin-2): Test description 2

### Aliases
#### Category 1

| Alias | Command | Description |
| :--- | :--- | :--- |
| `t1` | `test command 1` | description 1 |
| `t2` | `test command 2` | description 2 |

#### Category 2

| Alias | Command | Description |
| :--- | :--- | :--- |
| `t3` | `test command 3` | description 3 |

EOF
)
  # Run the script in its main mode
  ./scripts/update_zsh_docs.sh "tests/fixtures/plugins.toml" "tests/fixtures/30_aliases.zsh" "$temp_readme"

  # Extract the updated section from the temp README
  local updated_section
  updated_section=$(awk '/^## Zsh設定/,/^## Another Section/' "$temp_readme" | sed '$ d')

  if diff -w <(echo "$expected_section_content") <(echo "$updated_section") >/dev/null; then
    assert_pass "$test_name"
  else
    echo "Expected section content:"
    echo "$expected_section_content"
    echo "Actual section content:"
    echo "$updated_section"
    echo "Diff:"
    diff -w <(echo "$expected_section_content") <(echo "$updated_section") || true
    assert_fail "$test_name"
  fi
  assert_contains "$temp_readme" "## Another Section" "Unaffected following section check"
  assert_contains "$temp_readme" "# My Project" "Unaffected preceding section check"

  # Verify exact file permissions are preserved across multiple modes (644, 640, 600).
  local mode actual_mode mode_readme
  for mode in 644 640 600; do
    mode_readme="$TEST_DIR/README.mode_${mode}.md"
    cp "tests/fixtures/README.md" "$mode_readme"
    chmod "$mode" "$mode_readme"
    ./scripts/update_zsh_docs.sh "tests/fixtures/plugins.toml" "tests/fixtures/30_aliases.zsh" "$mode_readme"
    actual_mode="$(get_mode "$mode_readme")"
    if [ "$actual_mode" = "$mode" ]; then
      assert_pass "README.md file permissions ($mode) preserved after update"
    else
      echo "Expected mode $mode, got $actual_mode"
      assert_fail "README.md file permissions ($mode) preserved after update"
    fi
  done

  # Verify symlinked README preserves symlink and updates target atomically with target's mode.
  mkdir -p "$TEST_DIR/real_dir" "$TEST_DIR/link_dir"
  cp "tests/fixtures/README.md" "$TEST_DIR/real_dir/README.md"
  chmod 640 "$TEST_DIR/real_dir/README.md"
  ln -s "../real_dir/README.md" "$TEST_DIR/link_dir/README.md"
  ./scripts/update_zsh_docs.sh "tests/fixtures/plugins.toml" "tests/fixtures/30_aliases.zsh" "$TEST_DIR/link_dir/README.md"
  if [ -L "$TEST_DIR/link_dir/README.md" ] && [ "$(get_mode "$TEST_DIR/real_dir/README.md")" = "640" ]; then
    assert_pass "Symlinked README keeps symlink intact and preserves target mode (640)"
  else
    assert_fail "Symlinked README keeps symlink intact and preserves target mode (640)"
  fi
  assert_contains "$TEST_DIR/real_dir/README.md" "test-user/test-plugin-1" "Symlinked README target content updated"

  # Verify post-render write-back failure preserves original bytes & mode and leaves no temp files.
  local fail_dir="$TEST_DIR/fail_writeback"
  local fake_bin="$TEST_DIR/fake_mv_bin"
  mkdir -p "$fail_dir" "$fake_bin"
  cp "README.md" "$fail_dir/README.md"
  chmod 640 "$fail_dir/README.md"
  printf '#!/usr/bin/env sh\nexit 1\n' > "$fake_bin/mv"
  chmod +x "$fake_bin/mv"

  if PATH="$fake_bin:$PATH" ./scripts/update_zsh_docs.sh "tests/fixtures/plugins.toml" "tests/fixtures/30_aliases.zsh" "$fail_dir/README.md" 2>/dev/null; then
    assert_fail "Write-back failure returns non-zero exit status"
  else
    assert_pass "Write-back failure returns non-zero exit status"
  fi

  if diff -u "README.md" "$fail_dir/README.md" >/dev/null && [ "$(get_mode "$fail_dir/README.md")" = "640" ]; then
    assert_pass "Write-back failure preserves original README bytes and mode (640)"
  else
    assert_fail "Write-back failure preserves original README bytes and mode (640)"
  fi

  local leftover_tmp
  leftover_tmp="$(find "$fail_dir" -maxdepth 1 -name '.README.md.tmp.*' | wc -l | tr -d ' ')"
  if [ "$leftover_tmp" = "0" ]; then
    assert_pass "Write-back failure cleans up temporary files"
  else
    assert_fail "Write-back failure cleans up temporary files"
  fi

  # Verify SIGTERM sent to the parent update script mid-generation exits non-zero,
  # preserves original README content and mode, and cleans up temporary files.
  local term_dir="$TEST_DIR/term_interrupt"
  local term_bin="$TEST_DIR/term_awk_bin"
  local pid_file="$TEST_DIR/update_script.pid"
  local flag_file="$TEST_DIR/term_sent.flag"
  local real_awk
  real_awk="$(command -v awk)"
  mkdir -p "$term_dir" "$term_bin"
  cp "tests/fixtures/README.md" "$term_dir/README.md"
  chmod 640 "$term_dir/README.md"

  cat > "$term_bin/awk" <<EOF
#!/usr/bin/env sh
if [ ! -e "$flag_file" ] && [ -r "$pid_file" ]; then
  : > "$flag_file"
  kill -TERM "\$(cat "$pid_file")" 2>/dev/null || true
fi
exec "$real_awk" "\$@"
EOF
  chmod +x "$term_bin/awk"

  local term_rc=0
  # shellcheck disable=SC2016
  PATH="$term_bin:$PATH" sh -c 'printf "%s\n" "$$" > "$1"; shift; exec "$@"' _ \
    "$pid_file" ./scripts/update_zsh_docs.sh "tests/fixtures/plugins.toml" "tests/fixtures/30_aliases.zsh" "$term_dir/README.md" 2>/dev/null || term_rc=$?

  if [ "$term_rc" -ne 0 ]; then
    assert_pass "SIGTERM during generation exits non-zero ($term_rc)"
  else
    assert_fail "SIGTERM during generation exits non-zero"
  fi

  if diff -u "tests/fixtures/README.md" "$term_dir/README.md" >/dev/null && [ "$(get_mode "$term_dir/README.md")" = "640" ]; then
    assert_pass "SIGTERM during generation preserves original README content and mode (640)"
  else
    assert_fail "SIGTERM during generation preserves original README content and mode (640)"
  fi

  local term_leftover_tmp
  term_leftover_tmp="$(find "$term_dir" -maxdepth 1 -name '.README.md.tmp.*' | wc -l | tr -d ' ')"
  if [ "$term_leftover_tmp" = "0" ]; then
    assert_pass "SIGTERM during generation cleans up temporary files"
  else
    assert_fail "SIGTERM during generation cleans up temporary files"
  fi
}

test_check_mode_fixtures() {
  local temp_readme="$TEST_DIR/README.check.md"
  cp "tests/fixtures/README.md" "$temp_readme"

  local diff_stderr="$TEST_DIR/check.stderr"
  if ./scripts/update_zsh_docs.sh --check "tests/fixtures/plugins.toml" "tests/fixtures/30_aliases.zsh" "$temp_readme" 2>"$diff_stderr"; then
    assert_fail "--check fails on out-of-sync fixture README"
  else
    if [ -s "$diff_stderr" ]; then
      assert_pass "--check fails with diff output when out of sync"
    else
      assert_fail "--check printed empty diff when out of sync"
    fi
  fi

  ./scripts/update_zsh_docs.sh "tests/fixtures/plugins.toml" "tests/fixtures/30_aliases.zsh" "$temp_readme"
  if ./scripts/update_zsh_docs.sh --check "tests/fixtures/plugins.toml" "tests/fixtures/30_aliases.zsh" "$temp_readme"; then
    assert_pass "--check succeeds when fixture README is in sync"
  else
    assert_fail "--check succeeds when fixture README is in sync"
  fi
}

test_missing_input_preserves_readme() {
  local temp_readme="$TEST_DIR/README.missing.md"
  cp "tests/fixtures/README.md" "$temp_readme"

  if ./scripts/update_zsh_docs.sh "tests/fixtures/plugins.toml" "$TEST_DIR/no_such_aliases.zsh" "$temp_readme" 2>/dev/null; then
    assert_fail "Missing aliases input exits non-zero"
  else
    assert_pass "Missing aliases input exits non-zero"
  fi

  if diff -u "tests/fixtures/README.md" "$temp_readme" >/dev/null; then
    assert_pass "Missing input leaves target README unmodified"
  else
    assert_fail "Missing input leaves target README unmodified"
  fi
}

test_heading_count_validation() {
  local no_heading_readme="$TEST_DIR/README.no_heading.md"
  printf '# Title\n\n## Other Section\nhello\n' > "$no_heading_readme"

  if ./scripts/update_zsh_docs.sh --check "tests/fixtures/plugins.toml" "tests/fixtures/30_aliases.zsh" "$no_heading_readme" 2>/dev/null; then
    assert_fail "--check fails when target heading is absent"
  else
    assert_pass "--check fails when target heading is absent"
  fi

  local prefix_heading_readme="$TEST_DIR/README.prefix_heading.md"
  printf '# Title\n\n## Zsh設定メモ\nnotes\n' > "$prefix_heading_readme"

  if ./scripts/update_zsh_docs.sh --check "tests/fixtures/plugins.toml" "tests/fixtures/30_aliases.zsh" "$prefix_heading_readme" 2>/dev/null; then
    assert_fail "--check fails when only a prefix-matching heading exists"
  else
    assert_pass "--check fails when only a prefix-matching heading exists"
  fi

  local dup_heading_readme="$TEST_DIR/README.dup_heading.md"
  printf '# Title\n\n## Zsh設定\n\n## Zsh設定\n' > "$dup_heading_readme"

  if ./scripts/update_zsh_docs.sh "tests/fixtures/plugins.toml" "tests/fixtures/30_aliases.zsh" "$dup_heading_readme" 2>/dev/null; then
    assert_fail "Update fails when target heading is duplicated"
  else
    assert_pass "Update fails when target heading is duplicated"
  fi
}

test_real_repo_docs_in_sync() {
  local test_name="Real repository README.md in sync with sheldon/plugins.toml and shell/aliases.sh"
  if ./scripts/update_zsh_docs.sh --check; then
    assert_pass "$test_name"
  else
    assert_fail "$test_name"
  fi
}

# --- Run Tests ---
test_script_existence
test_plugin_list_generation
test_alias_list_generation
test_readme_update
test_check_mode_fixtures
test_missing_input_preserves_readme
test_heading_count_validation
test_real_repo_docs_in_sync

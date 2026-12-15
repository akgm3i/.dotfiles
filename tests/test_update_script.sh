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

  case "$(ls -l "$temp_readme")" in
    -rw-r--r--*)
      assert_pass "README.md file permissions (0644) preserved after update"
      ;;
    *)
      echo "Unexpected permissions after update: $(ls -l "$temp_readme")"
      assert_fail "README.md file permissions (0644) preserved after update"
      ;;
  esac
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

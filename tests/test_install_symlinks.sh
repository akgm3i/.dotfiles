#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
TEST_DIR="$(mktemp -d)"
trap 'rm -rf "$TEST_DIR"' EXIT

assert_eq() {
  local expected="$1"
  local actual="$2"
  local test_name="$3"

  if [ "$expected" = "$actual" ]; then
    printf 'PASS: %s\n' "$test_name"
  else
    printf 'FAIL: %s\nexpected: %s\nactual:   %s\n' "$test_name" "$expected" "$actual" >&2
    exit 1
  fi
}

assert_real_dir() {
  local path="$1"
  local test_name="$2"

  if [ -d "$path" ] && [ ! -L "$path" ]; then
    printf 'PASS: %s\n' "$test_name"
  else
    printf 'FAIL: %s (expected real directory at %s)\n' "$test_name" "$path" >&2
    exit 1
  fi
}

assert_symlink_to() {
  local path="$1"
  local expected_target="$2"
  local test_name="$3"

  if [ ! -L "$path" ]; then
    printf 'FAIL: %s (expected symlink at %s)\n' "$test_name" "$path" >&2
    exit 1
  fi

  local actual_target
  actual_target="$(readlink "$path")"
  assert_eq "$expected_target" "$actual_target" "$test_name"
}

assert_regular_file_contains() {
  local path="$1"
  local expected_content="$2"
  local test_name="$3"

  if [ ! -f "$path" ] || [ -L "$path" ]; then
    printf 'FAIL: %s (expected regular file at %s)\n' "$test_name" "$path" >&2
    exit 1
  fi

  local actual_content
  actual_content="$(cat "$path")"
  assert_eq "$expected_content" "$actual_content" "$test_name"
}

assert_absent() {
  local path="$1"
  local test_name="$2"

  if [ ! -e "$path" ] && [ ! -L "$path" ]; then
    printf 'PASS: %s\n' "$test_name"
  else
    printf 'FAIL: %s (expected %s to not exist)\n' "$test_name" "$path" >&2
    exit 1
  fi
}

run_isolated() {
  local home="$1"
  local dotpath="$2"
  shift 2
  env -u XDG_CONFIG_HOME -u XDG_CACHE_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME -u XDG_RUNTIME_DIR \
    HOME="$home" DOTPATH="$dotpath" DOTFILES_SKIP_MACOS_DEFAULTS=1 "$@"
}

copy_repo_configs() {
  local dest="$1"
  mkdir -p "$dest/git" "$dest/gh" "$dest/mise" "$dest/npm" "$dest/sheldon" \
    "$dest/zsh" "$dest/bash" "$dest/iterm2" "$dest/shell"

  cp "$REPO_ROOT/git/config" "$REPO_ROOT/git/ignore" "$dest/git/"
  cp "$REPO_ROOT/gh/config.yml" "$REPO_ROOT/gh/.gitignore" "$dest/gh/"
  cp "$REPO_ROOT/mise/config.toml" "$dest/mise/"
  cp "$REPO_ROOT/npm/npmrc" "$dest/npm/"
  cp "$REPO_ROOT/sheldon/plugins.toml" "$dest/sheldon/"
  cp "$REPO_ROOT/zsh/.zshenv" "$REPO_ROOT/zsh/.zshrc" "$REPO_ROOT/zsh/.gitignore" "$dest/zsh/"
  cp "$REPO_ROOT/zsh"/[0-9][0-9]_*.zsh "$dest/zsh/"
  cp "$REPO_ROOT/bash/.bashrc" "$REPO_ROOT/bash/.bash_profile" "$dest/bash/"
  cp "$REPO_ROOT/iterm2/com.googlecode.iterm2.plist" "$REPO_ROOT/iterm2/.gitignore" "$dest/iterm2/"
  cp "$REPO_ROOT/shell/"*.sh "$dest/shell/"
  cp "$REPO_ROOT/install.sh" "$REPO_ROOT/uninstall.sh" "$dest/"
  chmod +x "$dest/install.sh" "$dest/uninstall.sh"
}

# --- Test 1: Fresh file-level install ---
test_fresh_install() {
  local fake_home="$TEST_DIR/home1"
  local fake_dotpath="$TEST_DIR/dotpath1"
  mkdir -p "$fake_home"
  copy_repo_configs "$fake_dotpath"

  run_isolated "$fake_home" "$fake_dotpath" "$fake_dotpath/install.sh" --links-only >/dev/null

  assert_real_dir "$fake_home/.config/gh" "Test 1: ~/.config/gh is a real directory"
  assert_real_dir "$fake_home/.config/git" "Test 1: ~/.config/git is a real directory"
  assert_real_dir "$fake_home/.config/zsh" "Test 1: ~/.config/zsh is a real directory"
  assert_real_dir "$fake_home/.config/mise" "Test 1: ~/.config/mise is a real directory"

  assert_symlink_to "$fake_home/.config/gh/config.yml" "$fake_dotpath/gh/config.yml" "Test 1: gh/config.yml symlink"
  assert_symlink_to "$fake_home/.config/git/config" "$fake_dotpath/git/config" "Test 1: git/config symlink"
  assert_symlink_to "$fake_home/.config/zsh/.zshrc" "$fake_dotpath/zsh/.zshrc" "Test 1: zsh/.zshrc symlink"
  assert_symlink_to "$fake_home/.config/zsh/00_init.zsh" "$fake_dotpath/zsh/00_init.zsh" "Test 1: zsh/00_init.zsh symlink"
  assert_symlink_to "$fake_home/.zshenv" "$fake_dotpath/zsh/.zshenv" "Test 1: .zshenv symlink"
  assert_symlink_to "$fake_home/.bashrc" "$fake_dotpath/bash/.bashrc" "Test 1: .bashrc symlink"
}

# --- Tests 2, 3, 4 on fake_home2 + fake_dotpath2 ---
test_migration_idempotency_and_uninstall() {
  local fake_home2="$TEST_DIR/home2"
  local fake_dotpath2="$TEST_DIR/dotpath2"
  mkdir -p "$fake_home2/.config"
  copy_repo_configs "$fake_dotpath2"

  # Test 2: Legacy directory-symlink migration
  ln -s "$fake_dotpath2/gh" "$fake_home2/.config/gh"
  ln -s "$fake_dotpath2/zsh" "$fake_home2/.config/zsh"
  ln -s "$fake_dotpath2/tmux" "$fake_home2/.config/tmux"

  printf 'token: secret123\n' > "$fake_dotpath2/gh/hosts.yml"
  printf 'export SECRET=1\n' > "$fake_dotpath2/zsh/work_secret.zsh"

  run_isolated "$fake_home2" "$fake_dotpath2" "$fake_dotpath2/install.sh" --links-only >/dev/null

  assert_absent "$fake_home2/.config/tmux" "Test 2: legacy tmux symlink removed"
  assert_real_dir "$fake_home2/.config/gh" "Test 2: ~/.config/gh converted to real directory"
  assert_real_dir "$fake_home2/.config/zsh" "Test 2: ~/.config/zsh converted to real directory"

  if [ -f "$fake_dotpath2/gh/config.yml" ] && [ -f "$fake_dotpath2/zsh/.zshrc" ]; then
    printf 'PASS: Test 2: managed repo files retained in dotpath\n'
  else
    printf 'FAIL: Test 2: managed repo files missing from dotpath\n' >&2
    exit 1
  fi

  assert_regular_file_contains "$fake_home2/.config/gh/hosts.yml" "token: secret123" \
    "Test 2: gh/hosts.yml migrated to ~/.config/gh/hosts.yml"
  assert_absent "$fake_dotpath2/gh/hosts.yml" "Test 2: gh/hosts.yml removed from dotpath"

  assert_regular_file_contains "$fake_home2/.config/zsh/work_secret.zsh" "export SECRET=1" \
    "Test 2: work_secret.zsh migrated to ~/.config/zsh/work_secret.zsh"
  assert_absent "$fake_dotpath2/zsh/work_secret.zsh" "Test 2: work_secret.zsh removed from dotpath"

  # Test 3: Idempotency & stale [0-9][0-9]_*.zsh cleanup
  printf '# temp\n' > "$fake_dotpath2/zsh/65_temp.zsh"
  run_isolated "$fake_home2" "$fake_dotpath2" "$fake_dotpath2/install.sh" --links-only >/dev/null
  assert_symlink_to "$fake_home2/.config/zsh/65_temp.zsh" "$fake_dotpath2/zsh/65_temp.zsh" \
    "Test 3: 65_temp.zsh linked"

  rm "$fake_dotpath2/zsh/65_temp.zsh"
  run_isolated "$fake_home2" "$fake_dotpath2" "$fake_dotpath2/install.sh" --links-only >/dev/null
  assert_absent "$fake_home2/.config/zsh/65_temp.zsh" "Test 3: stale 65_temp.zsh symlink removed"

  local backup_matches=("$fake_home2/.local/share/dotfiles"/backup_*)
  if [ -e "${backup_matches[0]}" ]; then
    printf 'FAIL: Test 3: unexpected backup directory created: %s\n' "${backup_matches[0]}" >&2
    exit 1
  else
    printf 'PASS: Test 3: no backup directory created during idempotent re-run\n'
  fi

  # Test 4: Uninstall preserves unmanaged files
  run_isolated "$fake_home2" "$fake_dotpath2" env CI=true "$fake_dotpath2/uninstall.sh" >/dev/null
  assert_absent "$fake_home2/.config/gh/config.yml" "Test 4: gh/config.yml symlink removed"
  assert_absent "$fake_home2/.config/zsh/.zshrc" "Test 4: zsh/.zshrc symlink removed"
  assert_absent "$fake_home2/.zshenv" "Test 4: .zshenv symlink removed"
  assert_regular_file_contains "$fake_home2/.config/gh/hosts.yml" "token: secret123" \
    "Test 4: gh/hosts.yml preserved after uninstall"
  assert_regular_file_contains "$fake_home2/.config/zsh/work_secret.zsh" "export SECRET=1" \
    "Test 4: work_secret.zsh preserved after uninstall"
}

test_fresh_install
test_migration_idempotency_and_uninstall

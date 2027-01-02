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
    "$dest/zsh" "$dest/bash" "$dest/iterm2" "$dest/shell" "$dest/scripts/lib"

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
  cp "$REPO_ROOT/scripts/lib/links.sh" "$dest/scripts/lib/"
  cp "$REPO_ROOT/install.sh" "$REPO_ROOT/uninstall.sh" "$dest/"
  chmod +x "$dest/install.sh" "$dest/uninstall.sh"
}

# --- Test 1: Fresh file-level install ---
test_fresh_install() {
  local fake_home="$TEST_DIR/home1"
  local fake_dotpath="$TEST_DIR/dotpath1"
  mkdir -p "$fake_home"
  copy_repo_configs "$fake_dotpath"
  printf 'export FRESH_SECRET=1\n' > "$fake_dotpath/zsh/95_secret.zsh"

  run_isolated "$fake_home" "$fake_dotpath" "$fake_dotpath/install.sh" --links-only >/dev/null

  assert_real_dir "$fake_home/.config/gh" "Test 1: ~/.config/gh is a real directory"
  assert_real_dir "$fake_home/.config/git" "Test 1: ~/.config/git is a real directory"
  assert_real_dir "$fake_home/.config/zsh" "Test 1: ~/.config/zsh is a real directory"
  assert_real_dir "$fake_home/.config/mise" "Test 1: ~/.config/mise is a real directory"

  assert_symlink_to "$fake_home/.config/gh/config.yml" "$fake_dotpath/gh/config.yml" "Test 1: gh/config.yml symlink"
  assert_symlink_to "$fake_home/.config/git/config" "$fake_dotpath/git/config" "Test 1: git/config symlink"
  assert_symlink_to "$fake_home/.config/zsh/.zshenv" "$fake_dotpath/zsh/.zshenv" "Test 1: zsh/.zshenv symlink"
  assert_symlink_to "$fake_home/.config/zsh/.zshrc" "$fake_dotpath/zsh/.zshrc" "Test 1: zsh/.zshrc symlink"
  assert_symlink_to "$fake_home/.config/zsh/00_init.zsh" "$fake_dotpath/zsh/00_init.zsh" "Test 1: zsh/00_init.zsh symlink"
  assert_symlink_to "$fake_home/.zshenv" "$fake_dotpath/zsh/.zshenv" "Test 1: .zshenv symlink"
  assert_symlink_to "$fake_home/.bashrc" "$fake_dotpath/bash/.bashrc" "Test 1: .bashrc symlink"
  assert_absent "$fake_home/.config/zsh/95_secret.zsh" "Test 1: 95_secret.zsh is not symlinked"

  if command -v zsh >/dev/null 2>&1; then
    local child_global_rcs
    child_global_rcs="$(
      env -u DOTPATH -u ZDOTDIR -u XDG_CONFIG_HOME -u XDG_CACHE_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME -u XDG_RUNTIME_DIR \
        HOME="$fake_home" zsh -c 'zsh -c "[[ -o global_rcs ]] && printf on || printf off"'
    )"
    assert_eq "off" "$child_global_rcs" "Test 1: child zsh inherits no_global_rcs via ZDOTDIR/.zshenv"
  else
    printf 'SKIP: zsh is not installed\n'
  fi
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
  ln -s "$fake_dotpath2/zsh" "$fake_home2/.config/bash"

  printf 'token: secret123\n' > "$fake_dotpath2/gh/hosts.yml"
  printf 'export SECRET=1\n' > "$fake_dotpath2/zsh/work_secret.zsh"
  printf 'export NUM_SECRET=42\n' > "$fake_dotpath2/zsh/90_secret.zsh"

  run_isolated "$fake_home2" "$fake_dotpath2" "$fake_dotpath2/install.sh" --links-only >/dev/null

  assert_absent "$fake_home2/.config/tmux" "Test 2: legacy tmux symlink removed"
  assert_symlink_to "$fake_home2/.config/bash" "$fake_dotpath2/zsh" \
    "Test 2: mismatched ~/.config/bash -> dotpath/zsh symlink preserved"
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

  assert_regular_file_contains "$fake_home2/.config/zsh/90_secret.zsh" "export NUM_SECRET=42" \
    "Test 2: 90_secret.zsh migrated as regular file to ~/.config/zsh/90_secret.zsh"
  assert_absent "$fake_dotpath2/zsh/90_secret.zsh" "Test 2: 90_secret.zsh removed from dotpath"

  # Test 3: Idempotency & stale [0-9][0-9]_*.zsh cleanup (preserving unmanaged broken links)
  printf '# temp\n' > "$fake_dotpath2/zsh/65_temp.zsh"
  run_isolated "$fake_home2" "$fake_dotpath2" "$fake_dotpath2/install.sh" --links-only >/dev/null
  assert_symlink_to "$fake_home2/.config/zsh/65_temp.zsh" "$fake_dotpath2/zsh/65_temp.zsh" \
    "Test 3: 65_temp.zsh linked"

  ln -s "$fake_dotpath2/zsh/missing_secret.zsh" "$fake_home2/.config/zsh/93_secret.zsh"
  ln -s "$fake_dotpath2/git/missing" "$fake_home2/.config/zsh/94_local.zsh"

  rm "$fake_dotpath2/zsh/65_temp.zsh"
  run_isolated "$fake_home2" "$fake_dotpath2" "$fake_dotpath2/install.sh" --links-only >/dev/null
  assert_absent "$fake_home2/.config/zsh/65_temp.zsh" "Test 3: stale 65_temp.zsh symlink removed"
  assert_symlink_to "$fake_home2/.config/zsh/93_secret.zsh" "$fake_dotpath2/zsh/missing_secret.zsh" \
    "Test 3: broken secret symlink 93_secret.zsh preserved"
  assert_symlink_to "$fake_home2/.config/zsh/94_local.zsh" "$fake_dotpath2/git/missing" \
    "Test 3: broken mismatched-target symlink 94_local.zsh preserved"

  local backup_matches=("$fake_home2/.local/share/dotfiles"/backup_*)
  if [ -e "${backup_matches[0]}" ]; then
    printf 'FAIL: Test 3: unexpected backup directory created: %s\n' "${backup_matches[0]}" >&2
    exit 1
  else
    printf 'PASS: Test 3: no backup directory created during idempotent re-run\n'
  fi

  # Test 4: Uninstall preserves unmanaged files and unmanaged symlinks
  printf '# external zsh\n' > "$TEST_DIR/external_79_mine.zsh"
  printf '# external npmrc\n' > "$TEST_DIR/external_npmrc"
  ln -s "$TEST_DIR/external_79_mine.zsh" "$fake_home2/.config/zsh/79_mine.zsh"
  ln -snf "$TEST_DIR/external_npmrc" "$fake_home2/.config/npm/npmrc"

  run_isolated "$fake_home2" "$fake_dotpath2" env CI=true "$fake_dotpath2/uninstall.sh" >/dev/null
  assert_absent "$fake_home2/.config/gh/config.yml" "Test 4: gh/config.yml symlink removed"
  assert_absent "$fake_home2/.config/zsh/.zshenv" "Test 4: zsh/.zshenv symlink removed"
  assert_absent "$fake_home2/.config/zsh/.zshrc" "Test 4: zsh/.zshrc symlink removed"
  assert_absent "$fake_home2/.zshenv" "Test 4: .zshenv symlink removed"
  assert_regular_file_contains "$fake_home2/.config/gh/hosts.yml" "token: secret123" \
    "Test 4: gh/hosts.yml preserved after uninstall"
  assert_regular_file_contains "$fake_home2/.config/zsh/work_secret.zsh" "export SECRET=1" \
    "Test 4: work_secret.zsh preserved after uninstall"
  assert_regular_file_contains "$fake_home2/.config/zsh/90_secret.zsh" "export NUM_SECRET=42" \
    "Test 4: 90_secret.zsh preserved after uninstall"
  assert_symlink_to "$fake_home2/.config/zsh/79_mine.zsh" "$TEST_DIR/external_79_mine.zsh" \
    "Test 4: unmanaged zsh symlink 79_mine.zsh preserved"
  assert_symlink_to "$fake_home2/.config/zsh/93_secret.zsh" "$fake_dotpath2/zsh/missing_secret.zsh" \
    "Test 4: broken secret symlink 93_secret.zsh preserved after uninstall"
  assert_symlink_to "$fake_home2/.config/zsh/94_local.zsh" "$fake_dotpath2/git/missing" \
    "Test 4: broken mismatched-target symlink 94_local.zsh preserved after uninstall"
  assert_symlink_to "$fake_home2/.config/npm/npmrc" "$TEST_DIR/external_npmrc" \
    "Test 4: unmanaged npm/npmrc symlink preserved"
}

setup_mise_fixture() {
  local home="$1"
  local dotpath="$2"
  mkdir -p "$home/.config/mise" "$home/.local/bin" "$home/.local/share/mise"
  copy_repo_configs "$dotpath"

  printf '# original user mise config\n' > "$home/.config/mise/config.toml"
  printf '# local unmanaged mise config\n' > "$home/.config/mise/local.toml"
  printf '#!/usr/bin/env sh\nexit 1\n' > "$home/.local/bin/mise"
  chmod +x "$home/.local/bin/mise"
  printf 'dummy\n' > "$home/.local/share/mise/dummy"
}

# --- Test 5: Mise preservation under normal uninstall and --purge-tools ---
test_mise_uninstall() {
  local fake_home3="$TEST_DIR/home3"
  local fake_dotpath3="$TEST_DIR/dotpath3"
  setup_mise_fixture "$fake_home3" "$fake_dotpath3"

  run_isolated "$fake_home3" "$fake_dotpath3" "$fake_dotpath3/install.sh" --links-only >/dev/null
  assert_symlink_to "$fake_home3/.config/mise/config.toml" "$fake_dotpath3/mise/config.toml" \
    "Test 5: mise/config.toml linked before normal uninstall"

  run_isolated "$fake_home3" "$fake_dotpath3" env CI=true "$fake_dotpath3/uninstall.sh" >/dev/null
  assert_regular_file_contains "$fake_home3/.local/bin/mise" "$(printf '#!/usr/bin/env sh\nexit 1')" \
    "Test 5: normal uninstall preserves ~/.local/bin/mise"
  assert_regular_file_contains "$fake_home3/.local/share/mise/dummy" "dummy" \
    "Test 5: normal uninstall preserves ~/.local/share/mise"
  assert_regular_file_contains "$fake_home3/.config/mise/config.toml" "# original user mise config" \
    "Test 5: normal uninstall restores original mise/config.toml"
  assert_regular_file_contains "$fake_home3/.config/mise/local.toml" "# local unmanaged mise config" \
    "Test 5: normal uninstall preserves mise/local.toml"

  local fake_home4="$TEST_DIR/home4"
  local fake_dotpath4="$TEST_DIR/dotpath4"
  setup_mise_fixture "$fake_home4" "$fake_dotpath4"
  mkdir -p "$TEST_DIR/system-mise-data"
  printf 'shared\n' > "$TEST_DIR/system-mise-data/shared-tool"

  run_isolated "$fake_home4" "$fake_dotpath4" "$fake_dotpath4/install.sh" --links-only >/dev/null
  env -u DOTPATH -u XDG_CONFIG_HOME -u XDG_CACHE_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME -u XDG_RUNTIME_DIR \
    HOME="$fake_home4" CI=true MISE_SYSTEM_DATA_DIR="$TEST_DIR/system-mise-data" \
    "$fake_dotpath4/uninstall.sh" --purge-tools >/dev/null
  assert_absent "$fake_home4/.local/bin/mise" "Test 5: --purge-tools removes ~/.local/bin/mise"
  assert_absent "$fake_home4/.local/share/mise" "Test 5: --purge-tools removes ~/.local/share/mise"
  assert_regular_file_contains "$TEST_DIR/system-mise-data/shared-tool" "shared" \
    "Test 5: --purge-tools preserves MISE_SYSTEM_DATA_DIR"
  assert_regular_file_contains "$fake_home4/.config/mise/config.toml" "# original user mise config" \
    "Test 5: --purge-tools preserves restored mise/config.toml"
  assert_regular_file_contains "$fake_home4/.config/mise/local.toml" "# local unmanaged mise config" \
    "Test 5: --purge-tools preserves mise/local.toml"
}

# --- Test 6: Safe per-file restore_backup does not follow symlinks ---
test_restore_backup_symlink_safety() {
  local fake_home5="$TEST_DIR/home5"
  local fake_dotpath5="$TEST_DIR/dotpath5"
  mkdir -p "$fake_home5/.config/mise" "$fake_home5/.config/gh"
  copy_repo_configs "$fake_dotpath5"

  printf 'original\n' > "$fake_home5/.config/mise/config.toml"
  printf 'original-gh\n' > "$fake_home5/.config/gh/config.yml"

  run_isolated "$fake_home5" "$fake_dotpath5" "$fake_dotpath5/install.sh" --links-only >/dev/null

  printf 'personal\n' > "$TEST_DIR/personal_mise.toml"
  ln -snf "$TEST_DIR/personal_mise.toml" "$fake_home5/.config/mise/config.toml"

  mkdir -p "$TEST_DIR/external_gh_dir"
  rm "$fake_home5/.config/gh/config.yml"
  rmdir "$fake_home5/.config/gh"
  ln -s "$TEST_DIR/external_gh_dir" "$fake_home5/.config/gh"

  run_isolated "$fake_home5" "$fake_dotpath5" env CI=true "$fake_dotpath5/uninstall.sh" >/dev/null

  assert_symlink_to "$fake_home5/.config/mise/config.toml" "$TEST_DIR/personal_mise.toml" \
    "Test 6: unmanaged mise/config.toml symlink preserved"
  assert_regular_file_contains "$TEST_DIR/personal_mise.toml" "personal" \
    "Test 6: unmanaged symlink target not overwritten by backup restore"
  assert_symlink_to "$fake_home5/.config/gh" "$TEST_DIR/external_gh_dir" \
    "Test 6: external ~/.config/gh directory symlink preserved"
  assert_absent "$TEST_DIR/external_gh_dir/config.yml" \
    "Test 6: backup not written through external parent directory symlink"
}

# --- Test 7: Shared manifest consistency and stdin-piped install.sh execution ---
test_shared_manifest_and_stdin_install() {
  local fake_home6="$TEST_DIR/home6"
  local fake_dotpath6="$TEST_DIR/dotpath6"
  mkdir -p "$fake_home6"
  copy_repo_configs "$fake_dotpath6"
  printf 'export STDIN_SECRET=1\n' > "$fake_dotpath6/zsh/91_secret.zsh"

  # Simulate curl ... | DOTPATH=... bash -s -- --links-only (where $0 is bash, not a file path).
  run_isolated "$fake_home6" "$fake_dotpath6" bash -s -- --links-only < "$fake_dotpath6/install.sh" >/dev/null

  assert_symlink_to "$fake_home6/.config/git/config" "$fake_dotpath6/git/config" \
    "Test 7: stdin-piped install.sh links git/config via shared library"
  assert_symlink_to "$fake_home6/.zshenv" "$fake_dotpath6/zsh/.zshenv" \
    "Test 7: stdin-piped install.sh links ~/.zshenv via shared library"
  assert_absent "$fake_home6/.config/zsh/91_secret.zsh" \
    "Test 7: shared manifest excludes numbered secret files"

  local manifest_check
  # shellcheck disable=SC2016
  manifest_check="$(
    run_isolated "$fake_home6" "$fake_dotpath6" bash -c '
      XDG_CONFIG_HOME="$HOME/.config"
      . "$DOTPATH/scripts/lib/links.sh"
      collect_managed_links "all"
      [ "${#DOTFILES_LINK_SOURCES[@]}" -eq "${#DOTFILES_LINK_TARGETS[@]}" ] || exit 1
      is_managed_repo_entry "git" "config" || exit 1
      is_managed_repo_entry "zsh" "00_init.zsh" || exit 1
      ! is_managed_repo_entry "zsh" "91_secret.zsh" || exit 1
      ! is_managed_repo_entry "gh" "hosts.yml" || exit 1
      printf "ok"
    '
  )"
  assert_eq "ok" "$manifest_check" "Test 7: shared manifest source/target parity and entry classification"
}

# --- Test 8: macOS iTerm2 defaults configure custom folder and manual save mode ---
test_macos_iterm2_defaults() {
  local fake_home7="$TEST_DIR/home7"
  local fake_dotpath7="$TEST_DIR/dotpath7"
  local mock_bin7="$TEST_DIR/mock_bin7"
  local defaults_log7="$TEST_DIR/defaults7.log"
  mkdir -p "$fake_home7" "$mock_bin7"
  copy_repo_configs "$fake_dotpath7"

  cat > "$mock_bin7/uname" <<'EOF'
#!/usr/bin/env bash
printf 'Darwin\n'
EOF
  cat > "$mock_bin7/defaults" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$DEFAULTS_LOG"
EOF
  chmod +x "$mock_bin7/uname" "$mock_bin7/defaults"

  env -u XDG_CONFIG_HOME -u XDG_CACHE_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME -u XDG_RUNTIME_DIR \
    HOME="$fake_home7" DOTPATH="$fake_dotpath7" DOTFILES_SKIP_MACOS_DEFAULTS=1 \
    DEFAULTS_LOG="$defaults_log7" PATH="$mock_bin7:$PATH" \
    "$fake_dotpath7/install.sh" --links-only >/dev/null

  assert_symlink_to "$fake_home7/.config/iterm2/com.googlecode.iterm2.plist" \
    "$fake_dotpath7/iterm2/com.googlecode.iterm2.plist" \
    "Test 8: Darwin install links iTerm2 plist into ~/.config/iterm2"
  assert_absent "$defaults_log7" "Test 8: DOTFILES_SKIP_MACOS_DEFAULTS=1 skips defaults write"

  env -u XDG_CONFIG_HOME -u XDG_CACHE_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME -u XDG_RUNTIME_DIR \
    -u DOTFILES_SKIP_MACOS_DEFAULTS \
    HOME="$fake_home7" DOTPATH="$fake_dotpath7" \
    DEFAULTS_LOG="$defaults_log7" PATH="$mock_bin7:$PATH" \
    "$fake_dotpath7/install.sh" --links-only >/dev/null

  local expected_defaults
  expected_defaults="$(printf '%s\n' \
    "write com.googlecode.iterm2 PrefsCustomFolder -string $fake_home7/.config/iterm2" \
    "write com.googlecode.iterm2 LoadPrefsFromCustomFolder -bool true" \
    "write com.googlecode.iterm2 NoSyncNeverRemindPrefsChangesLostForFile -bool true" \
    "write com.googlecode.iterm2 NoSyncNeverRemindPrefsChangesLostForFile_selection -int 1")"

  assert_regular_file_contains "$defaults_log7" "$expected_defaults" \
    "Test 8: Darwin install configures iTerm2 custom folder and manual save mode"
}

test_fresh_install
test_migration_idempotency_and_uninstall
test_mise_uninstall
test_restore_backup_symlink_safety
test_shared_manifest_and_stdin_install
test_macos_iterm2_defaults

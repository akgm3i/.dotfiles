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

assert_contains_path() {
  local path_value="$1"
  local expected_entry="$2"
  local test_name="$3"

  case ":$path_value:" in
    *":$expected_entry:"*)
      printf 'PASS: %s\n' "$test_name"
      ;;
    *)
      printf 'FAIL: %s\nexpected %s in PATH: %s\n' "$test_name" "$expected_entry" "$path_value" >&2
      exit 1
      ;;
  esac
}

run_isolated_env() {
  local home="$1"
  shift
  env -u DOTPATH -u ZDOTDIR -u XDG_CONFIG_HOME -u XDG_CACHE_HOME \
    -u XDG_DATA_HOME -u XDG_STATE_HOME -u XDG_RUNTIME_DIR -u LC_ALL -u WSL_DISTRO_NAME \
    HOME="$home" "$@"
}

test_zsh_startup() {
  if ! command -v zsh >/dev/null 2>&1; then
    printf 'SKIP: zsh is not installed\n'
    return
  fi

  local home shims_dir output dotpath runtime_dir lc_all_state path_val state_dir_exists
  home="$TEST_DIR/zsh-home"
  shims_dir="$home/.local/share/mise/shims"
  mkdir -p "$home" "$shims_dir"
  ln -s "$REPO_ROOT/zsh/.zshenv" "$home/.zshenv"

  # shellcheck disable=SC2016
  output="$(
    run_isolated_env "$home" zsh -c \
      'printf "__DOTPATH__%s\n__RUNTIME__%s\n__LC_ALL__%s\n__PATH__%s\n__STATEDIR__%s\n" \
        "$DOTPATH" "${XDG_RUNTIME_DIR:-}" "${LC_ALL+SET}" "$PATH" \
        "$( [ -d "$HOME/.local/state/zsh" ] && printf yes || printf no )"'
  )"
  dotpath="$(printf '%s\n' "$output" | sed -n 's/^__DOTPATH__//p')"
  runtime_dir="$(printf '%s\n' "$output" | sed -n 's/^__RUNTIME__//p')"
  lc_all_state="$(printf '%s\n' "$output" | sed -n 's/^__LC_ALL__//p')"
  path_val="$(printf '%s\n' "$output" | sed -n 's/^__PATH__//p')"
  state_dir_exists="$(printf '%s\n' "$output" | sed -n 's/^__STATEDIR__//p')"

  assert_eq "$REPO_ROOT" "$dotpath" "zsh resolves DOTPATH from .zshenv symlink"
  assert_eq "yes" "$state_dir_exists" "zsh creates ~/.local/state/zsh directory"
  assert_eq "" "$runtime_dir" "zsh leaves XDG_RUNTIME_DIR empty when unset"
  assert_eq "" "$lc_all_state" "zsh does not set LC_ALL"
  assert_contains_path "$path_val" "$shims_dir" "zsh prepends mise shims to PATH"

  # Respect externally provided DOTPATH and XDG_RUNTIME_DIR.
  local custom_dotpath="$TEST_DIR/custom-dotpath"
  ln -s "$REPO_ROOT" "$custom_dotpath"
  # shellcheck disable=SC2016
  output="$(
    run_isolated_env "$home" DOTPATH="$custom_dotpath" XDG_RUNTIME_DIR="/tmp/custom-runtime" zsh -c \
      'printf "__DOTPATH__%s\n__RUNTIME__%s\n" "$DOTPATH" "${XDG_RUNTIME_DIR:-}"'
  )"
  dotpath="$(printf '%s\n' "$output" | sed -n 's/^__DOTPATH__//p')"
  runtime_dir="$(printf '%s\n' "$output" | sed -n 's/^__RUNTIME__//p')"

  assert_eq "$custom_dotpath" "$dotpath" "zsh respects externally provided DOTPATH"
  assert_eq "/tmp/custom-runtime" "$runtime_dir" "zsh preserves provided XDG_RUNTIME_DIR"

  # Preserve parent process umask in non-interactive subshells.
  local umask_raw
  umask_raw="$(umask 077; run_isolated_env "$home" zsh -c 'umask')"
  assert_eq "$((8#077))" "$((8#$umask_raw))" "zsh preserves parent umask in non-interactive shells"

  # Preserve explicit LANG=C and LANG=POSIX while filling unset LANG.
  local lang_c lang_posix
  # shellcheck disable=SC2016
  lang_c="$(run_isolated_env "$home" LANG=C zsh -c 'printf "%s" "$LANG"')"
  # shellcheck disable=SC2016
  lang_posix="$(run_isolated_env "$home" LANG=POSIX zsh -c 'printf "%s" "$LANG"')"
  assert_eq "C" "$lang_c" "zsh preserves explicit LANG=C"
  assert_eq "POSIX" "$lang_posix" "zsh preserves explicit LANG=POSIX"

  # Verify is_wsl detection from zsh/10_util.zsh.
  local wsl_true wsl_false
  # shellcheck disable=SC2016
  wsl_true="$(
    run_isolated_env "$home" WSL_DISTRO_NAME=Ubuntu zsh -c \
      'source "$DOTPATH/zsh/10_util.zsh" && is_wsl && printf yes || printf no'
  )"
  assert_eq "yes" "$wsl_true" "zsh is_wsl returns true when WSL_DISTRO_NAME is set"

  if [ ! -r /proc/sys/fs/binfmt_misc/WSLInterop ]; then
    # shellcheck disable=SC2016
    wsl_false="$(
      run_isolated_env "$home" zsh -c \
        'source "$DOTPATH/zsh/10_util.zsh" && is_wsl && printf yes || printf no'
    )"
    assert_eq "no" "$wsl_false" "zsh is_wsl returns false when WSL_DISTRO_NAME is unset"
  else
    printf 'SKIP: WSLInterop exists on host\n'
  fi
}

test_bash_startup() {
  local home shims_dir output dotpath runtime_dir path_val state_dir_exists alias_ll_defined
  home="$TEST_DIR/bash-home"
  shims_dir="$home/.local/share/mise/shims"
  mkdir -p "$home" "$shims_dir"
  ln -s "$REPO_ROOT/bash/.bashrc" "$home/.bashrc"

  # shellcheck disable=SC2016
  output="$(
    run_isolated_env "$home" bash -ic \
      'printf "__DOTPATH__%s\n__RUNTIME__%s\n__PATH__%s\n__STATEDIR__%s\n__ALIAS_LL__%s\n" \
        "$DOTPATH" "${XDG_RUNTIME_DIR:-}" "$PATH" \
        "$( [ -d "$HOME/.local/state/bash" ] && printf yes || printf no )" \
        "$( alias ll >/dev/null 2>&1 && printf yes || printf no )"' \
      2>/dev/null
  )"
  dotpath="$(printf '%s\n' "$output" | sed -n 's/^__DOTPATH__//p')"
  runtime_dir="$(printf '%s\n' "$output" | sed -n 's/^__RUNTIME__//p')"
  path_val="$(printf '%s\n' "$output" | sed -n 's/^__PATH__//p')"
  state_dir_exists="$(printf '%s\n' "$output" | sed -n 's/^__STATEDIR__//p')"
  alias_ll_defined="$(printf '%s\n' "$output" | sed -n 's/^__ALIAS_LL__//p')"

  assert_eq "$REPO_ROOT" "$dotpath" "bash resolves DOTPATH from .bashrc symlink"
  assert_eq "yes" "$state_dir_exists" "bash creates ~/.local/state/bash directory"
  assert_eq "" "$runtime_dir" "bash leaves XDG_RUNTIME_DIR empty when unset"
  assert_contains_path "$path_val" "$shims_dir" "bash prepends mise shims to PATH"
  assert_eq "yes" "$alias_ll_defined" "bash defines shared aliases directly without sheldon"
}

test_zsh_startup
test_bash_startup

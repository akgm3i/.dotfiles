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

assert_contains() {
  local haystack="$1"
  local needle="$2"
  local test_name="$3"

  case "$haystack" in
    *"$needle"*)
      printf 'PASS: %s\n' "$test_name"
      ;;
    *)
      printf 'FAIL: %s\nexpected substring: %s\n' "$test_name" "$needle" >&2
      exit 1
      ;;
  esac
}

run_isolated_env() {
  local home="$1"
  shift
  env -u DOTPATH -u ZDOTDIR -u XDG_CONFIG_HOME -u XDG_CACHE_HOME \
    -u XDG_DATA_HOME -u XDG_STATE_HOME -u XDG_RUNTIME_DIR -u LC_ALL -u WSL_DISTRO_NAME \
    -u GOPATH -u GOBIN -u CARGO_HOME -u RUSTUP_HOME -u MISE_CARGO_HOME -u MISE_RUSTUP_HOME \
    -u VIRTUAL_ENV \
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
  assert_contains_path "$path_val" "$home/.local/share/go/bin" "zsh adds GOPATH/bin to PATH"
  assert_contains_path "$path_val" "$home/.local/share/npm/bin" "zsh adds npm global bin to PATH"
  assert_contains_path "$path_val" "$home/.local/share/cargo/bin" "zsh adds MISE_CARGO_HOME/bin to PATH"

  # Verify CARGO_HOME/RUSTUP_HOME stay unset by default and honor external overrides.
  local cargo_defaults cargo_ext mise_cargo_ext
  # shellcheck disable=SC2016
  cargo_defaults="$(
    run_isolated_env "$home" zsh -c \
      'printf "%s|%s|%s" "${CARGO_HOME+SET}" "${RUSTUP_HOME+SET}" "$MISE_CARGO_HOME"'
  )"
  assert_eq "||$home/.local/share/cargo" "$cargo_defaults" \
    "zsh leaves CARGO_HOME and RUSTUP_HOME unset by default to preserve ~/.cargo"

  # shellcheck disable=SC2016
  cargo_ext="$(
    run_isolated_env "$home" CARGO_HOME="/tmp/ext-cargo" zsh -c \
      'printf "%s|%s" "$MISE_CARGO_HOME" "$PATH"'
  )"
  assert_eq "/tmp/ext-cargo" "${cargo_ext%%|*}" "zsh aligns MISE_CARGO_HOME with external CARGO_HOME"
  assert_contains_path "${cargo_ext#*|}" "/tmp/ext-cargo/bin" "zsh adds external CARGO_HOME/bin to PATH"

  # shellcheck disable=SC2016
  mise_cargo_ext="$(
    run_isolated_env "$home" MISE_CARGO_HOME="/tmp/ext-mise-cargo" zsh -c \
      'printf "%s|%s" "${CARGO_HOME+SET}" "$PATH"'
  )"
  assert_eq "" "${mise_cargo_ext%%|*}" "zsh keeps CARGO_HOME unset when only MISE_CARGO_HOME is set"
  assert_contains_path "${mise_cargo_ext#*|}" "/tmp/ext-mise-cargo/bin" "zsh adds external MISE_CARGO_HOME/bin to PATH"

  # Verify multi-entry GOPATH uses first entry and GOBIN overrides GOPATH.
  local multi_gopath_val gobin_path_val
  # shellcheck disable=SC2016
  multi_gopath_val="$(
    run_isolated_env "$home" GOPATH="/tmp/go1:/tmp/go2" zsh -c 'printf "%s" "$PATH"'
  )"
  assert_contains_path "$multi_gopath_val" "/tmp/go1/bin" "zsh uses first GOPATH entry for bin PATH"
  case ":$multi_gopath_val:" in
    *":/tmp/go1:"*|*":/tmp/go2/bin:"*)
      printf 'FAIL: multi-entry GOPATH leaked invalid entries into PATH: %s\n' "$multi_gopath_val" >&2
      exit 1
      ;;
    *)
      printf 'PASS: zsh excludes raw GOPATH entries and secondary GOPATH/bin\n'
      ;;
  esac

  # shellcheck disable=SC2016
  gobin_path_val="$(
    run_isolated_env "$home" GOPATH="/tmp/go1:/tmp/go2" GOBIN="/tmp/custom-gobin" zsh -c 'printf "%s" "$PATH"'
  )"
  assert_contains_path "$gobin_path_val" "/tmp/custom-gobin" "zsh prioritizes GOBIN over GOPATH"

  # Verify PATH precedence when mise/shims is inherited at the tail and after re-sourcing env.sh.
  mkdir -p "$home/.local/share/cargo/bin" "$home/.local/share/npm/bin" "$home/.local/share/go/bin"
  local tool_dir
  for tool_dir in "$shims_dir" "$home/.local/share/cargo/bin" "$home/.local/share/npm/bin" "$home/.local/share/go/bin"; do
    printf '#!/usr/bin/env sh\nexit 0\n' > "$tool_dir/same_tool"
    chmod +x "$tool_dir/same_tool"
  done
  local zsh_resolved
  # shellcheck disable=SC2016
  zsh_resolved="$(
    run_isolated_env "$home" PATH="/usr/bin:/bin:$shims_dir" zsh -c \
      'first="$(command -v same_tool)"; source "$DOTPATH/shell/env.sh"; second="$(command -v same_tool)"; printf "%s|%s" "$first" "$second"'
  )"
  assert_eq "$shims_dir/same_tool|$shims_dir/same_tool" "$zsh_resolved" \
    "zsh keeps mise/shims ahead of language global bins on inherited PATH and reload"

  # Verify active VIRTUAL_ENV/bin stays ahead of ~/.local/bin and mise/shims on initial load and reload.
  mkdir -p "$home/.venv/bin" "$home/.local/bin"
  for tool_dir in "$home/.venv/bin" "$home/.local/bin" "$shims_dir" "$home/.local/share/npm/bin"; do
    printf '#!/usr/bin/env sh\nexit 0\n' > "$tool_dir/pytest"
    chmod +x "$tool_dir/pytest"
  done
  local zsh_venv_resolved
  # shellcheck disable=SC2016
  zsh_venv_resolved="$(
    run_isolated_env "$home" VIRTUAL_ENV="$home/.venv" \
      PATH="$home/.venv/bin:$home/.local/bin:$shims_dir:/usr/local/bin:/bin:/usr/bin" zsh -c \
      'p1="$(command -v pytest)"; s1="$(command -v same_tool)"; source "$DOTPATH/shell/env.sh"; p2="$(command -v pytest)"; s2="$(command -v same_tool)"; printf "%s|%s|%s|%s" "$p1" "$p2" "$s1" "$s2"'
  )"
  assert_eq "$home/.venv/bin/pytest|$home/.venv/bin/pytest|$shims_dir/same_tool|$shims_dir/same_tool" \
    "$zsh_venv_resolved" \
    "zsh keeps active VIRTUAL_ENV/bin ahead of ~/.local/bin while preserving mise/shims order"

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

  # Verify is_wsl and builtin OSTYPE helpers from zsh/10_util.zsh without external uname.
  local wsl_true util_builtin_out
  # shellcheck disable=SC2016
  wsl_true="$(
    run_isolated_env "$home" WSL_DISTRO_NAME=Ubuntu zsh -c \
      'source "$DOTPATH/zsh/10_util.zsh" && is_wsl && printf yes || printf no'
  )"
  assert_eq "yes" "$wsl_true" "zsh is_wsl returns true when WSL_DISTRO_NAME is set"

  # shellcheck disable=SC2016
  util_builtin_out="$(
    run_isolated_env "$home" zsh -c \
      'source "$DOTPATH/zsh/10_util.zsh"
       PATH=""
       OSTYPE="darwin24.0"
       d_res="$(get_os):$(is_osx && printf y || printf n):$(is_linux && printf y || printf n)"
       OSTYPE="linux-gnu"
       l_res="$(get_os):$(is_osx && printf y || printf n):$(is_linux && printf y || printf n)"
       h_res="$(has print && printf y || printf n):$(has __no_such_cmd__ && printf y || printf n)"
       printf "%s|%s|%s" "$d_res" "$l_res" "$h_res"'
  )"
  assert_eq "osx:y:n|linux:n:y|y:n" "$util_builtin_out" \
    "zsh 10_util.zsh resolves OS and commands via builtins without external uname"

  if [ ! -r /proc/sys/fs/binfmt_misc/WSLInterop ]; then
    local wsl_false
    # shellcheck disable=SC2016
    wsl_false="$(
      run_isolated_env "$home" zsh -c \
        'source "$DOTPATH/zsh/10_util.zsh" && is_wsl && printf yes || printf no'
    )"
    assert_eq "no" "$wsl_false" "zsh is_wsl returns false when WSL_DISTRO_NAME is unset"
  else
    printf 'SKIP: WSLInterop exists on host\n'
  fi

  # Verify reload() autoloads all completion files in $ZDOTDIR/completions.
  mkdir -p "$home/.config/zsh/completions"
  printf '#compdef a\n' > "$home/.config/zsh/completions/_comp_a"
  printf '#compdef b\n' > "$home/.config/zsh/completions/_comp_b"
  local reload_result
  # shellcheck disable=SC2016
  reload_result="$(
    run_isolated_env "$home" zsh -c \
      'fpath=("$ZDOTDIR/completions" $fpath); source "$DOTPATH/zsh/10_util.zsh"; reload; printf "%s:%s" "${+functions[_comp_a]}" "${+functions[_comp_b]}"'
  )"
  assert_eq "1:1" "$reload_result" "zsh reload() autoloads every completion function"

  # Verify ~/.local/state/zsh is created 0700 and tightened from 0755 to 0700.
  local state_perm
  # shellcheck disable=SC2016
  state_perm="$(zsh -c 'zmodload -F zsh/stat b:zstat && zstat -A st +mode -- "$1" && printf "%04o" "$(( st[1] & 8#7777 ))"' _ "$home/.local/state/zsh")"
  assert_eq "0700" "$state_perm" "zsh creates ~/.local/state/zsh with mode 0700"

  chmod 755 "$home/.local/state/zsh"
  run_isolated_env "$home" zsh -c ':'
  # shellcheck disable=SC2016
  state_perm="$(zsh -c 'zmodload -F zsh/stat b:zstat && zstat -A st +mode -- "$1" && printf "%04o" "$(( st[1] & 8#7777 ))"' _ "$home/.local/state/zsh")"
  assert_eq "0700" "$state_perm" "zsh tightens existing ~/.local/state/zsh to mode 0700"

  # Verify history setopts (inc_append_history & hist_ignore_space enabled, share_history disabled).
  local hist_opts
  # shellcheck disable=SC2016
  hist_opts="$(
    run_isolated_env "$home" zsh -c \
      'source "$DOTPATH/zsh/50_setopt.zsh"; printf "%s:%s:%s:%s" "${options[incappendhistory]}" "${options[histreduceblanks]}" "${options[histignorespace]}" "${options[sharehistory]}"'
  )"
  assert_eq "on:on:on:off" "$hist_opts" \
    "zsh enables inc_append_history, hist_reduce_blanks, and hist_ignore_space without share_history"

  # Verify non-TTY zsh -ic sourcing 20_keybinds.zsh emits zero stderr (no 'can't change option: zle').
  local mock_bin="$TEST_DIR/zsh-mock-bin"
  mkdir -p "$mock_bin"
  local real_fzf=""
  if command -v mise >/dev/null 2>&1 && mise which fzf >/dev/null 2>&1; then
    real_fzf="$(mise which fzf)"
  else
    real_fzf="$(command -v fzf 2>/dev/null || true)"
  fi

  cat > "$mock_bin/fzf" <<'EOF'
#!/usr/bin/env sh
if [ "${1:-}" = "--zsh" ]; then
  cat <<'ZEOF'
if zmodload zsh/parameter 2>/dev/null && (( ${+options} )); then
  __fzf_test_opts="options=(${(j: :)${(kv)options[@]}})"
fi
{
  zle -N fzf-history-widget 2>/dev/null || true
  bindkey -M viins '^R' fzf-history-widget
  bindkey -M viins '^T' fzf-history-widget
  bindkey -M viins '\ec' fzf-history-widget
  FZF_ZSH_INTEGRATION_LOADED=yes
} always {
  eval "${__fzf_test_opts:-:}"
  unset __fzf_test_opts
}
ZEOF
  exit 0
fi
exit 0
EOF
  chmod +x "$mock_bin/fzf"

  local non_tty_err="$TEST_DIR/non_tty_keybinds.err"
  # shellcheck disable=SC2016
  run_isolated_env "$home" PATH="$mock_bin:$PATH" zsh -ic \
    'source "$DOTPATH/zsh/20_keybinds.zsh"' </dev/null >/dev/null 2>"$non_tty_err"
  assert_eq "" "$(cat "$non_tty_err")" "non-TTY zsh -ic sourcing 20_keybinds.zsh emits no ZLE warnings"

  # Verify interactive PTY (ZLE active) loads fzf --zsh without stderr warnings.
  local pty_modern_err="$TEST_DIR/pty_modern.err"
  local pty_modern_out="$TEST_DIR/pty_modern.out"
  # shellcheck disable=SC2016
  run_isolated_env "$home" MOCK_BIN="$mock_bin" PTY_ERR="$pty_modern_err" PTY_OUT="$pty_modern_out" zsh -c '
    zmodload zsh/zpty
    zpty p_mod "PS1= PROMPT= zsh -f -is"
    zpty -w p_mod "source \"\$HOME/.zshenv\"; PATH=\"\$MOCK_BIN:\$PATH\"; rehash; source \"\$DOTPATH/zsh/20_keybinds.zsh\" 2>\"\$PTY_ERR\"; print -r -- \"\${FZF_ZSH_INTEGRATION_LOADED:-no}|\$(bindkey -M viins \"^R\")\" >\"\$PTY_OUT\"; exit"
    while zpty -r p_mod _line; do :; done
    zpty -d p_mod 2>/dev/null || true
  '
  assert_eq "" "$(cat "$pty_modern_err")" "PTY zsh sourcing 20_keybinds.zsh with fzf --zsh emits no stderr"
  assert_contains "$(cat "$pty_modern_out")" "yes|" "PTY zsh evaluates fzf --zsh when ZLE is active"
  assert_contains "$(cat "$pty_modern_out")" "fzf-history-widget" "PTY zsh binds Ctrl-R to fzf-history-widget"

  # If real fzf with --zsh is installed on host/CI, verify real fzf --zsh in PTY and non-TTY too.
  if [ -n "$real_fzf" ] && "$real_fzf" --zsh >/dev/null 2>&1; then
    local real_nontty_err="$TEST_DIR/real_fzf_nontty.err"
    local real_pty_err="$TEST_DIR/real_fzf_pty.err"
    local real_pty_out="$TEST_DIR/real_fzf_pty.out"
    local real_fzf_dir
    real_fzf_dir="$(dirname "$real_fzf")"
    # shellcheck disable=SC2016
    run_isolated_env "$home" PATH="$real_fzf_dir:$PATH" zsh -ic \
      'source "$DOTPATH/zsh/20_keybinds.zsh"' </dev/null >/dev/null 2>"$real_nontty_err"
    assert_eq "" "$(cat "$real_nontty_err")" "non-TTY zsh -ic with real fzf emits no stderr"

    # shellcheck disable=SC2016
    run_isolated_env "$home" REAL_FZF_DIR="$real_fzf_dir" PTY_ERR="$real_pty_err" PTY_OUT="$real_pty_out" zsh -c '
      zmodload zsh/zpty
      zpty p_real "PS1= PROMPT= zsh -f -is"
      zpty -w p_real "source \"\$HOME/.zshenv\"; PATH=\"\$REAL_FZF_DIR:\$PATH\"; rehash; source \"\$DOTPATH/zsh/20_keybinds.zsh\" 2>\"\$PTY_ERR\"; print -r -- \"\$(bindkey -M viins \"^R\")|\$(bindkey -M viins \"^T\")|\$(bindkey \"^I\")\" >\"\$PTY_OUT\"; exit"
      while zpty -r p_real _line; do :; done
      zpty -d p_real 2>/dev/null || true
    '
    assert_eq "" "$(cat "$real_pty_err")" "PTY zsh with real fzf emits no stderr"
    assert_contains "$(cat "$real_pty_out")" "fzf-history-widget" "PTY zsh with real fzf binds Ctrl-R"
    assert_contains "$(cat "$real_pty_out")" "fzf-file-widget" "PTY zsh with real fzf binds Ctrl-T"
  fi

  # Verify legacy fzf (< 0.48) fallback in PTY preserves BUFFER on ESC cancel and updates on selection.
  cat > "$mock_bin/fzf" <<'EOF'
#!/usr/bin/env sh
if [ "${1:-}" = "--zsh" ]; then
  echo "unknown option: --zsh" >&2
  exit 2
fi
if [ "${MOCK_FZF_MODE:-}" = "cancel" ]; then
  exit 130
fi
head -n 1
EOF
  chmod +x "$mock_bin/fzf"

  local pty_fb_err="$TEST_DIR/pty_fb.err"
  local pty_fb_out="$TEST_DIR/pty_fb.out"
  # shellcheck disable=SC2016
  run_isolated_env "$home" MOCK_BIN="$mock_bin" PTY_ERR="$pty_fb_err" PTY_OUT="$pty_fb_out" zsh -c '
    zmodload zsh/zpty
    zpty p_fb "PS1= PROMPT= zsh -f -is"
    zpty -w p_fb "source \"\$HOME/.zshenv\"; PATH=\"\$MOCK_BIN:\$PATH\"; rehash; source \"\$DOTPATH/zsh/20_keybinds.zsh\" 2>\"\$PTY_ERR\"; print -s \"git status -sb\"; BUFFER=\"draft command\"; CURSOR=5; MOCK_FZF_MODE=cancel _fuzzy-select-history; cbuf=\"\$BUFFER:\$CURSOR\"; MOCK_FZF_MODE=select _fuzzy-select-history; sbuf=\"\$BUFFER:\$CURSOR\"; print -r -- \"\$cbuf|\$sbuf\" >\"\$PTY_OUT\"; exit"
    while zpty -r p_fb _line; do :; done
    zpty -d p_fb 2>/dev/null || true
  '
  assert_eq "" "$(cat "$pty_fb_err")" "PTY zsh fallback Ctrl-R setup emits no stderr"
  assert_eq "draft command:5|git status -sb:14" "$(cat "$pty_fb_out")" \
    "zsh fallback Ctrl-R preserves BUFFER on ESC cancel and updates on selection"

  # Verify cdrepo cancel safety and directory navigation.
  local target_repo home_real
  target_repo="$TEST_DIR/mock-repo"
  mkdir -p "$target_repo"
  target_repo="$(cd "$target_repo" && pwd -P)"
  home_real="$(cd "$home" && pwd -P)"
  cat > "$mock_bin/ghq" <<EOF
#!/usr/bin/env sh
printf '%s\n' "$target_repo"
EOF
  chmod +x "$mock_bin/ghq"

  local cdrepo_out
  # shellcheck disable=SC2016
  cdrepo_out="$(
    run_isolated_env "$home" MOCK_BIN="$mock_bin" zsh -c \
      'PATH="$MOCK_BIN:$PATH"; rehash
       source "$DOTPATH/zsh/80_custom.zsh"
       cd "$HOME"
       if MOCK_FZF_MODE=cancel cdrepo; then cancel_rc=0; else cancel_rc=$?; fi
       cancel_pwd="$(pwd -P)"
       MOCK_FZF_MODE=select cdrepo
       select_pwd="$(pwd -P)"
       printf "%s|%s|%s" "$cancel_rc" "$cancel_pwd" "$select_pwd"'
  )"
  assert_eq "130|$home_real|$target_repo" "$cdrepo_out" \
    "zsh cdrepo aborts cleanly on cancel and changes directory on selection"

  # Verify secret file permission checks (0600, 0644, 0660, 0666, zmodload failure) and Sheldon exclusion.
  assert_contains "$(cat "$REPO_ROOT/sheldon/plugins.toml")" "'!*secret*.zsh'" \
    "sheldon/plugins.toml excludes *secret*.zsh from direct custom sourcing"

  local secret_home="$TEST_DIR/zsh-secret-home"
  mkdir -p "$secret_home/.config/zsh"
  ln -s "$REPO_ROOT/zsh/.zshenv" "$secret_home/.zshenv"

  printf 'SECRET_600=loaded_600\n' > "$secret_home/.config/zsh/10_secret.zsh"
  chmod 600 "$secret_home/.config/zsh/10_secret.zsh"
  local sec_err="$TEST_DIR/sec.err"
  local sec_val
  # shellcheck disable=SC2016
  sec_val="$(
    run_isolated_env "$secret_home" zsh -c \
      'source "$DOTPATH/zsh/99_deinit.zsh"; printf "%s" "${SECRET_600:-none}"' \
      2>"$sec_err"
  )"
  assert_eq "loaded_600" "$sec_val" "zsh sources 0600 secret file"
  assert_eq "" "$(cat "$sec_err")" "zsh emits no warning for 0600 secret file"

  chmod 644 "$secret_home/.config/zsh/10_secret.zsh"
  # shellcheck disable=SC2016
  sec_val="$(
    run_isolated_env "$secret_home" zsh -c \
      'source "$DOTPATH/zsh/99_deinit.zsh"; printf "%s" "${SECRET_600:-none}"' \
      2>"$sec_err"
  )"
  assert_eq "loaded_600" "$sec_val" "zsh still sources 0644 secret file for compatibility"
  assert_contains "$(cat "$sec_err")" "insecure permissions (0644)" "zsh warns on 0644 secret file"

  # Simulate zmodload failure -> must fail closed (skip even user-owned files).
  chmod 666 "$secret_home/.config/zsh/10_secret.zsh"
  # shellcheck disable=SC2016
  sec_val="$(
    run_isolated_env "$secret_home" zsh -c \
      'zmodload() { return 1; }; source "$DOTPATH/zsh/99_deinit.zsh"; printf "%s" "${SECRET_600:-skipped}"' \
      2>"$sec_err"
  )"
  assert_eq "skipped" "$sec_val" "zsh fails closed and skips secret file when zstat cannot be loaded"
  assert_contains "$(cat "$sec_err")" "permissions could not be verified" \
    "zsh warns when secret file permissions cannot be verified"
  rm -f "$secret_home/.config/zsh/10_secret.zsh"

  printf 'SECRET_660=loaded_660\n' > "$secret_home/.config/zsh/15_secret.zsh"
  chmod 660 "$secret_home/.config/zsh/15_secret.zsh"
  # shellcheck disable=SC2016
  sec_val="$(
    run_isolated_env "$secret_home" zsh -c \
      'source "$DOTPATH/zsh/99_deinit.zsh"; printf "%s" "${SECRET_660:-skipped}"' \
      2>"$sec_err"
  )"
  assert_eq "skipped" "$sec_val" "zsh skips group-writable 0660 secret file"
  assert_contains "$(cat "$sec_err")" "skipping group/world-writable secret file (0660)" \
    "zsh warns when skipping group-writable 0660 secret file"

  printf 'SECRET_666=loaded_666\n' > "$secret_home/.config/zsh/20_secret.zsh"
  chmod 666 "$secret_home/.config/zsh/20_secret.zsh"
  # shellcheck disable=SC2016
  sec_val="$(
    run_isolated_env "$secret_home" zsh -c \
      'source "$DOTPATH/zsh/99_deinit.zsh"; printf "%s" "${SECRET_666:-skipped}"' \
      2>"$sec_err"
  )"
  assert_eq "skipped" "$sec_val" "zsh skips world-writable 0666 secret file"
  assert_contains "$(cat "$sec_err")" "skipping group/world-writable secret file (0666)" \
    "zsh warns when skipping world-writable 0666 secret file"

  # If sheldon is available, verify full sheldon source execution counts on numbered secret files.
  local real_sheldon=""
  if command -v mise >/dev/null 2>&1 && mise which sheldon >/dev/null 2>&1; then
    real_sheldon="$(mise which sheldon)"
  else
    real_sheldon="$(command -v sheldon 2>/dev/null || true)"
  fi
  if [ -n "$real_sheldon" ]; then
    local sheldon_home="$TEST_DIR/sheldon-secret-home"
    mkdir -p "$sheldon_home/.config/zsh" "$sheldon_home/.config/sheldon" "$sheldon_home/.local/share/sheldon"
    ln -s "$REPO_ROOT/zsh/.zshenv" "$sheldon_home/.zshenv"
    ln -s "$REPO_ROOT/zsh/00_init.zsh" "$sheldon_home/.config/zsh/00_init.zsh"
    ln -s "$REPO_ROOT/zsh/99_deinit.zsh" "$sheldon_home/.config/zsh/99_deinit.zsh"
    {
      printf "shell = 'zsh'\n\n"
      awk '/^\[plugins\.custom\]/{f=1} f && /^\[/ && !/^\[plugins\.custom\]/{exit} f{print}' "$REPO_ROOT/sheldon/plugins.toml"
    } > "$sheldon_home/.config/sheldon/plugins.toml"

    printf '(( ++COUNT_10_666 ))\n' > "$sheldon_home/.config/zsh/10_secret.zsh"
    chmod 666 "$sheldon_home/.config/zsh/10_secret.zsh"
    printf '(( ++COUNT_20_660 ))\n' > "$sheldon_home/.config/zsh/20_secret.zsh"
    chmod 660 "$sheldon_home/.config/zsh/20_secret.zsh"
    printf '(( ++COUNT_30_600 ))\n' > "$sheldon_home/.config/zsh/30_secret.zsh"
    chmod 600 "$sheldon_home/.config/zsh/30_secret.zsh"

    local sheldon_counts
    # shellcheck disable=SC2016
    sheldon_counts="$(
      run_isolated_env "$sheldon_home" REAL_SHELDON="$real_sheldon" zsh -c \
        'COUNT_10_666=0; COUNT_20_660=0; COUNT_30_600=0
         eval "$("$REAL_SHELDON" --non-interactive --config-file "$HOME/.config/sheldon/plugins.toml" --data-dir "$HOME/.local/share/sheldon" source)"
         printf "%d:%d:%d" "$COUNT_10_666" "$COUNT_20_660" "$COUNT_30_600"' \
        2>/dev/null
    )"
    assert_eq "0:0:1" "$sheldon_counts" \
      "sheldon source executes 0666/0660 secrets 0 times and 0600 secret exactly once"
  fi
}

test_bash_startup() {
  local home shims_dir output dotpath runtime_dir path_val state_dir_exists alias_ll_defined
  home="$TEST_DIR/bash-home"
  shims_dir="$home/.local/share/mise/shims"
  mkdir -p "$home" "$shims_dir"
  printf '#!/usr/bin/env sh\nexit 0\n' > "$shims_dir/eza"
  printf '#!/usr/bin/env sh\nexit 0\n' > "$shims_dir/bat"
  chmod +x "$shims_dir/eza" "$shims_dir/bat"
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
  assert_contains_path "$path_val" "$home/.local/share/go/bin" "bash adds GOPATH/bin to PATH"
  assert_contains_path "$path_val" "$home/.local/share/npm/bin" "bash adds npm global bin to PATH"
  assert_contains_path "$path_val" "$home/.local/share/cargo/bin" "bash adds MISE_CARGO_HOME/bin to PATH"
  assert_eq "yes" "$alias_ll_defined" "bash defines shared aliases when eza/bat exist"

  # Verify Bash PATH precedence on inherited mise/shims tail and re-sourcing env.sh.
  mkdir -p "$home/.local/share/cargo/bin" "$home/.local/share/npm/bin" "$home/.local/share/go/bin"
  local bash_tool_dir
  for bash_tool_dir in "$shims_dir" "$home/.local/share/cargo/bin" "$home/.local/share/npm/bin" "$home/.local/share/go/bin"; do
    printf '#!/usr/bin/env sh\nexit 0\n' > "$bash_tool_dir/same_tool"
    chmod +x "$bash_tool_dir/same_tool"
  done
  local bash_resolved
  # shellcheck disable=SC2016
  bash_resolved="$(
    run_isolated_env "$home" PATH="/usr/bin:/bin:$shims_dir" bash -ic \
      'first="$(command -v same_tool)"; . "$DOTPATH/shell/env.sh"; second="$(command -v same_tool)"; printf "__BASH_RES__%s|%s\n" "$first" "$second"' \
      2>/dev/null
  )"
  assert_eq "$shims_dir/same_tool|$shims_dir/same_tool" \
    "$(printf '%s\n' "$bash_resolved" | sed -n 's/^__BASH_RES__//p')" \
    "bash keeps mise/shims ahead of language global bins on inherited PATH and reload"

  # Verify Bash preserves active VIRTUAL_ENV/bin ahead of ~/.local/bin and mise/shims on load and reload.
  mkdir -p "$home/.venv/bin" "$home/.local/bin"
  for bash_tool_dir in "$home/.venv/bin" "$home/.local/bin" "$shims_dir" "$home/.local/share/npm/bin"; do
    printf '#!/usr/bin/env sh\nexit 0\n' > "$bash_tool_dir/pytest"
    chmod +x "$bash_tool_dir/pytest"
  done
  local bash_venv_resolved
  # shellcheck disable=SC2016
  bash_venv_resolved="$(
    run_isolated_env "$home" VIRTUAL_ENV="$home/.venv" \
      PATH="$home/.venv/bin:$home/.local/bin:$shims_dir:/usr/local/bin:/bin:/usr/bin" bash -ic \
      'p1="$(command -v pytest)"; s1="$(command -v same_tool)"; . "$DOTPATH/shell/env.sh"; p2="$(command -v pytest)"; s2="$(command -v same_tool)"; printf "__BASH_VENV__%s|%s|%s|%s\n" "$p1" "$p2" "$s1" "$s2"' \
      2>/dev/null
  )"
  assert_eq "$home/.venv/bin/pytest|$home/.venv/bin/pytest|$shims_dir/same_tool|$shims_dir/same_tool" \
    "$(printf '%s\n' "$bash_venv_resolved" | sed -n 's/^__BASH_VENV__//p')" \
    "bash keeps active VIRTUAL_ENV/bin ahead of ~/.local/bin while preserving mise/shims order"

  # Minimal environment without eza/bat: ls and cat must not be broken aliases.
  local minimal_home="$TEST_DIR/bash-minimal-home"
  local minimal_bin="$TEST_DIR/minimal-bin"
  mkdir -p "$minimal_home" "$minimal_bin"
  ln -s "$REPO_ROOT/bash/.bashrc" "$minimal_home/.bashrc"
  local util util_path
  for util in bash sh ls cat mkdir dirname pwd readlink locale; do
    util_path="$(command -v "$util" 2>/dev/null || true)"
    if [ -n "$util_path" ] && [ -x "$util_path" ]; then
      ln -sf "$util_path" "$minimal_bin/$util"
    fi
  done

  local minimal_out
  # shellcheck disable=SC2016
  minimal_out="$(
    run_isolated_env "$minimal_home" PATH="$minimal_bin" "$minimal_bin/bash" --noprofile -ic \
      'ls "$HOME" >/dev/null && cat /dev/null && ! alias ls >/dev/null 2>&1 && ! alias cat >/dev/null 2>&1 && printf "__MINIMAL_OK__yes\n"' \
      2>/dev/null
  )"
  assert_eq "yes" "$(printf '%s\n' "$minimal_out" | sed -n 's/^__MINIMAL_OK__//p')" \
    "bash keeps standard ls and cat working when eza and bat are absent"
}

test_motd_smoke() {
  if ! command -v zsh >/dev/null 2>&1; then
    printf 'SKIP: zsh is not installed\n'
    return
  fi

  local home output wsl_output mise_output
  home="$TEST_DIR/motd-home"
  mkdir -p "$home/bin" "$home/.cache/motd"

  output="$(run_isolated_env "$home" MOTD_NO_ASYNC=1 LINES=50 COLUMNS=120 zsh "$REPO_ROOT/bin/motd")"
  assert_contains "$output" "User" "motd outputs User label"
  assert_contains "$output" "OS" "motd outputs OS label"
  assert_contains "$output" "Disk (/)" "motd outputs Disk (/) label"

  # Small terminal panes must short-circuit upfront without spawning external commands.
  local probe_marker="$TEST_DIR/motd_probe_ran"
  cat > "$home/bin/uname" <<EOF
#!/usr/bin/env sh
: > "$probe_marker"
exit 0
EOF
  chmod +x "$home/bin/uname"
  local tiny_output
  tiny_output="$(run_isolated_env "$home" PATH="$home/bin:$PATH" MOTD_NO_ASYNC=1 LINES=6 COLUMNS=80 zsh "$REPO_ROOT/bin/motd")"
  assert_eq "" "$tiny_output" "motd produces empty output when terminal height is too small"
  assert_eq "no" "$( [ -e "$probe_marker" ] && printf yes || printf no )" \
    "motd short-circuits small terminals before spawning external system commands"
  rm -f "$home/bin/uname" "$probe_marker"

  # motd must render Disk (/) and OS info using Zsh builtins even without awk or cat.
  printf '#!/usr/bin/env sh\nexit 1\n' > "$home/bin/awk"
  printf '#!/usr/bin/env sh\nexit 1\n' > "$home/bin/cat"
  chmod +x "$home/bin/awk" "$home/bin/cat"
  local no_awk_output
  no_awk_output="$(run_isolated_env "$home" PATH="$home/bin:$PATH" MOTD_NO_ASYNC=1 LINES=50 COLUMNS=120 zsh "$REPO_ROOT/bin/motd")"
  assert_contains "$no_awk_output" "Disk (/)" "motd renders Disk (/) without external awk or cat"
  rm -f "$home/bin/awk" "$home/bin/cat"

  wsl_output="$(run_isolated_env "$home" MOTD_NO_ASYNC=1 WSL_DISTRO_NAME=Ubuntu LINES=50 COLUMNS=120 zsh "$REPO_ROOT/bin/motd")"
  assert_contains "$wsl_output" "(WSL)" "motd appends (WSL) when WSL_DISTRO_NAME is set"

  printf '#!/usr/bin/env sh\nexit 0\n' > "$home/bin/mise"
  chmod +x "$home/bin/mise"
  printf '3\n1\n' > "$home/.cache/motd/mise_status"
  mise_output="$(run_isolated_env "$home" PATH="$home/bin:$PATH" MOTD_NO_ASYNC=1 LINES=50 COLUMNS=120 zsh "$REPO_ROOT/bin/motd")"
  assert_contains "$mise_output" "3 packages can be updated" "motd renders cached mise outdated count"
  assert_contains "$mise_output" "mise self-update is available" "motd renders cached mise self-update notice"

  # Expired cache must NOT be overwritten with 0 when mise refresh fails.
  printf '#!/usr/bin/env sh\nexit 1\n' > "$home/bin/mise"
  chmod +x "$home/bin/mise"
  touch -t 202001010000 "$home/.cache/motd/mise_status"
  run_isolated_env "$home" PATH="$home/bin:$PATH" MOTD_NO_ASYNC=1 MOTD_SYNC_REFRESH=1 LINES=50 COLUMNS=120 zsh "$REPO_ROOT/bin/motd" >/dev/null
  assert_eq "$(printf '3\n1')" "$(cat "$home/.cache/motd/mise_status")" \
    "motd preserves previous valid mise cache when refresh fails"

  # Valid refresh updates expired cache cleanly.
  cat > "$home/bin/mise" <<'EOF'
#!/usr/bin/env sh
case "${1:-}" in
  outdated)
    printf 'node  22  22.1.0  22.2.0\nfd    10  10.2.0  10.3.0\n'
    ;;
  version)
    printf '2026.12.6 macos-x64 (latest: 2026.12.7 available)\n'
    ;;
esac
EOF
  chmod +x "$home/bin/mise"
  run_isolated_env "$home" PATH="$home/bin:$PATH" MOTD_NO_ASYNC=1 MOTD_SYNC_REFRESH=1 LINES=50 COLUMNS=120 zsh "$REPO_ROOT/bin/motd" >/dev/null
  assert_eq "$(printf '2\n1')" "$(cat "$home/.cache/motd/mise_status")" \
    "motd updates expired mise cache when refresh succeeds"

  # Verify apt-check parsing across single-line (no newline), trailing newline, and multi-line stderr outputs.
  local mock_apt="$home/bin/mock-apt-check"
  cat > "$mock_apt" <<'EOF'
#!/usr/bin/env sh
case "${MOCK_APT_CASE:-}" in
  zero)      printf '0;0' >&2 ;;
  single)    printf '12;3' >&2 ;;
  newline)   printf '12;3\n' >&2 ;;
  multiline) printf '15;4\nextra diagnostic line\n' >&2 ;;
esac
EOF
  chmod +x "$mock_apt"

  rm -f "$home/.cache/motd/apt_status"
  run_isolated_env "$home" MOTD_APT_CHECK_BIN="$mock_apt" MOCK_APT_CASE=zero MOTD_NO_ASYNC=1 MOTD_SYNC_REFRESH=1 LINES=50 COLUMNS=120 zsh "$REPO_ROOT/bin/motd" >/dev/null
  assert_eq "$(printf '0\n0')" "$(cat "$home/.cache/motd/apt_status")" \
    "motd caches 0;0 single-line apt-check output without trailing newline"

  touch -t 202001010000 "$home/.cache/motd/apt_status"
  run_isolated_env "$home" MOTD_APT_CHECK_BIN="$mock_apt" MOCK_APT_CASE=single MOTD_NO_ASYNC=1 MOTD_SYNC_REFRESH=1 LINES=50 COLUMNS=120 zsh "$REPO_ROOT/bin/motd" >/dev/null
  assert_eq "$(printf '12\n3')" "$(cat "$home/.cache/motd/apt_status")" \
    "motd caches 12;3 single-line apt-check output without trailing newline"

  local apt_render_out
  apt_render_out="$(run_isolated_env "$home" MOTD_APT_CHECK_BIN="$mock_apt" MOTD_NO_ASYNC=1 LINES=50 COLUMNS=120 zsh "$REPO_ROOT/bin/motd")"
  assert_contains "$apt_render_out" "12 updates, 3 security updates" \
    "motd renders cached apt-check update and security counts"

  touch -t 202001010000 "$home/.cache/motd/apt_status"
  run_isolated_env "$home" MOTD_APT_CHECK_BIN="$mock_apt" MOCK_APT_CASE=newline MOTD_NO_ASYNC=1 MOTD_SYNC_REFRESH=1 LINES=50 COLUMNS=120 zsh "$REPO_ROOT/bin/motd" >/dev/null
  assert_eq "$(printf '12\n3')" "$(cat "$home/.cache/motd/apt_status")" \
    "motd caches 12;3 apt-check output with trailing newline"

  touch -t 202001010000 "$home/.cache/motd/apt_status"
  run_isolated_env "$home" MOTD_APT_CHECK_BIN="$mock_apt" MOCK_APT_CASE=multiline MOTD_NO_ASYNC=1 MOTD_SYNC_REFRESH=1 LINES=50 COLUMNS=120 zsh "$REPO_ROOT/bin/motd" >/dev/null
  assert_eq "$(printf '15\n4')" "$(cat "$home/.cache/motd/apt_status")" \
    "motd caches first line of multi-line apt-check output"
}

test_git_config_credential_helper() {
  local helper_cmd
  helper_cmd="$(git config --file "$REPO_ROOT/git/config" --get-all credential.https://github.com.helper | tail -n 1)"
  helper_cmd="${helper_cmd#!}"

  if [ -n "$helper_cmd" ] && sh -n -c "$helper_cmd \"\$@\"" _ get; then
    printf 'PASS: git/config credential helper parses as valid POSIX sh\n'
  else
    printf 'FAIL: git/config credential helper has invalid syntax: %s\n' "$helper_cmd" >&2
    exit 1
  fi
}

test_zsh_startup
test_bash_startup
test_motd_smoke
test_git_config_credential_helper

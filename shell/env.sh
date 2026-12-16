# shellcheck shell=sh
#
# Shared environment configuration for POSIX-compatible shells.
#

# Ensure DOTPATH is set so other scripts can reference the dotfiles repo.
if [ -z "${DOTPATH:-}" ]; then
  DOTPATH="$HOME/.dotfiles"
fi
export DOTPATH

# XDG Base Directory defaults (allow user overrides).
: "${XDG_CONFIG_HOME:=$HOME/.config}"
: "${XDG_CACHE_HOME:=$HOME/.cache}"
: "${XDG_DATA_HOME:=$HOME/.local/share}"
: "${XDG_STATE_HOME:=$HOME/.local/state}"
export XDG_CONFIG_HOME XDG_CACHE_HOME XDG_DATA_HOME XDG_STATE_HOME

# Editor / pager
: "${EDITOR:=nvim}"
export EDITOR
export GIT_EDITOR="$EDITOR"
export PAGER="${PAGER:-less}"

# Locale
if [ -z "${LANG:-}" ]; then
  if command -v locale >/dev/null 2>&1; then
    _avail_locales="$(locale -a 2>/dev/null || true)"
    case "$_avail_locales" in
      *en_US.UTF-8*|*en_US.utf8*) LANG="en_US.UTF-8" ;;
      *C.UTF-8*|*C.utf8*) LANG="C.UTF-8" ;;
      *) LANG="${LANG:-C}" ;;
    esac
    unset _avail_locales
  else
    LANG="C.UTF-8"
  fi
fi
export LANG

# Less configuration
export LESS='-R -f -X -i -P ?f%f:(stdin). ?lb%lb?L/%L.. [?eEOF:?pb%pb\%..]'
export LESSCHARSET='utf-8'
export LESS_TERMCAP_mb='\E[01;31m'
export LESS_TERMCAP_md='\E[01;31m'
export LESS_TERMCAP_me='\E[0m'
export LESS_TERMCAP_se='\E[0m'
export LESS_TERMCAP_so='\E[00;44;37m'
export LESS_TERMCAP_ue='\E[0m'
export LESS_TERMCAP_us='\E[01;32m'

# Colors
export LSCOLORS="${LSCOLORS:-exfxcxdxbxegedabagacad}"
export LS_COLORS="${LS_COLORS:-di=34:ln=35:so=32:pi=33:ex=31:bd=46;34:cd=43;34:su=41;30:sg=46;30:tw=42;30:ow=43;30}"

# Tool-specific configuration
export GHQ_ROOT="${GHQ_ROOT:-$HOME/Projects}"
export GOPATH="${GOPATH:-$XDG_DATA_HOME/go}"
export NODE_REPL_HISTORY="$XDG_DATA_HOME/node_repl_history"
export NPM_CONFIG_USERCONFIG="$XDG_CONFIG_HOME/npm/npmrc"
export MISE_RUSTUP_HOME="${MISE_RUSTUP_HOME:-${RUSTUP_HOME:-$XDG_DATA_HOME/rustup}}"
export MISE_CARGO_HOME="${MISE_CARGO_HOME:-${CARGO_HOME:-$XDG_DATA_HOME/cargo}}"

# History directories can be handled per-shell, but ensure base directories exist.
for _xdg_dir in "$XDG_STATE_HOME" "$XDG_CACHE_HOME" "$XDG_DATA_HOME"; do
  [ -d "$_xdg_dir" ] || mkdir -p "$_xdg_dir"
done
unset _xdg_dir

# Configure fzf defaults if available.
export FZF_DEFAULT_OPTS="${FZF_DEFAULT_OPTS:---extended --ansi --multi}"

# Default browser integration for WSL2 when BROWSER is unset.
if [ -z "${BROWSER:-}" ] && { [ -n "${WSL_DISTRO_NAME:-}" ] || [ -r /proc/sys/fs/binfmt_misc/WSLInterop ]; }; then
  if command -v wslview >/dev/null 2>&1; then
    export BROWSER="wslview"
  elif command -v explorer.exe >/dev/null 2>&1; then
    export BROWSER="explorer.exe"
  fi
fi

# Helper to prepend directories to PATH in deterministic precedence order.
# Pass "always" as the second argument to include user tool directories
# even before their first global package install creates them on disk.
_path_prepend() {
  case "${1:-}" in
    ""|*:*) return 0 ;;
    /*) ;;
    *) return 0 ;;
  esac

  if [ "${2:-}" != "always" ] && [ ! -d "$1" ]; then
    return 0
  fi

  case ":$PATH:" in
    *":$1:"*)
      _old_path="$PATH:"
      _new_path=""
      while [ -n "$_old_path" ]; do
        _seg="${_old_path%%:*}"
        _old_path="${_old_path#*:}"
        if [ -n "$_seg" ] && [ "$_seg" != "$1" ]; then
          if [ -n "$_new_path" ]; then
            _new_path="$_new_path:$_seg"
          else
            _new_path="$_seg"
          fi
        fi
      done
      if [ -n "$_new_path" ]; then
        PATH="$1:$_new_path"
      else
        PATH="$1"
      fi
      unset _old_path _new_path _seg
      ;;
    *)
      if [ -n "$PATH" ]; then
        PATH="$1:$PATH"
      else
        PATH="$1"
      fi
      ;;
  esac
}

if [ -n "${GOBIN:-}" ]; then
  _go_bin="${GOBIN%/}"
else
  _first_gopath="${GOPATH%%:*}"
  _first_gopath="${_first_gopath%/}"
  _go_bin="$_first_gopath/bin"
  unset _first_gopath
fi

# Preserve an already-activated Python virtual environment ahead of global tool paths.
_active_venv_bin=""
if [ -n "${VIRTUAL_ENV:-}" ]; then
  _venv_candidate="${VIRTUAL_ENV%/}/bin"
  if [ -d "$_venv_candidate" ]; then
    case ":$PATH:" in
      *":$_venv_candidate:"*)
        _active_venv_bin="$_venv_candidate"
        ;;
    esac
  fi
  unset _venv_candidate
fi

_path_prepend /usr/local/sbin
_path_prepend /usr/local/bin
_path_prepend /opt/homebrew/sbin
_path_prepend /opt/homebrew/bin
_path_prepend "$_go_bin" always
_path_prepend "$XDG_DATA_HOME/npm/bin" always
_path_prepend "$HOME/.cargo/bin"
_path_prepend "${CARGO_HOME:-$MISE_CARGO_HOME}/bin" always
_path_prepend "$XDG_DATA_HOME/mise/shims" always
_path_prepend "$HOME/.local/bin"
_path_prepend "$HOME/bin"
_path_prepend "$DOTPATH/bin"
if [ -n "$_active_venv_bin" ]; then
  _path_prepend "$_active_venv_bin"
fi
export PATH

unset _go_bin _active_venv_bin
unset -f _path_prepend

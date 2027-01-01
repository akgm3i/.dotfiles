# shellcheck shell=bash
#
# Shared symlink manifest and filesystem helpers for install.sh and uninstall.sh.
# Compatible with Bash 3.2+ (macOS /bin/bash and Linux).
#

if ! declare -F log_info >/dev/null 2>&1; then
    log_info() {
        printf "\e[34m[INFO]\e[m %s\n" "$1"
    }
fi

if ! declare -F log_error >/dev/null 2>&1; then
    log_error() {
        printf "\e[31m[ERROR]\e[m %s\n" "$1" >&2
    }
fi

# Legacy XDG config directories that were previously symlinked as whole directories
# and have been retired from active management.
# shellcheck disable=SC2034
DOTFILES_LEGACY_CONFIG_DIRS=(tmux bash)

# Populate DOTFILES_ACTIVE_CONFIG_DIRS for the given mode:
#   "current" (default): directories active on the current OS
#   "all":               directories active on any supported OS
collect_active_config_dirs() {
    local os_mode="${1:-current}"
    # shellcheck disable=SC2034
    DOTFILES_ACTIVE_CONFIG_DIRS=(git gh zsh sheldon mise npm)
    if [ "$os_mode" = "all" ] || [ "$(uname)" = "Darwin" ]; then
        # shellcheck disable=SC2034
        DOTFILES_ACTIVE_CONFIG_DIRS+=(iterm2)
    fi
}

DOTFILES_LINK_SOURCES=()
# shellcheck disable=SC2034
DOTFILES_LINK_TARGETS=()
DOTFILES_MANAGED_SOURCES_ALL=()

_register_managed_link() {
    DOTFILES_LINK_SOURCES+=("$1")
    # shellcheck disable=SC2034
    DOTFILES_LINK_TARGETS+=("$2")
}

# Populate parallel arrays DOTFILES_LINK_SOURCES and DOTFILES_LINK_TARGETS
# representing managed file-level symlinks (source in $DOTPATH -> target in $HOME/$XDG_CONFIG_HOME).
#   "current" (default): links applicable to the current OS
#   "all":               links across all supported OSes (used for ownership/uninstall checks)
collect_managed_links() {
    local os_mode="${1:-current}"

    DOTFILES_LINK_SOURCES=()
    # shellcheck disable=SC2034
    DOTFILES_LINK_TARGETS=()

    _register_managed_link "$DOTPATH/git/config"           "$XDG_CONFIG_HOME/git/config"
    _register_managed_link "$DOTPATH/git/ignore"           "$XDG_CONFIG_HOME/git/ignore"
    _register_managed_link "$DOTPATH/gh/config.yml"        "$XDG_CONFIG_HOME/gh/config.yml"
    _register_managed_link "$DOTPATH/mise/config.toml"     "$XDG_CONFIG_HOME/mise/config.toml"
    _register_managed_link "$DOTPATH/npm/npmrc"            "$XDG_CONFIG_HOME/npm/npmrc"
    _register_managed_link "$DOTPATH/sheldon/plugins.toml" "$XDG_CONFIG_HOME/sheldon/plugins.toml"
    _register_managed_link "$DOTPATH/zsh/.zshenv"          "$HOME/.zshenv"
    _register_managed_link "$DOTPATH/zsh/.zshenv"          "$XDG_CONFIG_HOME/zsh/.zshenv"
    _register_managed_link "$DOTPATH/zsh/.zshrc"           "$XDG_CONFIG_HOME/zsh/.zshrc"
    _register_managed_link "$DOTPATH/bash/.bashrc"         "$HOME/.bashrc"
    _register_managed_link "$DOTPATH/bash/.bash_profile"   "$HOME/.bash_profile"

    local old_nullglob
    old_nullglob="$(shopt -p nullglob || true)"
    shopt -s nullglob

    local zfile zbase
    for zfile in "$DOTPATH/zsh"/[0-9][0-9]_*.zsh; do
        zbase="$(basename "$zfile")"
        case "$zbase" in
            *secret*.zsh) continue ;;
        esac
        _register_managed_link "$zfile" "$XDG_CONFIG_HOME/zsh/$zbase"
    done

    eval "$old_nullglob"

    if [ "$os_mode" = "all" ] || [ "$(uname)" = "Darwin" ]; then
        _register_managed_link "$DOTPATH/iterm2/com.googlecode.iterm2.plist" "$XDG_CONFIG_HOME/iterm2/com.googlecode.iterm2.plist"
    fi
}

refresh_managed_sources_cache() {
    local saved_sources=("${DOTFILES_LINK_SOURCES[@]+"${DOTFILES_LINK_SOURCES[@]}"}")
    local saved_targets=("${DOTFILES_LINK_TARGETS[@]+"${DOTFILES_LINK_TARGETS[@]}"}")

    collect_managed_links "all"
    DOTFILES_MANAGED_SOURCES_ALL=("${DOTFILES_LINK_SOURCES[@]+"${DOTFILES_LINK_SOURCES[@]}"}")

    DOTFILES_LINK_SOURCES=("${saved_sources[@]+"${saved_sources[@]}"}")
    # shellcheck disable=SC2034
    DOTFILES_LINK_TARGETS=("${saved_targets[@]+"${saved_targets[@]}"}")
}

is_managed_repo_entry() {
    local dir_name="$1"
    local base_name="$2"

    if [ "$base_name" = ".gitignore" ]; then
        return 0
    fi

    if [ "$dir_name" = "zsh" ]; then
        case "$base_name" in
            *secret*.zsh)
                return 1
                ;;
        esac
    fi

    if [ "${#DOTFILES_MANAGED_SOURCES_ALL[@]}" -eq 0 ]; then
        refresh_managed_sources_cache
    fi

    local candidate="$DOTPATH/$dir_name/$base_name"
    local src
    for src in "${DOTFILES_MANAGED_SOURCES_ALL[@]}"; do
        if [ "$src" = "$candidate" ]; then
            return 0
        fi
    done

    if command -v git >/dev/null 2>&1 && git -C "$DOTPATH" ls-files --error-unmatch "$dir_name/$base_name" >/dev/null 2>&1; then
        return 0
    fi

    return 1
}

is_dir_empty() {
    local dir="$1"
    [ -d "$dir" ] || return 1

    local old_dotglob old_nullglob
    old_dotglob="$(shopt -p dotglob || true)"
    old_nullglob="$(shopt -p nullglob || true)"
    shopt -s dotglob nullglob

    local entries=("$dir"/*)

    eval "$old_dotglob"
    eval "$old_nullglob"

    [ ${#entries[@]} -eq 0 ]
}

canonicalize_path() {
    local p="$1"
    local dir base resolved_dir
    dir="$(dirname "$p")"
    base="$(basename "$p")"
    if [ -d "$dir" ]; then
        resolved_dir="$(cd "$dir" 2>/dev/null && pwd -P)" || return 1
        printf '%s/%s\n' "$resolved_dir" "$base"
        return 0
    fi
    return 1
}

is_symlink_to_source() {
    local link_path="$1"
    local expected_src="$2"
    [ -L "$link_path" ] || return 1

    local actual_target
    actual_target="$(readlink "$link_path")"
    if [ "$actual_target" = "$expected_src" ]; then
        return 0
    fi

    local target_full="$actual_target"
    case "$actual_target" in
        /*) ;;
        *) target_full="$(dirname "$link_path")/$actual_target" ;;
    esac

    local canon_actual canon_expected
    canon_actual="$(canonicalize_path "$target_full")" || return 1
    canon_expected="$(canonicalize_path "$expected_src")" || return 1
    [ "$canon_actual" = "$canon_expected" ]
}

is_managed_zsh_module_symlink() {
    local zlink="$1"
    [ -L "$zlink" ] || return 1

    local zbase
    zbase="$(basename "$zlink")"
    case "$zbase" in
        *secret*.zsh)
            return 1
            ;;
        [0-9][0-9]_*.zsh)
            is_symlink_to_source "$zlink" "$DOTPATH/zsh/$zbase"
            return $?
            ;;
        *)
            return 1
            ;;
    esac
}

is_symlink_to_dir() {
    local dest_dir="$1"
    local src_dir="$2"
    local raw_target resolved_dest resolved_src

    raw_target="$(readlink "$dest_dir")"
    if [ "$raw_target" = "$src_dir" ]; then
        return 0
    fi

    if [ -d "$dest_dir" ] && [ -d "$src_dir" ]; then
        resolved_dest="$(cd "$dest_dir" 2>/dev/null && pwd -P)" || return 1
        resolved_src="$(cd "$src_dir" 2>/dev/null && pwd -P)" || return 1
        if [ "$resolved_dest" = "$resolved_src" ]; then
            return 0
        fi
    fi

    return 1
}

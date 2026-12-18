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

# Populate parallel arrays DOTFILES_LINK_SOURCES and DOTFILES_LINK_TARGETS
# representing managed file-level symlinks (source in $DOTPATH -> target in $HOME/$XDG_CONFIG_HOME).
#   "current" (default): links applicable to the current OS
#   "all":               links across all supported OSes (used for ownership/uninstall checks)
collect_managed_links() {
    local os_mode="${1:-current}"

    DOTFILES_LINK_SOURCES=(
        "$DOTPATH/git/config"
        "$DOTPATH/git/ignore"
        "$DOTPATH/gh/config.yml"
        "$DOTPATH/mise/config.toml"
        "$DOTPATH/npm/npmrc"
        "$DOTPATH/sheldon/plugins.toml"
        "$DOTPATH/zsh/.zshenv"
        "$DOTPATH/zsh/.zshenv"
        "$DOTPATH/zsh/.zshrc"
        "$DOTPATH/bash/.bashrc"
        "$DOTPATH/bash/.bash_profile"
    )
    # shellcheck disable=SC2034
    DOTFILES_LINK_TARGETS=(
        "$XDG_CONFIG_HOME/git/config"
        "$XDG_CONFIG_HOME/git/ignore"
        "$XDG_CONFIG_HOME/gh/config.yml"
        "$XDG_CONFIG_HOME/mise/config.toml"
        "$XDG_CONFIG_HOME/npm/npmrc"
        "$XDG_CONFIG_HOME/sheldon/plugins.toml"
        "$HOME/.zshenv"
        "$XDG_CONFIG_HOME/zsh/.zshenv"
        "$XDG_CONFIG_HOME/zsh/.zshrc"
        "$HOME/.bashrc"
        "$HOME/.bash_profile"
    )

    local old_nullglob
    old_nullglob="$(shopt -p nullglob || true)"
    shopt -s nullglob

    local zfile zbase
    for zfile in "$DOTPATH/zsh"/[0-9][0-9]_*.zsh; do
        zbase="$(basename "$zfile")"
        case "$zbase" in
            *secret*.zsh) continue ;;
        esac
        DOTFILES_LINK_SOURCES+=("$zfile")
        DOTFILES_LINK_TARGETS+=("$XDG_CONFIG_HOME/zsh/$zbase")
    done

    eval "$old_nullglob"

    if [ "$os_mode" = "all" ] || [ "$(uname)" = "Darwin" ]; then
        DOTFILES_LINK_SOURCES+=("$DOTPATH/iterm2/com.googlecode.iterm2.plist")
        DOTFILES_LINK_TARGETS+=("$XDG_CONFIG_HOME/iterm2/com.googlecode.iterm2.plist")
    fi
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

    local candidate="$DOTPATH/$dir_name/$base_name"
    collect_managed_links "all"
    local src
    for src in "${DOTFILES_LINK_SOURCES[@]}"; do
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

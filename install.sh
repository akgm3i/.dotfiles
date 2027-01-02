#!/usr/bin/env bash
# dotfiles installer.

set -euo pipefail

# --- Helper for logging ---
log_info() {
    printf "\e[34m[INFO]\e[m %s\n" "$1"
}

log_error() {
    printf "\e[31m[ERROR]\e[m %s\n" "$1" >&2
}

# --- Configuration ---
DOTFILES_REPO=${DOTFILES_REPO:-"https://github.com/akgm3i/.dotfiles.git"}

# Determine script directory if DOTPATH is not set
SCRIPT_ORIGIN_DIR=""
if [ -f "$0" ]; then
    SCRIPT_ORIGIN_DIR="$(cd "$(dirname "$0")" && pwd -P)"
fi

setup_dotpath() {
    if [ -n "${DOTPATH:-}" ]; then
        return
    fi

    if [ -n "$SCRIPT_ORIGIN_DIR" ] && [ -d "$SCRIPT_ORIGIN_DIR/.git" ] && [ -f "$SCRIPT_ORIGIN_DIR/shell/env.sh" ]; then
        DOTPATH="$SCRIPT_ORIGIN_DIR"
    else
        DOTPATH="$HOME/.dotfiles"
    fi
}
setup_dotpath
unset -f setup_dotpath

load_links_lib() {
    if declare -F collect_managed_links >/dev/null 2>&1; then
        return 0
    fi

    local lib_path=""
    if [ -r "$DOTPATH/scripts/lib/links.sh" ]; then
        lib_path="$DOTPATH/scripts/lib/links.sh"
    elif [ -n "$SCRIPT_ORIGIN_DIR" ] && [ -r "$SCRIPT_ORIGIN_DIR/scripts/lib/links.sh" ]; then
        lib_path="$SCRIPT_ORIGIN_DIR/scripts/lib/links.sh"
    else
        log_error "Shared link library not found: $DOTPATH/scripts/lib/links.sh"
        exit 1
    fi

    # shellcheck source=/dev/null
    . "$lib_path"
}

XDG_CONFIG_HOME=${XDG_CONFIG_HOME:-"$HOME/.config"}
XDG_CACHE_HOME=${XDG_CACHE_HOME:-"$HOME/.cache"}
XDG_DATA_HOME=${XDG_DATA_HOME:-"$HOME/.local/share"}
XDG_STATE_HOME=${XDG_STATE_HOME:-"$HOME/.local/state"}

# --- Globals ---
backup_dir=""

# --- Cleanup function for trap ---
cleanup() {
    local exit_code=$?
    if [ "$exit_code" -ne 0 ]; then
        log_error "Installation failed."
        if [ -n "$backup_dir" ]; then
            log_info "Your original files were backed up to: $backup_dir"
            log_info "You can restore them manually."
        fi
    fi
}

trap cleanup EXIT

# --- Check if a command exists ---
has() {
    command -v "$1" >/dev/null 2>&1
}

run_priv() {
    if [ "$(id -u)" -eq 0 ]; then
        "$@"
    elif has sudo; then
        sudo "$@"
    else
        log_error "Root privileges (sudo) required to install missing packages: $*"
        exit 1
    fi
}

# --- Main functions ---

clone_or_update_repo() {
    if [ -d "$DOTPATH/.git" ]; then
        if git -C "$DOTPATH" rev-parse --abbrev-ref --symbolic-full-name '@{u}' >/dev/null 2>&1; then
            log_info "Updating dotfiles repository in $DOTPATH..."
            git -C "$DOTPATH" pull --ff-only || log_info "Skipping git pull (local changes or diverged branch)."
        else
            log_info "Repository exists locally without upstream tracking; skipping git pull."
        fi
    elif [ ! -d "$DOTPATH" ]; then
        log_info "Cloning dotfiles repository to $DOTPATH..."
        mkdir -p "$(dirname "$DOTPATH")"
        git clone "$DOTFILES_REPO" "$DOTPATH"
    else
        log_info "Directory $DOTPATH already exists without .git; skipping clone/update."
    fi
}

check_dependencies() {
    log_info "Checking system dependencies..."
    local required_commands=(git zsh curl)
    local os
    os="$(uname)"

    if [ "$os" = "Darwin" ]; then
        PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
        export PATH
    fi

    local missing_commands=()
    local cmd
    for cmd in "${required_commands[@]}"; do
        if ! has "$cmd"; then
            log_info "$cmd is not installed. Adding to installation list."
            missing_commands+=("$cmd")
        fi
    done

    local need_build_tools=0
    if [ "$os" = "Linux" ]; then
        if ! has cc || ! has make; then
            need_build_tools=1
        fi
    fi

    if [ ${#missing_commands[@]} -eq 0 ] && [ "$need_build_tools" -eq 0 ]; then
        log_info "All required system dependencies are already installed."
        return 0
    fi

    if [ "$os" = "Darwin" ]; then
        if ! has brew; then
            log_info "Installing Homebrew..."
            NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
        fi
        if [ ${#missing_commands[@]} -gt 0 ]; then
            log_info "Installing ${missing_commands[*]} with Homebrew..."
            brew install "${missing_commands[@]}"
        fi
    elif [ "$os" = "Linux" ]; then
        if has apt-get; then
            local apt_pkgs=(ca-certificates)
            if [ ${#missing_commands[@]} -gt 0 ]; then
                apt_pkgs+=("${missing_commands[@]}")
            fi
            if [ "$need_build_tools" -eq 1 ]; then
                apt_pkgs+=(build-essential)
            fi
            log_info "Installing ${apt_pkgs[*]} with apt-get..."
            run_priv apt-get -qq update
            run_priv apt-get -qq install -y "${apt_pkgs[@]}"
        elif has dnf; then
            local dnf_pkgs=()
            if [ ${#missing_commands[@]} -gt 0 ]; then
                dnf_pkgs+=("${missing_commands[@]}")
            fi
            if [ "$need_build_tools" -eq 1 ]; then
                dnf_pkgs+=(gcc make)
            fi
            log_info "Installing ${dnf_pkgs[*]} with dnf..."
            run_priv dnf install -y "${dnf_pkgs[@]}"
        elif has pacman; then
            local pacman_pkgs=()
            if [ ${#missing_commands[@]} -gt 0 ]; then
                pacman_pkgs+=("${missing_commands[@]}")
            fi
            if [ "$need_build_tools" -eq 1 ]; then
                pacman_pkgs+=(base-devel)
            fi
            log_info "Installing ${pacman_pkgs[*]} with pacman..."
            run_priv pacman -Sy --noconfirm "${pacman_pkgs[@]}"
        elif has apk; then
            local apk_pkgs=()
            if [ ${#missing_commands[@]} -gt 0 ]; then
                apk_pkgs+=("${missing_commands[@]}")
            fi
            if [ "$need_build_tools" -eq 1 ]; then
                apk_pkgs+=(build-base)
            fi
            log_info "Installing ${apk_pkgs[*]} with apk..."
            run_priv apk add --no-cache "${apk_pkgs[@]}"
        else
            local missing_desc=()
            if [ ${#missing_commands[@]} -gt 0 ]; then
                missing_desc+=("${missing_commands[@]}")
            fi
            if [ "$need_build_tools" -eq 1 ]; then
                missing_desc+=(cc make)
            fi
            log_error "No supported package manager found. Please install missing dependencies manually: ${missing_desc[*]}"
            exit 1
        fi
    else
        log_error "Unsupported OS '$os'. Missing required commands: ${missing_commands[*]}"
        exit 1
    fi
}

ensure_backup_dir() {
    if [ -z "$backup_dir" ]; then
        backup_dir="$XDG_DATA_HOME/dotfiles/backup_$(date +%Y%m%d%H%M%S)"
        mkdir -p "$backup_dir"
        log_info "Created backup directory: $backup_dir"
    fi
}

backup_path_item() {
    local dest="$1"
    ensure_backup_dir
    log_info "Backing up existing file: $dest"
    local rel_dest="${dest#"$HOME/"}"
    local backup_path
    backup_path="$backup_dir/$(dirname "$rel_dest")"
    mkdir -p "$backup_path"
    if ! mv "$dest" "$backup_path/"; then
        log_error "Failed to back up $dest. Aborting."
        exit 1
    fi
}

migrate_legacy_dir_symlinks() {
    load_links_lib
    refresh_managed_sources_cache

    local legacy_name legacy_dest
    for legacy_name in "${DOTFILES_LEGACY_CONFIG_DIRS[@]}"; do
        legacy_dest="$XDG_CONFIG_HOME/$legacy_name"
        if is_symlink_to_source "$legacy_dest" "$DOTPATH/$legacy_name"; then
            rm "$legacy_dest"
            log_info "Removed legacy symlink: $legacy_dest"
        fi
    done

    collect_active_config_dirs "current"

    local dir_name dest_dir src_dir
    for dir_name in "${DOTFILES_ACTIVE_CONFIG_DIRS[@]}"; do
        dest_dir="$XDG_CONFIG_HOME/$dir_name"
        src_dir="$DOTPATH/$dir_name"
        if [ ! -L "$dest_dir" ]; then
            continue
        fi

        if is_symlink_to_dir "$dest_dir" "$src_dir"; then
            log_info "Migrating legacy directory symlink: $dest_dir"
            rm "$dest_dir"
            mkdir -p "$dest_dir"

            if [ -d "$src_dir" ]; then
                local old_dotglob old_nullglob
                old_dotglob="$(shopt -p dotglob || true)"
                old_nullglob="$(shopt -p nullglob || true)"
                shopt -s dotglob nullglob

                local entry base_name
                for entry in "$src_dir"/*; do
                    base_name="$(basename "$entry")"
                    if [ "$base_name" = "." ] || [ "$base_name" = ".." ]; then
                        continue
                    fi
                    if ! is_managed_repo_entry "$dir_name" "$base_name"; then
                        mv "$entry" "$dest_dir/"
                        log_info "Migrated local file to $dest_dir/$base_name"
                    fi
                done

                eval "$old_dotglob"
                eval "$old_nullglob"
            fi
        else
            backup_path_item "$dest_dir"
            mkdir -p "$dest_dir"
        fi
    done
}

create_symlinks() {
    load_links_lib
    log_info "Creating symbolic links..."

    # Ensure target directories exist
    mkdir -p "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$XDG_DATA_HOME" "$XDG_STATE_HOME" \
        "$XDG_STATE_HOME/zsh" "$XDG_STATE_HOME/bash"

    migrate_legacy_dir_symlinks

    collect_active_config_dirs "current"
    local dir_name
    for dir_name in "${DOTFILES_ACTIVE_CONFIG_DIRS[@]}"; do
        mkdir -p "$XDG_CONFIG_HOME/$dir_name"
    done

    local old_nullglob
    old_nullglob="$(shopt -p nullglob || true)"
    shopt -s nullglob

    local zlink
    for zlink in "$XDG_CONFIG_HOME/zsh"/[0-9][0-9]_*.zsh; do
        if [ -L "$zlink" ] && [ ! -e "$zlink" ] && is_managed_zsh_module_symlink "$zlink"; then
            rm "$zlink"
            log_info "Removed stale symlink: $zlink"
        fi
    done

    eval "$old_nullglob"

    collect_managed_links "current"

    local idx src dest
    for ((idx = 0; idx < ${#DOTFILES_LINK_SOURCES[@]}; idx++)); do
        src="${DOTFILES_LINK_SOURCES[$idx]}"
        dest="${DOTFILES_LINK_TARGETS[$idx]}"

        if [ ! -e "$src" ]; then
            log_error "Source file not found: $src"
            exit 1
        fi

        if [ -L "$dest" ] && [ "$(readlink "$dest")" = "$src" ]; then
            log_info "Already linked: $dest"
            continue
        fi

        if [ -e "$dest" ] || [ -L "$dest" ]; then
            backup_path_item "$dest"
        fi

        mkdir -p "$(dirname "$dest")"
        ln -snf "$src" "$dest"
        log_info "Linked $src -> $dest"
    done

    if [ "$(uname)" = "Darwin" ] && [ "${DOTFILES_SKIP_MACOS_DEFAULTS:-0}" != "1" ] && has defaults; then
        defaults write com.googlecode.iterm2 PrefsCustomFolder -string "$XDG_CONFIG_HOME/iterm2"
        defaults write com.googlecode.iterm2 LoadPrefsFromCustomFolder -bool true
        # Configure "Save changes: Manually" (1) so quitting iTerm2 does not overwrite
        # the tracked plist symlink with host-specific runtime paths.
        defaults write com.googlecode.iterm2 NoSyncNeverRemindPrefsChangesLostForFile -bool true
        defaults write com.googlecode.iterm2 NoSyncNeverRemindPrefsChangesLostForFile_selection -int 1
    fi
}

install_tools() {
    log_info "Installing additional tools..."

    local local_bin="$HOME/.local/bin"
    local mise_shims="$XDG_DATA_HOME/mise/shims"
    mkdir -p "$local_bin"

    PATH="$local_bin:$mise_shims:$PATH"
    export PATH

    local mise_bin="$local_bin/mise"
    if ! has mise && [ ! -x "$mise_bin" ]; then
        log_info "Installing mise..."
        curl -fsSL https://mise.run | sh
    fi

    local mise_cmd=""
    if [ -x "$mise_bin" ]; then
        mise_cmd="$mise_bin"
    elif has mise; then
        mise_cmd="$(command -v mise)"
    fi

    if [ -n "$mise_cmd" ]; then
        local mise_config="$XDG_CONFIG_HOME/mise/config.toml"
        if [ -r "$mise_config" ]; then
            "$mise_cmd" trust "$mise_config"
        fi
        "$mise_cmd" install
    fi

    if ! has sheldon && [ ! -x "$mise_shims/sheldon" ] && [ ! -x "$local_bin/sheldon" ]; then
        log_info "Installing sheldon..."
        curl --proto '=https' -fLsS https://rossmacarthur.github.io/install/crate.sh \
            | bash -s -- --repo rossmacarthur/sheldon --to "$local_bin"
    fi
}

switch_shell_to_zsh() {
    if [ "${CI:-}" = "true" ] || [ ! -t 0 ]; then
        log_info "Skipping automatic chsh in non-interactive environment."
        return 0
    fi

    local zsh_path
    zsh_path=$(command -v zsh)

    # Change default shell if it's not already zsh
    if [[ "$(basename "${SHELL:-}")" != "zsh" ]]; then
        log_info "Changing your default shell to Zsh..."
        log_info "You might be prompted for your password."
        if chsh -s "$zsh_path"; then
            log_info "Default shell successfully changed to Zsh."
        else
            log_error "Failed to change default shell. Please try running 'chsh -s $zsh_path' manually."
            log_error "You may need to add '$zsh_path' to /etc/shells."
        fi
    else
        log_info "Your default shell is already Zsh."
    fi
}

main() {
    local links_only=0
    while [ $# -gt 0 ]; do
        case "$1" in
            --links-only)
                links_only=1
                ;;
            -h|--help)
                printf 'Usage: %s [--links-only]\n' "$0"
                return 0
                ;;
            *)
                log_error "Unknown option: $1"
                return 1
                ;;
        esac
        shift
    done

    if [ "$links_only" -eq 1 ]; then
        create_symlinks
        log_info "✅ Symlink setup completed successfully!"
        return 0
    fi

    check_dependencies
    clone_or_update_repo
    create_symlinks
    install_tools
    switch_shell_to_zsh

    log_info "✅ Installation completed successfully!"

    # Guide the user to switch their shell for the current session.
    local current_shell
    current_shell=$(basename "$(ps -p $$ -o comm=)")
    if [[ "$current_shell" != "zsh" ]] && [ -t 1 ]; then
        log_info "To switch your current shell to zsh, please run the following command:"
        printf "\n    \e[32mexec zsh -l\e[m\n\n"
    else
        log_info "Please restart your shell to apply all changes."
        printf "\n    \e[32mexec %s -l\e[m\n\n" "${SHELL:-zsh}"
    fi
}

main "$@"

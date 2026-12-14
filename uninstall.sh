#!/usr/bin/env bash
# dotfiles uninstaller.

set -euo pipefail

# --- Configuration ---
setup_dotpath() {
    if [ -n "${DOTPATH:-}" ]; then
        return
    fi

    if [ -f "$0" ]; then
        local script_dir
        script_dir="$(cd "$(dirname "$0")" && pwd -P)"
        if [ -f "$script_dir/shell/env.sh" ]; then
            DOTPATH="$script_dir"
        else
            DOTPATH="$HOME/.dotfiles"
        fi
    else
        DOTPATH="$HOME/.dotfiles"
    fi
}
setup_dotpath
unset -f setup_dotpath

XDG_CONFIG_HOME=${XDG_CONFIG_HOME:-"$HOME/.config"}
XDG_DATA_HOME=${XDG_DATA_HOME:-"$HOME/.local/share"}

# --- Helper for logging ---
log_info() {
    printf "\e[34m[INFO]\e[m %s\n" "$1"
}

log_error() {
    printf "\e[31m[ERROR]\e[m %s\n" "$1" >&2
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

remove_managed_symlink() {
    local link_path="$1"
    local expected_src="$2"
    if [ ! -L "$link_path" ]; then
        log_info "Symlink not found, skipping: $link_path"
        return 0
    fi
    if is_symlink_to_source "$link_path" "$expected_src"; then
        rm "$link_path"
        log_info "Removed symlink: $link_path"
    else
        log_info "Skipping unmanaged symlink: $link_path"
    fi
}

# --- Main functions ---

remove_symlinks() {
    log_info "Removing symbolic links..."

    local pairs=(
        "$XDG_CONFIG_HOME/git/config:$DOTPATH/git/config"
        "$XDG_CONFIG_HOME/git/ignore:$DOTPATH/git/ignore"
        "$XDG_CONFIG_HOME/gh/config.yml:$DOTPATH/gh/config.yml"
        "$XDG_CONFIG_HOME/mise/config.toml:$DOTPATH/mise/config.toml"
        "$XDG_CONFIG_HOME/npm/npmrc:$DOTPATH/npm/npmrc"
        "$XDG_CONFIG_HOME/sheldon/plugins.toml:$DOTPATH/sheldon/plugins.toml"
        "$XDG_CONFIG_HOME/iterm2/com.googlecode.iterm2.plist:$DOTPATH/iterm2/com.googlecode.iterm2.plist"
        "$XDG_CONFIG_HOME/zsh/.zshenv:$DOTPATH/zsh/.zshenv"
        "$XDG_CONFIG_HOME/zsh/.zshrc:$DOTPATH/zsh/.zshrc"
        "$HOME/.zshenv:$DOTPATH/zsh/.zshenv"
        "$HOME/.bashrc:$DOTPATH/bash/.bashrc"
        "$HOME/.bash_profile:$DOTPATH/bash/.bash_profile"
    )

    local pair link_path expected_src
    for pair in "${pairs[@]}"; do
        link_path="${pair%%:*}"
        expected_src="${pair#*:}"
        remove_managed_symlink "$link_path" "$expected_src"
    done

    local old_nullglob
    old_nullglob="$(shopt -p nullglob || true)"
    shopt -s nullglob

    local zlink
    for zlink in "$XDG_CONFIG_HOME/zsh"/[0-9][0-9]_*.zsh; do
        case "$(basename "$zlink")" in
            *secret*.zsh) continue ;;
        esac
        remove_managed_symlink "$zlink" "$DOTPATH/zsh/$(basename "$zlink")"
    done

    eval "$old_nullglob"

    # Legacy directory symlinks (only removed if they actually point to $DOTPATH)
    local dir_name
    for dir_name in git gh zsh sheldon mise npm iterm2 tmux bash; do
        remove_managed_symlink "$XDG_CONFIG_HOME/$dir_name" "$DOTPATH/$dir_name"
    done
}

restore_backup() {
    log_info "Searching for backups..."
    local backup_parent_dir="$XDG_DATA_HOME/dotfiles"
    if [ ! -d "$backup_parent_dir" ]; then
        log_info "No backup directories found."
        return
    fi

    local old_nullglob
    old_nullglob="$(shopt -p nullglob || true)"
    shopt -s nullglob
    local backup_dirs=("$backup_parent_dir"/backup_*/)
    eval "$old_nullglob"

    if [ ${#backup_dirs[@]} -eq 0 ]; then
        log_info "No backup directories found."
        return
    fi

    local backup_to_restore=""
    if [ "${CI-}" = "true" ]; then
        # In CI, automatically select the latest backup
        local candidate
        for candidate in "${backup_dirs[@]}"; do
            if [ -z "$backup_to_restore" ] || [ ! "$candidate" -ot "$backup_to_restore" ]; then
                backup_to_restore="$candidate"
            fi
        done
    else
        # In interactive mode, let the user choose
        log_info "Available backups:"
        local backup_dir
        select backup_dir in "${backup_dirs[@]}" "Skip restoration"; do
            if [ -z "$backup_dir" ]; then
                log_error "Invalid selection."
                continue
            fi
            if [ "$backup_dir" = "Skip restoration" ]; then
                log_info "Skipping restoration."
                return
            fi
            if [ -d "$backup_dir" ]; then
                backup_to_restore="$backup_dir"
                break
            fi
            log_error "Invalid selection."
        done
    fi

    if [ -n "$backup_to_restore" ]; then
        log_info "Restoring files from: $backup_to_restore"
        # As we preserved the structure, we can copy the whole backup content to HOME
        # The backup contains subdirectories like .config, etc.
        if [ -d "$backup_to_restore" ]; then
            if [ "${CI-}" = "true" ]; then
                cp -r "${backup_to_restore%/}/." "$HOME/"
            else
                cp -ri "${backup_to_restore%/}/." "$HOME/"
            fi
            log_info "Restoration from backup completed."
        else
            log_error "Backup directory not found: $backup_to_restore"
        fi
    fi
}

prompt_yes_no() {
    while true; do
        read -r -p "$1 [y/N]: " answer
        case "$answer" in
            [Yy]*) return 0 ;;
            [Nn]*|"" ) return 1 ;;
            *) log_error "Invalid input." ;;
        esac
    done
}

should_uninstall_tool() {
    local prompt_msg="$1"
    local force_purge="${2:-0}"
    if [ "$force_purge" -eq 1 ] && { [ "${CI-}" = "true" ] || [ ! -t 0 ]; }; then
        return 0
    fi
    prompt_yes_no "$prompt_msg"
}

uninstall_sheldon() {
    local force_purge="${1:-0}"
    log_info "Checking for sheldon installation..."
    local sheldon_path="$HOME/.local/bin/sheldon"
    if [ -f "$sheldon_path" ]; then
        if should_uninstall_tool "Do you want to uninstall sheldon?" "$force_purge"; then
            log_info "Uninstalling sheldon..."
            rm "$sheldon_path"
            # Attempt to remove the parent directory if it's empty
            if [ -d "$HOME/.local/bin" ] && is_dir_empty "$HOME/.local/bin"; then
                log_info "Removing empty directory: $HOME/.local/bin"
                rmdir "$HOME/.local/bin"
            fi
            if [ -d "$HOME/.local" ] && is_dir_empty "$HOME/.local"; then
                log_info "Removing empty directory: $HOME/.local"
                rmdir "$HOME/.local"
            fi
            log_info "sheldon uninstalled."
        else
            log_info "Skipping sheldon uninstallation."
        fi
    else
        log_info "sheldon is not installed."
    fi
}

uninstall_mise() {
    local force_purge="${1:-0}"
    log_info "Checking for mise installation..."
    local mise_path="$HOME/.local/bin/mise"

    # Check for the existence of the mise binary as the primary indicator of installation.
    if [ ! -f "$mise_path" ]; then
        log_info "mise binary not found at $mise_path. Skipping uninstallation."
        return
    fi

    if should_uninstall_tool "Do you want to uninstall mise?" "$force_purge"; then
        # Attempt to use the official uninstaller first if the command is available.
        if [ -x "$mise_path" ]; then
            log_info "Uninstalling mise using '$mise_path implode --yes'..."
            if "$mise_path" implode --yes; then
                log_info "mise uninstalled successfully via 'mise implode --yes'."
                # implode should remove the binary, but we double-check and remove if it's still there.
                if [ -f "$mise_path" ]; then
                    rm "$mise_path"
                fi
                log_info "mise uninstallation complete."
                return
            else
                log_error "'mise implode --yes' command failed. Proceeding with manual removal."
            fi
        elif command -v mise >/dev/null 2>&1; then
            log_info "Uninstalling mise using 'mise implode --yes'..."
            if mise implode --yes; then
                log_info "mise uninstalled successfully via 'mise implode --yes'."
                if [ -f "$mise_path" ]; then
                    rm "$mise_path"
                fi
                log_info "mise uninstallation complete."
                return
            else
                log_error "'mise implode --yes' command failed. Proceeding with manual removal."
            fi
        else
            log_info "'mise' command not found in PATH. Proceeding with manual removal."
        fi

        # Fallback to manual removal.
        log_info "Attempting to manually remove mise files..."

        # Remove the binary
        log_info "Removing mise binary: $mise_path"
        rm "$mise_path"

        # Remove directories (never rm -rf mise_config_dir to preserve unmanaged/restored configs)
        local mise_data_dir=${MISE_DATA_DIR:-"$XDG_DATA_HOME/mise"}
        local mise_state_dir=${MISE_STATE_DIR:-"$HOME/.local/state/mise"}
        local mise_config_dir=${MISE_CONFIG_DIR:-"$XDG_CONFIG_HOME/mise"}
        local mise_cache_dir

        case "$(uname -s)" in
            Linux*)
                mise_cache_dir=${MISE_CACHE_DIR:-"$HOME/.cache/mise"}
                ;;
            Darwin*)
                mise_cache_dir=${MISE_CACHE_DIR:-"$HOME/Library/Caches/mise"}
                ;;
            *)
                mise_cache_dir=""
                ;;
        esac

        local dirs_to_remove=("$mise_data_dir" "$mise_state_dir")
        if [ -n "$mise_cache_dir" ]; then
            dirs_to_remove+=("$mise_cache_dir")
        fi

        local dir
        for dir in "${dirs_to_remove[@]}"; do
            if [ -d "$dir" ]; then
                log_info "Removing directory: $dir"
                rm -rf "$dir"
            else
                log_info "Directory not found, skipping: $dir"
            fi
        done

        if [ -d "$mise_config_dir" ] && is_dir_empty "$mise_config_dir"; then
            log_info "Removing empty directory: $mise_config_dir"
            rmdir "$mise_config_dir"
        fi

        log_info "mise manual uninstallation process completed."
    else
        log_info "Skipping mise uninstallation."
    fi
}

main() {
    local purge_tools=0
    while [ $# -gt 0 ]; do
        case "$1" in
            --purge-tools)
                purge_tools=1
                ;;
            -h|--help)
                printf 'Usage: %s [--purge-tools]\n' "$0"
                return 0
                ;;
            *)
                log_error "Unknown option: $1"
                return 1
                ;;
        esac
        shift
    done

    remove_symlinks
    restore_backup

    if [ "$purge_tools" -eq 1 ]; then
        uninstall_sheldon 1
        uninstall_mise 1
    elif [ "${CI-}" = "true" ] || [ ! -t 0 ]; then
        log_info "Skipping tool uninstallation (pass --purge-tools to remove sheldon/mise)."
    else
        uninstall_sheldon 0
        uninstall_mise 0
    fi

    log_info "✅ Uninstallation completed successfully!"
}

main "$@"

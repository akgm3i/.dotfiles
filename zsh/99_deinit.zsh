#
# deinitialize.
#

# Source any secret files with fail-closed ownership and permission checks.
()
{
    local f secret_dir has_zstat=0
    local -A secret_stat
    secret_dir="${ZDOTDIR:-${DOTPATH:-$HOME/.dotfiles}/zsh}"
    if zmodload -F zsh/stat b:zstat 2>/dev/null; then
        has_zstat=1
    fi

    for f in "${secret_dir}"/*secret*.zsh(N-.)
    do
        if (( ! has_zstat )) || ! zstat -H secret_stat -- "$f" 2>/dev/null; then
            printf 'zsh: warning: skipping secret file because permissions could not be verified: %s\n' "$f" >&2
            continue
        fi
        if (( secret_stat[uid] != UID && secret_stat[uid] != 0 )); then
            printf 'zsh: warning: skipping secret file owned by another user: %s\n' "$f" >&2
            continue
        fi
        if (( secret_stat[mode] & 8#022 )); then
            printf 'zsh: warning: skipping group/world-writable secret file (%04o): %s; run chmod 600\n' \
                "$(( secret_stat[mode] & 8#7777 ))" "$f" >&2
            continue
        fi
        if (( secret_stat[mode] & 8#077 )); then
            printf 'zsh: warning: insecure permissions (%04o) on %s; recommend chmod 600\n' \
                "$(( secret_stat[mode] & 8#7777 ))" "$f" >&2
        fi
        source "$f"
    done
}

#
# Display a spider ASCII art on exit, if the terminal is large enough.
#
if [[ -o interactive ]]; then
    motd
fi

#
# Defines keybinds.
#

# Keybindings require an active Zsh Line Editor attached to an interactive TTY.
[[ -o zle && -t 0 ]] || return 0

# Vim-like keybind as default
bindkey -v

# Vim-like escaping jj keybind
bindkey -M viins 'jj' vi-cmd-mode

bindkey -M viins '^A'  beginning-of-line
bindkey -M viins '^E'  end-of-line

# Safe Ctrl-R fallback when fzf < 0.48 (without --zsh) or fzf is absent.
_fuzzy-select-history() {
    setopt local_options no_pipefail
    if ! (( $+commands[fzf] )); then
        zle && zle .history-incremental-search-backward
        return
    fi

    local raw_hist selected
    local -aU hist_lines=()
    raw_hist="$(fc -l -n -r 1 2>/dev/null)"
    [[ -n "$raw_hist" ]] && hist_lines=("${(@f)raw_hist}")
    if selected="$({ (( ${#hist_lines} )) && print -rl -- "${hist_lines[@]}"; } | fzf --query "$LBUFFER")"; then
        BUFFER="$selected"
        CURSOR=$#BUFFER
    fi
    zle && zle reset-prompt
}
zle -N _fuzzy-select-history

# Enable official fzf Zsh integration (Ctrl-R, Ctrl-T, Alt-C) when supported.
() {
    local fzf_init
    if (( $+commands[fzf] )) && fzf_init="$(fzf --zsh 2>/dev/null)" && [[ -n "$fzf_init" ]]; then
        eval "$fzf_init"
    else
        bindkey '^R' _fuzzy-select-history
        bindkey -M viins '^R' _fuzzy-select-history
        bindkey -M vicmd '^R' _fuzzy-select-history
    fi
}

#
# Defines keybinds.
#

# Vim-like keybind as default
bindkey -v

# Vim-like escaping jj keybind
bindkey -M viins 'jj' vi-cmd-mode

bindkey -M viins '^A'  beginning-of-line
bindkey -M viins '^E'  end-of-line

bindkey '^R' _fuzzy-select-history

# Ctrl-R
# fuzzy history search
_fuzzy-select-history() {
    BUFFER=$(fc -l -n -r 1 | awk '!a[$0]++' | fzf --query "$LBUFFER")

    CURSOR=$#BUFFER
    zle reset-prompt
}
zle -N _fuzzy-select-history

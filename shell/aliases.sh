# shellcheck shell=sh
#
# Shared aliases for POSIX-compatible shells.
#

alias ..='cd ../'

if command -v eza >/dev/null 2>&1; then
  alias ls='eza --git --icons'
  alias ld='eza -ld'
  alias ll='eza -lF'
  alias la='eza -aF'
  alias lla='eza -laF'
  alias lx='eza -lXB'
  alias lk='eza -lSr'
  alias lt='eza -ltr'
  alias lc='eza -ltcr'
  alias lu='eza -ltur'
  alias lr='eza -lR'
fi

if command -v bat >/dev/null 2>&1; then
  alias cat='bat'
fi

# shellcheck shell=bash
#
# Login shell configuration for Bash.
#

if [ -r "$HOME/.bashrc" ]; then
  # shellcheck source=/dev/null
  . "$HOME/.bashrc"
fi

if [ -r "$HOME/.bash_profile.local" ]; then
  # shellcheck source=/dev/null
  . "$HOME/.bash_profile.local"
fi

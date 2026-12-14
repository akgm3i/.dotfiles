# sheldon completions --shell zsh > /path/to/completions/_sheldon

# Add local completions
fpath=("$XDG_CONFIG_HOME/zsh/completions" $fpath)

# Add completions from cache
() {
  local cache_completions_dir="${XDG_CACHE_HOME:-$HOME/.cache}/zsh/completions"
  fpath=("$cache_completions_dir" $fpath)

  local mise_bin="${commands[mise]:-}"
  if [[ -n "$mise_bin" ]]; then
    local mise_completion_file="$cache_completions_dir/_mise"
    if [[ ! -f "$mise_completion_file" || "$mise_bin" -nt "$mise_completion_file" ]]; then
      mkdir -p "$cache_completions_dir"
      local mise_tmp="${mise_completion_file}.tmp.$$"
      if "$mise_bin" completion zsh > "$mise_tmp" 2>/dev/null && [[ -s "$mise_tmp" ]]; then
        mv -f "$mise_tmp" "$mise_completion_file"
      else
        rm -f "$mise_tmp"
      fi
    fi
  fi
}

# initialise completions with ZSH's compinit
autoload -Uz compinit
() {
  local zcompdump="${XDG_CACHE_HOME:-$HOME/.cache}/zsh/zcompdump-${ZSH_VERSION}"
  [[ -d "${zcompdump:h}" ]] || mkdir -p "${zcompdump:h}"
  local -a fresh=("${zcompdump}"(N.mh-24))
  if (( ${#fresh} )); then
    compinit -C -d "$zcompdump"
  else
    compinit -d "$zcompdump"
    touch "$zcompdump"
  fi
}
zstyle ':completion:*' cache-path "${XDG_CACHE_HOME:-$HOME/.cache}/zsh/zcompcache"

function cdrepo {
  local repodir="$( ghq list -p | fzf -1 +m --query "${*:-}" )"
  if [ ! -z "$repodir" ] ; then
    cd "$repodir"
  fi
}

function cddot {
  local target="${DOTPATH:-}"
  if [ -z "$target" ] || [ ! -d "$target" ]; then
    printf 'cddot: DOTPATH directory is unavailable\n' >&2
    return 1
  fi
  cd "$target"
}

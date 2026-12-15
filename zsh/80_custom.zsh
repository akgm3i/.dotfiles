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
  if ! (( $+commands[ghq] && $+commands[fzf] )); then
    print -u2 'cdrepo: ghq and fzf are required'
    return 1
  fi

  setopt local_options no_pipefail
  local repos repodir
  repos="$(ghq list -p)" || return
  [[ -n "$repos" ]] || return 1
  repodir="$(print -r -- "$repos" | fzf -1 +m --query "${*:-}")" || return
  if [[ -n "$repodir" ]]; then
    builtin cd -- "$repodir"
  fi
}

function cddot {
  local target="${DOTPATH:-}"
  if [[ -z "$target" || ! -d "$target" ]]; then
    print -u2 'cddot: DOTPATH directory is unavailable'
    return 1
  fi
  builtin cd -- "$target"
}

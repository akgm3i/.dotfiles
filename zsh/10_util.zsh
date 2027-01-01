#
# Defines util functions.
#


has() {
    whence -- "${1:?too few arguments}" >/dev/null 2>&1
}

# reload resets Completion function
reload() {
    local -a f
    f=("$ZDOTDIR"/completions/*(N.))
    if (( ${#f} )); then
        unfunction "${(@)f:t}" 2>/dev/null
        autoload -Uz "${(@)f:t}"
    fi
}

# is_login_shell returns true if current shell is first shell
is_login_shell() {
    [[ $SHLVL == 1 ]]
}

# is_git_repo returns true if cwd is in git repository
is_git_repo() {
    git rev-parse --is-inside-work-tree &>/dev/null
    return $status
}

# shell_has_started_interactively returns true if the current shell is
# running from command line
shell_has_started_interactively() {
    [[ -n ${PS1:-} ]]
}

# is_ssh_running returns true if running inside an SSH session
is_ssh_running() {
    [[ -n "${SSH_CONNECTION:-}${SSH_CLIENT:-}${SSH_TTY:-}" ]]
}

# ostype returns the lowercase OS name using Zsh builtin OSTYPE
ostype() {
    print -r -- "${OSTYPE:l}"
}

# os_detect exports PLATFORM using Zsh builtin OSTYPE without spawning uname
os_detect() {
    export PLATFORM
    case "${OSTYPE:l}" in
        *linux*)  PLATFORM='linux'   ;;
        *darwin*) PLATFORM='osx'     ;;
        *)        PLATFORM='unknown' ;;
    esac
}

# is_osx returns true if running OS is macOS
is_osx() {
    os_detect
    [[ "$PLATFORM" == "osx" ]]
}
alias is_mac=is_osx

# is_linux returns true if running OS is GNU/Linux
is_linux() {
    os_detect
    [[ "$PLATFORM" == "linux" ]]
}

# is_wsl returns true if running inside Windows Subsystem for Linux
is_wsl() {
    [[ -n "${WSL_DISTRO_NAME:-}" || -r /proc/sys/fs/binfmt_misc/WSLInterop ]]
}

# get_os returns OS name of the platform that is running
get_os() {
    local os
    for os in osx linux; do
        if "is_${os}"; then
            print -r -- "$os"
        fi
    done
}

#!/bin/bash
# HSTR interactive history search configuration.

alias hh=hstr
export HSTR_CONFIG=hicolor
shopt -s histappend
export HISTCONTROL=ignorespace
export HISTFILESIZE=10000
export HISTSIZE=${HISTFILESIZE}

if [[ "${PROMPT_COMMAND:-}" != *"history -a; history -n"* ]]; then
    export PROMPT_COMMAND="history -a; history -n${PROMPT_COMMAND:+; ${PROMPT_COMMAND}}"
fi

hstrnotiocsti() {
    { READLINE_LINE="$( { </dev/tty hstr "${READLINE_LINE}"; } 2>&1 1>&3 3>&- )"; } 3>&1
    READLINE_POINT=${#READLINE_LINE}
}

if [[ $- == *i* ]]; then
    bind -x '"\C-r": "hstrnotiocsti"'
fi
export HSTR_TIOCSTI=n

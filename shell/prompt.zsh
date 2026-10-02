autoload -Uz vcs_info
precmd() {
  vcs_info
}
zstyle ':vcs_info:git:*' formats ' %F{240}%b%f'
setopt PROMPT_SUBST
PROMPT='%F{240}%D{%H:%M}%f %(!.%F{red}.%F{blue})%(4~|.../%3~|%~)%f${vcs_info_msg_0_} %(?.%#.%F{red}[%?]%f%#) '

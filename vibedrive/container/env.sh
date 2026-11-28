# vibedrive environment inside the container. Sourced by the menu and by ~/.bashrc.
export PATH="$HOME/.local/bin:$HOME/.local/share/mise/shims:$HOME/.cargo/bin:$HOME/go/bin:$PATH"
export NPM_CONFIG_PREFIX="$HOME/.local"
export VIBEDRIVE=1
[[ -n ${PS1:-} ]] && PS1='\[\e[36m\]vibedrive\[\e[0m\]:\[\e[1m\]\w\[\e[0m\]\$ '

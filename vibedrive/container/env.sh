# vibedrive environment inside the container. Sourced by the menu and by ~/.bashrc.
export PATH="/opt/vibedrive/container/bin:$HOME/.local/bin:$HOME/.local/share/mise/shims:$HOME/.cargo/bin:$HOME/go/bin:$PATH"
export NPM_CONFIG_PREFIX="$HOME/.local"
export VIBEDRIVE=1
export BROWSER=/opt/vibedrive/container/bin/xdg-open   # web links → printed in the terminal, Ctrl+click opens the PC browser
[[ -n ${PS1:-} ]] && PS1='\[\e[36m\]vibedrive\[\e[0m\]:\[\e[1m\]\w\[\e[0m\]\$ '

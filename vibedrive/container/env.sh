# vibedrive environment inside the container. Sourced by the menu and by ~/.bashrc.
export PATH="/opt/vibedrive/container/bin:$HOME/.local/bin:$HOME/.local/share/mise/shims:$HOME/.cargo/bin:$HOME/go/bin:$PATH"
export NPM_CONFIG_PREFIX="$HOME/.local"
export VIBEDRIVE=1
# The menu updates the CLIs daily (with --allow-scripts and a rollback snapshot). Their own self-updaters run a
# plain `npm install -g`, which npm ≥ 11 installs without install scripts → a CLI that needs them is left broken.
export DISABLE_AUTOUPDATER=1             # Claude Code
export OPENCODE_DISABLE_AUTOUPDATE=1     # OpenCode
# Window title: keep the project name (set by the menu / the prompt below) instead of each CLI's own title.
export CLAUDE_CODE_DISABLE_TERMINAL_TITLE=1
export BROWSER=/opt/vibedrive/container/bin/xdg-open   # web links → printed in the terminal, Ctrl+click opens the PC browser
[[ -n ${PS1:-} ]] && PROMPT_COMMAND=('printf "\e]0;%s — vibedrive\a" "${PWD##*/}"')
[[ -n ${PS1:-} ]] && PS1='\[\e[36m\]vibedrive\[\e[0m\]:\[\e[1m\]\w\[\e[0m\]\$ '

# vibedrive — shared helpers for host-side scripts (sourced, not executed).
# Language: Italian if the system locale is Italian, English otherwise.
# Override with VIBEDRIVE_LANG=it|en.

case "${VIBEDRIVE_LANG:-${LC_ALL:-${LC_MESSAGES:-${LANG:-en}}}}" in
  it*) VD_LANG=it ;;
  *)   VD_LANG=en ;;
esac

# m "testo italiano" "english text"  → prints the one for the current language
m() { if [[ $VD_LANG == it ]]; then printf '%s' "$1"; else printf '%s' "$2"; fi; }

if [[ -t 1 ]]; then
  B=$'\e[1m'; G=$'\e[32m'; R=$'\e[31m'; Y=$'\e[33m'; D=$'\e[2m'; C=$'\e[36m'; N=$'\e[0m'
else
  B=; G=; R=; Y=; D=; C=; N=
fi

FAILS=0; WARNS=0
ok()    { printf '  %s✅ %s%s\n' "$G" "$*" "$N"; }
ko()    { printf '  %s❌ %s%s\n' "$R" "$*" "$N"; FAILS=$((FAILS+1)); }
warn()  { printf '  %s⚠️  %s%s\n' "$Y" "$*" "$N"; WARNS=$((WARNS+1)); }
info()  { printf '  %s%s%s\n' "$D" "$*" "$N"; }
hint()  { printf '     → %s\n' "$*"; }
title() { printf '\n%s%s%s\n' "$B" "$*" "$N"; }
die()   { printf '\n%s✖ %b%s\n' "$R" "$*" "$N" >&2; exit 1; }

# ask "question" [Y|N default] → 0 if yes. ASSUME_YES=1 answers yes.
ask() {
  local def=${2:-Y} r yn
  [[ ${ASSUME_YES:-0} == 1 ]] && return 0
  if [[ ! -t 0 ]]; then [[ $def == Y ]]; return; fi
  if [[ $def == Y ]]; then yn=$(m "[S/n]" "[Y/n]"); else yn=$(m "[s/N]" "[y/N]"); fi
  read -rp "  $1 $yn " r
  if [[ -z $r ]]; then [[ $def == Y ]]; else [[ $r =~ ^[sSyY] ]]; fi
}

# version_ge A B → A >= B
version_ge() { [[ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -1)" == "$2" ]]; }

# Log everything to a file (without colour codes) while still printing to the terminal.
start_log() {  # start_log /path/to/file.log
  VD_LOG=$1
  mkdir -p "$(dirname "$VD_LOG")"
  exec > >(tee >(sed -u 's/\x1b\[[0-9;]*m//g' >> "$VD_LOG")) 2>&1
}

# open_terminal command... → re-run a command inside a new terminal window (never returns)
open_terminal() {
  local t pref=auto
  case "${XDG_CURRENT_DESKTOP:-}" in *KDE*) pref=konsole ;; *GNOME*) pref=kgx ;; esac
  for t in $pref konsole kgx gnome-terminal ptyxis kitty alacritty foot wezterm xfce4-terminal xterm; do
    command -v "$t" >/dev/null 2>&1 || continue
    case $t in
      konsole|alacritty|xterm) exec "$t" -e "$@" ;;
      kgx|gnome-terminal|ptyxis) exec "$t" -- "$@" ;;
      kitty|foot) exec "$t" "$@" ;;
      wezterm) exec wezterm start -- "$@" ;;
      xfce4-terminal) exec xfce4-terminal -x "$@" ;;
    esac
  done
  notify-send -a vibedrive vibedrive "$(m "Non trovo nessun terminale installato." "No terminal emulator found.")" 2>/dev/null
  exit 1
}

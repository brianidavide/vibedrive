#!/usr/bin/env bash
# vibedrive menu — runs INSIDE the container. First-run wizard, AI CLI + project menu, maintenance.
# Exit codes understood by the launcher on the host: 20 = roll back the image, 21 = remove vibedrive from this PC.
set -uo pipefail

VD=/opt/vibedrive
. "$VD/container/env.sh"
case "${VIBEDRIVE_LANG:-${LANG:-en}}" in it*) VD_LANG=it ;; *) VD_LANG=en ;; esac
m() { if [[ $VD_LANG == it ]]; then printf '%s' "$1"; else printf '%s' "$2"; fi; }

STATE="$HOME/.local/state/vibedrive"; mkdir -p "$STATE/snapshots" "$HOME/.local/bin"
SELECTED="$STATE/selected"          # ids chosen by the user, one per line
UPDATE_LOG="$STATE/update.log"
CHANGES="$STATE/last-changes"
UPDATE_PID=""

# ~/.bashrc on the disk: make interactive shells get the vibedrive environment too
grep -qs 'vibedrive/container/env.sh' "$HOME/.bashrc" || echo '[ -f /opt/vibedrive/container/env.sh ] && . /opt/vibedrive/container/env.sh' >> "$HOME/.bashrc"

# ── catalog ──
declare -A KIND NAME PKG CMD LOGIN DESC; IDS=()
while IFS=$'\t' read -r id kind name pkg cmd login dit den; do
  [[ -z $id || $id == \#* ]] && continue
  IDS+=("$id"); KIND[$id]=$kind; NAME[$id]=$name; PKG[$id]=$pkg; CMD[$id]=$cmd; LOGIN[$id]=$login
  DESC[$id]=$(m "$dit" "$den")
done < "$VD/container/catalog.tsv"

selected_ids() { [[ -f $SELECTED ]] && grep -v '^\s*$' "$SELECTED"; }
installed() { command -v "${CMD[$1]}" >/dev/null 2>&1; }
pkg_version() { npm ls -g --depth=0 --json 2>/dev/null | jq -r --arg p "$1" '.dependencies[$p].version // empty'; }

header() {
  clear
  gum style --border rounded --border-foreground 6 --padding "0 2" \
    "$(gum style --bold '▶ vibedrive')  $(m "dentro il container" "inside the container")" \
    "$(m "progetti" "projects"): /workspace$( [[ -d /data ]] && echo " · $(m "dati" "data"): /data")"
}

# ── install / remove ──
install_ids() {  # install_ids id...
  local pk=() id
  for id in "$@"; do pk+=("${PKG[$id]}@latest"); done
  (( ${#pk[@]} )) || return 0
  echo; gum style --bold "$(m "Installo" "Installing"): $(for id in "$@"; do printf '%s ' "${NAME[$id]}"; done)"
  npm install -g --no-fund --no-audit "${pk[@]}"
}

choose_ids() {  # interactive multi-select; prints chosen ids
  local opts=() pre=() id line
  for id in "${IDS[@]}"; do
    line="${NAME[$id]} — ${DESC[$id]}$( [[ ${KIND[$id]} == tool ]] && m " [strumento]" " [tool]")"
    opts+=("$line")
    if [[ -f $SELECTED ]]; then grep -qx "$id" "$SELECTED" && pre+=("$line")
    else [[ $id == claude || $id == codex ]] && pre+=("$line"); fi
  done
  local IFS=$'\n'
  local picked; picked=$(gum choose --no-limit --height 15 \
    --header "$(m "Cosa vuoi sul disco? (spazio = seleziona, invio = conferma)" "What do you want on the disk? (space = select, enter = confirm)")" \
    --selected="$(IFS=,; echo "${pre[*]}")" "${opts[@]}") || return 1
  for id in "${IDS[@]}"; do grep -qF "${NAME[$id]} — " <<<"$picked" && echo "$id"; done
}

do_logins() {  # do_logins id...
  local id
  for id in "$@"; do
    installed "$id" || continue
    if gum confirm "$(m "Fare adesso il login per ${NAME[$id]}?" "Log in to ${NAME[$id]} now?")"; then
      echo; gum style --faint "$(m "Comando" "Command"): ${LOGIN[$id]}   ($(m "per uscire, quando hai finito: Ctrl+C o /exit" "to leave when done: Ctrl+C or /exit"))"
      (cd /workspace && eval "${LOGIN[$id]}")
    fi
  done
}

setup_git_and_github() {
  if ! gh auth status >/dev/null 2>&1; then
    if gum confirm "$(m "GitHub: fare il login adesso? (serve per clonare e pubblicare i progetti)" "GitHub: log in now? (needed to clone and push projects)")"; then
      gh auth login --hostname github.com --git-protocol https --web
    fi
  fi
  gh auth status >/dev/null 2>&1 && gh auth setup-git >/dev/null 2>&1
  if [[ -z $(git config --global user.name) ]]; then
    local def_name="" def_mail="" u
    if u=$(gh api user --jq '"\(.id) \(.login) \(.name // "")"' 2>/dev/null); then
      read -r uid login rest <<<"$u"; def_name=${rest:-$login}; def_mail="$uid+$login@users.noreply.github.com"
    fi
    echo; gum style --bold "$(m "Nome ed email per i commit git" "Name and email for git commits")"
    local name mail
    name=$(gum input --value "$def_name" --placeholder "$(m "Nome Cognome" "Full name")") || return
    mail=$(gum input --value "$def_mail" --placeholder "email") || return
    [[ -n $name ]] && git config --global user.name "$name"
    [[ -n $mail ]] && git config --global user.email "$mail"
    git config --global init.defaultBranch main
  fi
}

first_run() {
  header
  gum style --bold "$(m "Benvenuto! Primo avvio: scegliamo cosa installare sul disco." "Welcome! First start: let's choose what to install on the disk.")"
  gum style --faint "$(m "Tutto finisce in home/ sul disco cifrato: programmi, login e memorie viaggiano con te." "Everything goes to home/ on the encrypted disk: programs, logins and memories travel with you.")"
  echo
  local ids; ids=$(choose_ids) || ids=""
  printf '%s\n' $ids > "$SELECTED"
  # shellcheck disable=SC2086
  install_ids $ids
  date +%F > "$STATE/last-update"
  setup_git_and_github
  # shellcheck disable=SC2086
  do_logins $ids
}

# ── daily update with snapshot (for rollback) ──
start_daily_update() {
  [[ $(cat "$STATE/last-update" 2>/dev/null) == "$(date +%F)" ]] && return
  local ids; ids=$(selected_ids) || return
  [[ -n $ids ]] || return
  (
    snap="$STATE/snapshots/$(date +%F-%H%M%S).json"
    npm ls -g --depth=0 --json > "$snap" 2>/dev/null
    pk=(); for id in $ids; do pk+=("${PKG[$id]}@latest"); done
    if npm install -g --no-fund --no-audit "${pk[@]}" > "$UPDATE_LOG" 2>&1; then
      : > "$CHANGES"
      for id in $ids; do
        old=$(jq -r --arg p "${PKG[$id]}" '.dependencies[$p].version // empty' "$snap"); new=$(pkg_version "${PKG[$id]}")
        [[ -n $new && $old != "$new" ]] && echo "${NAME[$id]} ${old:-—} → $new" >> "$CHANGES"
      done
      date +%F > "$STATE/last-update"
      ls -1t "$STATE/snapshots"/*.json 2>/dev/null | tail -n +11 | xargs -r rm -f   # keep 10 snapshots
    else
      echo "FAILED $(date +%F)" > "$CHANGES"
    fi
  ) &
  UPDATE_PID=$!
}

finish_update() {
  [[ -n $UPDATE_PID ]] && kill -0 "$UPDATE_PID" 2>/dev/null || return 0
  gum spin --title "$(m "Finisco l'aggiornamento delle CLI prima di chiudere…" "Finishing the CLI update before closing…")" -- \
    bash -c "while kill -0 $UPDATE_PID 2>/dev/null; do sleep 0.5; done"
}

show_changes() {
  [[ -s $CHANGES ]] || return
  if grep -q '^FAILED' "$CHANGES"; then
    gum style --foreground 3 "⚠️  $(m "L'ultimo aggiornamento delle CLI non è riuscito: restano le versioni precedenti. Dettagli:" "The last CLI update failed: previous versions are kept. Details:") $UPDATE_LOG"
  else
    gum style --foreground 2 "$(m "Aggiornate:" "Updated:") $(paste -sd ',' "$CHANGES" | sed 's/,/, /g')"
  fi
  : > "$CHANGES"; echo
}

rollback_clis() {
  local snaps; mapfile -t snaps < <(ls -1t "$STATE/snapshots"/*.json 2>/dev/null)
  (( ${#snaps[@]} )) || { gum style "$(m "Nessuna versione precedente salvata." "No previous versions saved.")"; sleep 2; return; }
  local labels=() s; for s in "${snaps[@]}"; do labels+=("$(basename "$s" .json)"); done
  local pick; pick=$(gum choose --header "$(m "Tornare alle versioni di quale momento?" "Go back to the versions from when?")" "${labels[@]}") || return
  local snap="$STATE/snapshots/$pick.json" pk=() id v
  for id in $(selected_ids); do
    v=$(jq -r --arg p "${PKG[$id]}" '.dependencies[$p].version // empty' "$snap")
    [[ -n $v ]] && pk+=("${PKG[$id]}@$v")
  done
  (( ${#pk[@]} )) && npm install -g --no-fund --no-audit "${pk[@]}"
  date +%F > "$STATE/last-update"   # don't re-update today
  gum style "$(m "Fatto. Domani l'aggiornamento automatico riprenderà normalmente." "Done. Tomorrow the automatic update resumes normally.")"; sleep 2
}

status_screen() {
  header
  gum style --bold "$(m "CLI e strumenti" "CLIs and tools")"
  local id; for id in $(selected_ids); do printf '  %-14s %s\n' "${NAME[$id]}" "$(pkg_version "${PKG[$id]}" || true)"; done
  printf '  %-14s %s\n' "gh" "$(gh --version 2>/dev/null | head -1 | awk '{print $3}')"
  echo; gum style --bold "Hardware"
  local r; r=$(glxinfo -B 2>/dev/null | sed -n 's/^OpenGL renderer string: //p')
  printf '  %-14s %s\n' "GPU" "${r:-$(m "non disponibile" "not available")}"
  printf '  %-14s %s\n' "Audio" "$(pactl info 2>/dev/null | sed -n 's/^Server Name: //p' | head -1 || true)"
  printf '  %-14s %s\n' "$(m "Schermo" "Display")" "${WAYLAND_DISPLAY:+Wayland }${DISPLAY:+X11 $DISPLAY}"
  printf '  %-14s %s\n' "$(m "Disco" "Disk")" "$(df -h --output=avail /workspace | tail -1 | xargs) $(m "liberi" "free")"
  echo; gum input --placeholder "$(m "Invio per tornare" "Enter to go back")" >/dev/null
}

maintenance() {
  while true; do
    header
    local c; c=$(gum choose --header "⚙ $(m "Manutenzione" "Maintenance")" \
      "$(m "Aggiorna ora le CLI" "Update the CLIs now")" \
      "$(m "Installa / rimuovi CLI e strumenti" "Install / remove CLIs and tools")" \
      "$(m "Fai un login" "Log in to something")" \
      "$(m "Torna alle versioni precedenti delle CLI" "Roll back the CLIs")" \
      "$(m "Stato: versioni, hardware, spazio" "Status: versions, hardware, space")" \
      "$(m "Torna all'immagine precedente (riavvia)" "Roll back the image (restarts)")" \
      "$(m "Rimuovi vibedrive da questo PC" "Remove vibedrive from this PC")" \
      "← $(m "Indietro" "Back")") || return
    case $c in
      "$(m "Aggiorna ora le CLI" "Update the CLIs now")") rm -f "$STATE/last-update"; start_daily_update; finish_update; show_changes; sleep 2 ;;
      "$(m "Installa / rimuovi CLI e strumenti" "Install / remove CLIs and tools")")
        local new old id; new=$(choose_ids) || continue; old=$(selected_ids)
        local add=() rem=()
        for id in $new; do grep -qx "$id" <<<"$old" || add+=("$id"); done
        for id in $old; do grep -qx "$id" <<<"$new" || rem+=("$id"); done
        for id in "${rem[@]}"; do npm uninstall -g "${PKG[$id]}"; done
        install_ids "${add[@]}"
        printf '%s\n' $new > "$SELECTED"
        (( ${#add[@]} )) && do_logins "${add[@]}" ;;
      "$(m "Fai un login" "Log in to something")")
        local opts=("GitHub (gh)"); for id in $(selected_ids); do opts+=("${NAME[$id]}"); done
        local p; p=$(gum choose "${opts[@]}") || continue
        if [[ $p == "GitHub (gh)" ]]; then gh auth login --hostname github.com --git-protocol https --web; gh auth setup-git
        else for id in $(selected_ids); do [[ ${NAME[$id]} == "$p" ]] && (cd /workspace && eval "${LOGIN[$id]}"); done; fi ;;
      "$(m "Torna alle versioni precedenti delle CLI" "Roll back the CLIs")") rollback_clis ;;
      "$(m "Stato: versioni, hardware, spazio" "Status: versions, hardware, space")") status_screen ;;
      "$(m "Torna all'immagine precedente (riavvia)" "Roll back the image (restarts)")")
        gum confirm "$(m "Chiudo vibedrive e torno all'immagine precedente?" "Close vibedrive and roll back the image?")" && { finish_update; exit 20; } ;;
      "$(m "Rimuovi vibedrive da questo PC" "Remove vibedrive from this PC")")
        gum confirm "$(m "Tolgo immagine, icona e avviso da questo PC? Il disco non viene toccato." "Remove image, icon and notification from this PC? The disk is not touched.")" && { finish_update; exit 21; } ;;
      *) return ;;
    esac
  done
}

# ── projects ──
pick_project() {  # prints the chosen directory
  local NEW CLONE dirs=() d
  NEW="＋ $(m "Nuovo progetto…" "New project…")"; CLONE="⬇ $(m "Clona da GitHub…" "Clone from GitHub…")"
  while IFS= read -r d; do dirs+=("$(basename "$d")"); done < <(find /workspace -mindepth 1 -maxdepth 1 -type d -not -name '.*' -printf '%T@ %p\n' 2>/dev/null | sort -rn | cut -d' ' -f2-)
  local p; p=$(gum filter --height 15 --placeholder "$(m "Scegli il progetto (scrivi per cercare)" "Pick the project (type to search)")" \
    "${dirs[@]}" "$NEW" "$CLONE" "/workspace") || return 1
  case $p in
    "$NEW")
      local n; n=$(gum input --placeholder "$(m "nome-del-progetto" "project-name")") || return 1
      [[ -n $n ]] || return 1
      mkdir -p "/workspace/$n" && git -C "/workspace/$n" init -q && echo "/workspace/$n" ;;
    "$CLONE")
      local r
      if gh auth status >/dev/null 2>&1; then
        r=$(gh repo list --limit 300 --json nameWithOwner -q '.[].nameWithOwner' | gum filter --placeholder "$(m "repository (o incolla un URL)" "repository (or paste a URL)")") || return 1
      else
        r=$(gum input --placeholder "https://github.com/…") || return 1
      fi
      [[ -n $r ]] || return 1
      local dest="/workspace/$(basename "${r%.git}")"
      if [[ -d $dest ]]; then echo "$dest"; return; fi
      if [[ $r == */*://* || $r == http* || $r == git@* ]]; then git clone "$r" "$dest" >&2; else gh repo clone "$r" "$dest" >&2; fi
      [[ -d $dest ]] && echo "$dest" ;;
    /workspace) echo /workspace ;;
    *) echo "/workspace/$p" ;;
  esac
}

# ── main ──
[[ -f $SELECTED ]] || first_run
start_daily_update
trap 'finish_update' EXIT

while true; do
  header
  show_changes
  opts=(); for id in $(selected_ids); do [[ ${KIND[$id]} == ai ]] && installed "$id" && opts+=("${NAME[$id]}"); done
  SHELL_L="Shell"; MAINT_L="⚙ $(m "Manutenzione" "Maintenance")"; EXIT_L="✕ $(m "Esci" "Exit")"
  choice=$(gum choose --height 15 --header "$(m "Con cosa vuoi lavorare?" "What do you want to work with?")" \
    "${opts[@]}" "$SHELL_L" "$MAINT_L" "$EXIT_L") || choice=$EXIT_L
  case $choice in
    "$EXIT_L") break ;;
    "$MAINT_L") maintenance; continue ;;
  esac
  dir=$(pick_project) || continue
  [[ -d $dir ]] || continue
  clear
  if [[ $choice == "$SHELL_L" ]]; then
    gum style --faint "$(m "Shell in $dir — scrivi 'exit' per tornare al menu" "Shell in $dir — type 'exit' to go back to the menu")"
    (cd "$dir" && bash -i)
  else
    for id in "${IDS[@]}"; do
      if [[ ${NAME[$id]} == "$choice" ]]; then (cd "$dir" && "${CMD[$id]}"); break; fi
    done
  fi
done
finish_update
exit 0

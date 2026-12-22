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
LAST_TOOL="$STATE/last-tool"        # what was opened last (Reasonance, a CLI or the terminal): first in the menu next time
UPDATE_PID=""
RS_UPDATE="$VD/container/reasonance-update.sh"   # keeps Reasonance on the disk at the latest release (see the script)
RS_BIN="$HOME/.local/bin/reasonance"; RS_DIR="$STATE/reasonance"
RS_PID=""
CUR=""                              # project of this session (from the launcher, or picked in the menu)
[[ -n ${VIBEDRIVE_PROJECT:-} && -d ${VIBEDRIVE_PROJECT} ]] && CUR=$VIBEDRIVE_PROJECT

# ~/.bashrc on the disk: make interactive shells get the vibedrive environment too
grep -qs 'vibedrive/container/env.sh' "$HOME/.bashrc" || echo '[ -f /opt/vibedrive/container/env.sh ] && . /opt/vibedrive/container/env.sh' >> "$HOME/.bashrc"

# ── catalog ──
CATALOG="$VD/container/catalog.tsv"
load_catalog() {
  unset KIND NAME PKG CMD LOGIN DESC FLAGS
  declare -gA KIND NAME PKG CMD LOGIN DESC FLAGS; IDS=(); ALLOW=()
  local id kind name pkg cmd login dit den scripts flags
  while IFS=$'\t' read -r id kind name pkg cmd login dit den scripts flags; do
    [[ -z $id || $id == \#* ]] && continue
    IDS+=("$id"); KIND[$id]=$kind; NAME[$id]=$name; PKG[$id]=$pkg; CMD[$id]=$cmd; LOGIN[$id]=$login
    [[ -n $flags && $flags != - ]] && FLAGS[$id]=$flags || FLAGS[$id]=""
    DESC[$id]=$(m "$dit" "$den")
    [[ -n $scripts && $scripts != - ]] && ALLOW+=("--allow-scripts=$scripts")
  done < "$CATALOG"
}
load_catalog

# The launcher can update the scripts on the disk while menus are open in other windows. A menu reads them
# only when it starts, so without this an old window would keep showing the old list of CLIs.
# The launcher replaces files (rm + cp), so inode or mtime changes when one is updated.
fingerprint() { stat -c '%i %Y %s' "$@" 2>/dev/null; }
MENU_FP=$(fingerprint "$VD/container/menu.sh" "$VD/container/env.sh" "$VD/lib/common.sh")
CATALOG_FP=$(fingerprint "$CATALOG")
refresh_if_updated() {  # new menu → restart this menu on it (same project, same process); new catalog only → reload it
  if [[ $(fingerprint "$VD/container/menu.sh" "$VD/container/env.sh" "$VD/lib/common.sh") != "$MENU_FP" ]]; then
    finish_update   # let a CLI update in progress finish, or the restarted menu could start a second one
    trap - EXIT
    header; gum style --foreground 2 "$(m "vibedrive è stato aggiornato: riapro il menu con la versione nuova." "vibedrive was updated: reopening the menu on the new version.")"; sleep 1
    VIBEDRIVE_PROJECT=$CUR VIBEDRIVE_CLI="" exec bash "$VD/container/menu.sh"
  fi
  if [[ $(fingerprint "$CATALOG") != "$CATALOG_FP" ]]; then
    load_catalog; CATALOG_FP=$(fingerprint "$CATALOG")
  fi
}
# npm ≥ 11 blocks install scripts unless allowed: many CLIs need them to fetch their native binary
npm_g() { npm install -g --no-fund --no-audit "${ALLOW[@]}" "$@"; }

selected_ids() { [[ -f $SELECTED ]] && grep -v '^\s*$' "$SELECTED"; }
installed() { command -v "${CMD[$1]}" >/dev/null 2>&1; }
pkg_version() { npm ls -g --depth=0 --json 2>/dev/null | jq -r --arg p "$1" '.dependencies[$p].version // empty'; }

header() {
  clear
  gum style --border rounded --border-foreground 6 --padding "0 2" \
    "$(gum style --bold '▶ vibedrive')  $(m "dentro il container" "inside the container")" \
    "$(m "progetti" "projects"): /workspace$( [[ -d /data ]] && echo " · $(m "dati" "data"): /data")" \
    ${CUR:+"$(gum style --foreground 2 "📁 $(m "progetto" "project"): ${CUR#/workspace/}")"}
}

# ── install / remove ──
install_ids() {  # install_ids id...
  local pk=() id
  for id in "$@"; do pk+=("${PKG[$id]}@latest"); done
  (( ${#pk[@]} )) || return 0
  echo; gum style --bold "$(m "Installo" "Installing"): $(for id in "$@"; do printf '%s ' "${NAME[$id]}"; done)"
  npm_g "${pk[@]}" || return 1
  local bad=()
  for id in "$@"; do timeout 30 "${CMD[$id]}" --version >/dev/null 2>&1 </dev/null || bad+=("${NAME[$id]}"); done
  if (( ${#bad[@]} )); then
    gum style --foreground 1 "$(m "Installati ma non partono" "Installed but not starting"): ${bad[*]}"; return 1
  fi
  gum style --foreground 2 "✓ $(m "Installati e funzionanti" "Installed and working")"
}

yesno() { gum confirm --no-show-help --affirmative "$(m "Sì" "Yes")" --negative "No" "$@"; }
col() { printf '%s%*s %s' "$1" $(( $2 - ${#1} )) '' "$3"; }   # col text width rest: aligned columns (counts characters, not bytes)
pause() { echo; read -rsp "  $(m "Premi Invio per continuare…" "Press Enter to continue…")"; echo; }

pick_from() {  # pick_from "question" id... → multi-select, prints the chosen ids (fails on Esc)
  local q=$1; shift
  local opts=() pre=() id label
  for id in "$@"; do
    label=$(col "${NAME[$id]}" 12 "${DESC[$id]}"); label=${label//,/ }; label=${label//|/ }
    opts+=("$label|$id")
    if [[ -f $SELECTED ]]; then grep -qx "$id" "$SELECTED" && pre+=("$label")
    else [[ $id == claude || $id == codex || $id == lumo ]] && pre+=("$label"); fi
  done
  # gum 2.x ignores SPACE in multi-select (it toggles with TAB or X), so the help names those keys
  gum choose --no-limit --no-show-help --height 15 --label-delimiter "|" \
    --header "$q"$'\n'"$(m "↑↓ muoviti · TAB (o X) seleziona/toglie · INVIO conferma" "↑↓ move · TAB (or X) select/unselect · ENTER confirm")" \
    --selected="$(IFS=,; echo "${pre[*]}")" "${opts[@]}"
}

choose_ids() {  # step 1: AI assistants, step 2: optional extra tools. Prints the chosen ids.
  local ai=() tools=() id chosen extra=""
  for id in "${IDS[@]}"; do if [[ ${KIND[$id]} == ai ]]; then ai+=("$id"); else tools+=("$id"); fi; done
  while true; do
    chosen=$(pick_from "$(m "Quali assistenti AI vuoi sul disco? Quelli con ✓ verranno installati." "Which AI assistants do you want on the disk? The ones with ✓ will be installed.")" "${ai[@]}") || chosen=""
    [[ -n $chosen ]] && break
    gum confirm --no-show-help --affirmative "$(m "Torna alla scelta" "Back to the list")" --negative "$(m "Va bene così" "That's fine")" \
      "$(m "Non hai scelto nessun assistente AI: senza, vibedrive è solo un terminale." "You picked no AI assistant: without one, vibedrive is just a terminal.")" || break
  done
  # Step 2 is optional and not about AI: ask first (default No) instead of opening a list that looks like a request
  # to install something. If an extra tool is already installed, show the list straight away, so it can be removed.
  if (( ${#tools[@]} )); then
    local names="" have=""
    for id in "${tools[@]}"; do
      names+="${names:+ · }${NAME[$id]} (${DESC[$id]%% ·*})"
      grep -qxs "$id" "$SELECTED" && have=1
    done
    if [[ -n $have ]] || gum confirm --no-show-help --default=false \
        --affirmative "$(m "Sì, fammeli scegliere" "Yes, let me choose")" --negative "$(m "No, ho finito" "No, I'm done")" \
        "$(m "Assistenti AI scelti. Vuoi anche uno strumento extra? Sono facoltativi e non sono assistenti AI:" "AI assistants chosen. Do you also want an extra tool? They are optional and not AI assistants:")"$'\n'"$names"$'\n'"$(m "Se non sai cosa sono, rispondi No." "If you don't know what they are, answer No.")"; then
      extra=$(pick_from "$(m "Strumenti extra, facoltativi (non sono assistenti AI). Per non installarne nessuno, togli la ✓ e premi INVIO." "Optional extra tools (not AI assistants). To install none, remove the ✓ and press ENTER.")" "${tools[@]}") || extra=""
    fi
  fi
  printf '%s\n' $chosen $extra
}

change_selection() {  # re-run the choice, install what's new, remove what's gone
  local new old id add=() rem=()
  refresh_if_updated
  new=$(choose_ids); old=$(selected_ids)
  for id in $new; do grep -qx "$id" <<<"$old" || add+=("$id"); done
  for id in $old; do grep -qx "$id" <<<"$new" || rem+=("$id"); done
  for id in "${rem[@]}"; do npm uninstall -g "${PKG[$id]}"; done
  install_ids "${add[@]}" || { install_failed; return; }
  printf '%s\n' $new > "$SELECTED"
  (( ${#add[@]} )) && do_logins "${add[@]}"
}

install_failed() {
  echo; gum style --foreground 1 "$(m "L'installazione non è riuscita (vedi sopra; spesso è la connessione). Riprova da ⚙ Manutenzione → Installa / rimuovi." "Installation failed (see above; often it's the connection). Try again from ⚙ Maintenance → Install / remove.")"
  pause
}

do_logins() {  # do_logins id...
  local id
  for id in "$@"; do
    installed "$id" || continue
    echo
    if yesno "$(m "Collegare adesso ${NAME[$id]} al tuo account? (si fa una volta sola: il login resta sul disco)" "Connect ${NAME[$id]} to your account now? (only once: the login stays on the disk)")"; then
      echo; gum style --faint "$(m "Segui le istruzioni a schermo (spesso si apre il browser). Quando hai finito esci con /exit o Ctrl+C e torni qui." "Follow the instructions on screen (often a browser opens). When done, leave with /exit or Ctrl+C to come back here.")"
      (cd /workspace && eval "${LOGIN[$id]}")
      training_reminder "$id"
    fi
  done
}

setup_git_and_github() {
  if ! gh auth status >/dev/null 2>&1; then
    echo
    if yesno "$(m "Collegare GitHub? Serve per scaricare e salvare online i tuoi progetti. Se non hai un account GitHub, rispondi No." "Connect GitHub? It's used to download and save your projects online. If you have no GitHub account, answer No.")"; then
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
  gum style --bold "$(m "Benvenuto! È il primo avvio di questo disco." "Welcome! This is the first start of this disk.")"
  echo
  gum style "$(m "Ora scegli quali assistenti AI per programmare vuoi usare (Claude Code, Codex…).
Sono programmi che lavorano nel terminale: tu scrivi cosa vuoi, loro leggono
e modificano il codice del tuo progetto." "Now choose which AI coding assistants you want to use (Claude Code, Codex…).
They are programs that work in the terminal: you say what you want, they read
and change your project's code.")"
  echo
  gum style "$(m "• Ognuno è di un'azienda diversa e chiede il suo account o abbonamento:
  scegli quelli che hai già o che vuoi provare. Nel dubbio, uno basta.
• Vengono installati sul disco cifrato, insieme ai login e alle loro memorie:
  li ritrovi uguali su ogni PC.
• Puoi aggiungerne o toglierne quando vuoi da ⚙ Manutenzione." "• Each one belongs to a different company and needs its own account or plan:
  pick the ones you already have or want to try. If unsure, one is enough.
• They are installed on the encrypted disk, with their logins and memories:
  you find them the same on every PC.
• You can add or remove them any time from ⚙ Maintenance.")"
  pause
  header
  local ids; ids=$(choose_ids)
  printf '%s\n' $ids > "$SELECTED"
  # shellcheck disable=SC2086
  install_ids $ids || install_failed
  date +%F > "$STATE/last-update"
  setup_git_and_github
  # shellcheck disable=SC2086
  do_logins $ids
}

# ── ad blocking: list of ad/tracker domains (from the image) copied into /etc/hosts. On by default. ──
ADLIST=/usr/share/vibedrive/adblock.hosts
adblock_wanted() { [[ $(cat "$STATE/adblock" 2>/dev/null) != off ]]; }
adblock_active() { grep -q '^# vibedrive-adblock-start' /etc/hosts 2>/dev/null; }
adblock_apply() {  # make /etc/hosts match the setting (cp keeps the file podman bind-mounts; sed -i or mv would not)
  [[ -f $ADLIST ]] || return 0
  if adblock_wanted; then adblock_active && return 0; else adblock_active || return 0; fi
  local tmp; tmp=$(mktemp)
  sed '/^# vibedrive-adblock-start/,/^# vibedrive-adblock-end/d' /etc/hosts > "$tmp"
  adblock_wanted && { echo '# vibedrive-adblock-start'; cat "$ADLIST"; echo '# vibedrive-adblock-end'; } >> "$tmp"
  sudo cp "$tmp" /etc/hosts; rm -f "$tmp"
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
    if npm_g "${pk[@]}" > "$UPDATE_LOG" 2>&1; then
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
  local rs="$RS_DIR/changes"
  [[ -s $CHANGES || -s $rs ]] || return
  if grep -q '^FAILED' "$CHANGES" 2>/dev/null; then
    gum style --foreground 3 "⚠️  $(m "L'ultimo aggiornamento delle CLI non è riuscito: restano le versioni precedenti. Dettagli:" "The last CLI update failed: previous versions are kept. Details:") $UPDATE_LOG"
  elif [[ -s $CHANGES ]]; then
    gum style --foreground 2 "$(m "Aggiornate:" "Updated:") $(paste -sd ',' "$CHANGES" | sed 's/,/, /g')"
  fi
  [[ -f $CHANGES ]] && : > "$CHANGES"
  if [[ -s $rs ]]; then
    local code ver libs; read -r _ code ver libs < "$rs"
    case $(head -c 6 "$rs") in
      FAILED)
        case $code in
          signature) gum style --foreground 3 "⚠️  $(m "Reasonance $ver scaricato ma la firma non torna: non l'ho installato, resta la versione di prima." "Reasonance $ver downloaded but its signature does not match: not installed, the previous version stays.")" ;;
          libraries) gum style --foreground 3 "⚠️  $(m "Reasonance $ver ha bisogno di librerie che l'immagine non ha ancora ($libs): resta la versione di prima finché arriva l'immagine nuova." "Reasonance $ver needs libraries the image does not have yet ($libs): the previous version stays until the new image arrives.")" ;;
          *) gum style --foreground 3 "⚠️  $(m "Aggiornamento di Reasonance non riuscito, resta la versione di prima. Dettagli:" "Reasonance update failed, the previous version stays. Details:") $RS_DIR/update.log" ;;
        esac ;;
      *) gum style --foreground 2 "$(m "Aggiornato:" "Updated:") $(<"$rs")" ;;
    esac
    : > "$rs"
  fi
  echo
}

# Reasonance on the disk: updated at every start of the menu, in the background (only once it is on the disk:
# it gets there the first time it is opened, so whoever never opens it downloads nothing).
start_reasonance_update() {
  [[ -x $RS_BIN ]] || return 0
  bash "$RS_UPDATE" >/dev/null 2>&1 &
  RS_PID=$!
}

rollback_reasonance() {
  local prev="$RS_DIR/reasonance.prev" cv pv
  [[ -x $prev && -x $RS_BIN ]] || { gum style "$(m "Nessuna versione precedente di Reasonance salvata." "No previous Reasonance version saved.")"; sleep 2; return; }
  cv=$(cat "$RS_DIR/version" 2>/dev/null); pv=$(cat "$RS_DIR/version.prev" 2>/dev/null)
  yesno "$(m "Torno da Reasonance ${cv:-?} a ${pv:-?}? Le finestre di Reasonance già aperte restano come sono." "Go back from Reasonance ${cv:-?} to ${pv:-?}? Reasonance windows already open stay as they are.")" || return
  (  # under the updater's lock, so an update in another window can't run in the middle
    flock -w 900 9 || exit 1
    ln -f "$RS_BIN" "$RS_DIR/swap" && mv -f "$prev" "$RS_BIN" && mv -f "$RS_DIR/swap" "$prev" || exit 1
    printf '%s\n' "$pv" > "$RS_DIR/version"; printf '%s\n' "$cv" > "$RS_DIR/version.prev"
    date +%F > "$RS_DIR/hold"   # don't re-update today
  ) 9>"$RS_DIR/lock" || { gum style --foreground 1 "$(m "Non ci sono riuscito: resta la versione attuale." "That didn't work: the current version stays.")"; sleep 2; return; }
  gum style "$(m "Fatto. Domani l'aggiornamento automatico riprenderà normalmente." "Done. Tomorrow the automatic update resumes normally.")"; sleep 2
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
  (( ${#pk[@]} )) && npm_g "${pk[@]}"
  date +%F > "$STATE/last-update"   # don't re-update today
  gum style "$(m "Fatto. Domani l'aggiornamento automatico riprenderà normalmente." "Done. Tomorrow the automatic update resumes normally.")"; sleep 2
}

status_screen() {
  header
  gum style --bold "$(m "CLI e strumenti" "CLIs and tools")"
  local id; for id in $(selected_ids); do printf '  %-14s %s\n' "${NAME[$id]}" "$(pkg_version "${PKG[$id]}" || true)"; done
  printf '  %-14s %s\n' "gh" "$(gh --version 2>/dev/null | head -1 | awk '{print $3}')"
  if [[ -x $RS_BIN ]]; then printf '  %-14s %s\n' "Reasonance" "$(cat "$RS_DIR/version" 2>/dev/null) ($(m "sul disco" "on the disk"))"
  elif has_reasonance; then printf '  %-14s %s\n' "Reasonance" "$(pacman -Q reasonance-bin 2>/dev/null | awk '{print $2}' | sed 's/^[0-9]*://; s/-[0-9]*$//') ($(m "dell'immagine" "from the image"))"; fi
  echo; gum style --bold "Hardware"
  local r; r=$(glxinfo -B 2>/dev/null | sed -n 's/^OpenGL renderer string: //p')
  printf '  %-14s %s\n' "GPU" "${r:-$(m "non disponibile" "not available")}"
  printf '  %-14s %s\n' "Audio" "$(pactl info 2>/dev/null | sed -n 's/^Server Name: //p' | head -1 || true)"
  printf '  %-14s %s\n' "$(m "Schermo" "Display")" "${WAYLAND_DISPLAY:+Wayland }${DISPLAY:+X11 $DISPLAY}"
  printf '  %-14s %s\n' "$(m "Pubblicità" "Ads")" "$(if [[ ! -f $ADLIST ]]; then m "blocco non disponibile in questa immagine" "blocking not available in this image"; elif adblock_active; then m "bloccate ($(wc -l < "$ADLIST") domini)" "blocked ($(wc -l < "$ADLIST") domains)"; else m "non bloccate" "not blocked"; fi)"
  printf '  %-14s %s\n' "$(m "Disco" "Disk")" "$(df -h --output=avail /workspace | tail -1 | xargs) $(m "liberi" "free")"
  echo; gum input --placeholder "$(m "Invio per tornare" "Enter to go back")" >/dev/null
}

hw_test() {  # guided check of speakers, microphone, screen and GPU on this PC
  local tmp; tmp=$(mktemp -d)
  header; gum style --bold "$(m "Prova hardware di questo PC" "Hardware test of this PC")"; echo
  # 1. speakers
  gum style "1/3 · $(m "Altoparlanti: ora suono tre note." "Speakers: playing three notes now.")"
  ffmpeg -loglevel error -f lavfi -i "sine=f=523:d=0.3,apad=pad_dur=0.05" -f lavfi -i "sine=f=659:d=0.3,apad=pad_dur=0.05" -f lavfi -i "sine=f=784:d=0.5" \
    -filter_complex concat=n=3:v=0:a=1 -y "$tmp/tone.wav" && paplay "$tmp/tone.wav"
  local spk=ok; yesno "$(m "Hai sentito le note?" "Did you hear the notes?")" || spk=ko
  # 2. microphone
  echo; gum style "2/3 · $(m "Microfono: premi Invio, poi parla per 4 secondi (es. conta fino a cinque)." "Microphone: press Enter, then talk for 4 seconds (e.g. count to five).")"
  read -rs; gum spin --title "$(m "Registro… parla adesso" "Recording… talk now")" -- ffmpeg -loglevel error -f pulse -i default -t 4 -y "$tmp/mic.wav"
  local vol; vol=$(ffmpeg -hide_banner -i "$tmp/mic.wav" -af volumedetect -f null - 2>&1 | sed -n 's/.*max_volume: \(-\?[0-9.]*\) dB/\1/p')
  gum style --faint "$(m "Volume massimo registrato" "Peak level"): ${vol:-?} dB"
  gum style "$(m "Ora riascolti la registrazione." "Now playing back the recording.")"; paplay "$tmp/mic.wav"
  local mic=ok; yesno "$(m "Ti sei sentito?" "Did you hear yourself?")" || mic=ko
  # 3. screen + GPU
  echo; gum style "3/3 · $(m "Schermo e GPU: apro una finestra di Chrome con un triangolo che gira." "Screen and GPU: opening a Chrome window with a spinning triangle.")"
  google-chrome-stable --new-window "file:///opt/vibedrive/container/hwtest.html" >/dev/null 2>&1 &
  local scr=ok; yesno "$(m "Vedi la finestra con il triangolo e la scritta verde \"Accelerazione GPU attiva\"?" "Do you see the window with the triangle and the green \"GPU acceleration on\"?")" || scr=ko
  rm -rf "$tmp"
  echo; gum style --bold "$(m "Risultato" "Result")"
  local x; for x in "spk:$(m "Altoparlanti" "Speakers")" "mic:$(m "Microfono" "Microphone")" "scr:$(m "Schermo e GPU" "Screen and GPU")"; do
    local k=${x%%:*} v; v=${!k}; printf '  %s %s\n' "$([[ $v == ok ]] && echo ✅ || echo ❌)" "${x#*:}"
  done
  echo "$(date '+%F %T') $(cat /etc/hostname 2>/dev/null) speakers=$spk mic=$mic(${vol:-?}dB) screen=$scr" >> "$STATE/hwtest.log"
  [[ $spk$mic$scr == okokok ]] || gum style --faint "$(m "Se qualcosa non va: controlla volume e dispositivo predefinito nelle impostazioni audio del PC, poi riprova." "If something fails: check volume and default device in the PC's sound settings, then try again.")"
  pause
}

adblock_label() { if adblock_wanted; then m "Blocco pubblicità: attivo → disattiva" "Ad blocking: on → turn off"; else m "Blocco pubblicità: spento → attiva" "Ad blocking: off → turn on"; fi; }

maintenance() {
  while true; do
    header
    local rs_back=(); [[ -x $RS_DIR/reasonance.prev ]] && rs_back=("$(m "Torna alla versione precedente di Reasonance" "Roll back Reasonance")")
    local c; c=$(gum choose --header "⚙ $(m "Manutenzione" "Maintenance")" \
      "$(m "Aggiorna ora CLI e Reasonance" "Update the CLIs and Reasonance now")" \
      "$(m "Installa / rimuovi CLI e strumenti" "Install / remove CLIs and tools")" \
      "$(m "Fai un login" "Log in to something")" \
      "$(m "Torna alle versioni precedenti delle CLI" "Roll back the CLIs")" \
      "${rs_back[@]}" \
      "$(m "Stato: versioni, hardware, spazio" "Status: versions, hardware, space")" \
      "$(m "Libera spazio sul disco" "Free up disk space")" \
      "$(m "Prova hardware: audio, microfono, schermo, GPU" "Hardware test: audio, microphone, screen, GPU")" \
      "$(adblock_label)" \
      "$(cloud_links_label)" \
      "$(m "Torna all'immagine precedente (riavvia)" "Roll back the image (restarts)")" \
      "$(m "Rimuovi vibedrive da questo PC" "Remove vibedrive from this PC")" \
      "← $(m "Indietro" "Back")") || return
    case $c in
      "$(m "Aggiorna ora CLI e Reasonance" "Update the CLIs and Reasonance now")")
        rm -f "$STATE/last-update"; start_daily_update
        [[ -x $RS_BIN ]] && gum spin --title "$(m "Controllo se c'è un Reasonance nuovo…" "Checking for a new Reasonance…")" -- bash "$RS_UPDATE" --force
        finish_update; show_changes; sleep 2 ;;
      "$(m "Installa / rimuovi CLI e strumenti" "Install / remove CLIs and tools")") header; change_selection ;;
      "$(m "Fai un login" "Log in to something")")
        local opts=("GitHub (gh)"); for id in $(selected_ids); do opts+=("${NAME[$id]}"); done
        local p; p=$(gum choose "${opts[@]}") || continue
        if [[ $p == "GitHub (gh)" ]]; then gh auth login --hostname github.com --git-protocol https --web; gh auth setup-git
        else for id in $(selected_ids); do [[ ${NAME[$id]} == "$p" ]] && { (cd /workspace && eval "${LOGIN[$id]}"); training_reminder "$id"; pause; }; done; fi ;;
      "$(m "Torna alle versioni precedenti delle CLI" "Roll back the CLIs")") rollback_clis ;;
      "$(m "Torna alla versione precedente di Reasonance" "Roll back Reasonance")") rollback_reasonance ;;
      "$(m "Stato: versioni, hardware, spazio" "Status: versions, hardware, space")") status_screen ;;
      "$(m "Libera spazio sul disco" "Free up disk space")") header; bash "$VD/container/spazio.sh"; pause ;;
      "$(m "Prova hardware: audio, microfono, schermo, GPU" "Hardware test: audio, microphone, screen, GPU")") hw_test ;;
      "$(adblock_label)")
        if adblock_wanted; then echo off > "$STATE/adblock"; else rm -f "$STATE/adblock"; fi
        adblock_apply
        gum style "$(adblock_wanted && m "Blocco pubblicità attivato." "Ad blocking on." || m "Blocco pubblicità disattivato (utile per provare analytics o annunci del tuo sito)." "Ad blocking off (useful to test your site's analytics or ads).")"; sleep 2 ;;
      "$(cloud_links_label)")
        if cloud_links_wanted; then rm -f "$STATE/cloud-links"; else echo on > "$STATE/cloud-links"; fi
        privacy_apply
        gum style "$(cloud_links_wanted && m "Accesi: Claude Code vede i connettori del tuo account claude.ai e può pubblicare artifact; Codex vede le app di ChatGPT. Vale dalle prossime sessioni." "On: Claude Code sees your claude.ai connectors and can publish artifacts; Codex sees your ChatGPT apps. From the next sessions." || m "Spenti: nessuna sessione legge posta o documenti del tuo account né pubblica pagine sul sito. Vale dalle prossime sessioni." "Off: no session reads your account's mail or documents or publishes pages to the website. From the next sessions.")"; sleep 3 ;;
      "$(m "Torna all'immagine precedente (riavvia)" "Roll back the image (restarts)")")
        yesno "$(m "Chiudo vibedrive e torno all'immagine precedente?" "Close vibedrive and roll back the image?")" && { finish_update; exit 20; } ;;
      "$(m "Rimuovi vibedrive da questo PC" "Remove vibedrive from this PC")")
        yesno "$(m "Tolgo immagine, icona e avviso da questo PC? Il disco non viene toccato." "Remove image, icon and notification from this PC? The disk is not touched.")" && { finish_update; exit 21; } ;;
      *) return ;;
    esac
  done
}

# ── projects ──
pick_project() {  # prints the chosen directory
  local NEW CLONE dirs=() d
  NEW="＋ $(m "Nuovo progetto…" "New project…")"; CLONE="⬇ $(m "Clona da GitHub…" "Clone from GitHub…")"
  while IFS= read -r d; do dirs+=("$(basename "$d")"); done < <(find /workspace -mindepth 1 -maxdepth 1 -type d -not -name '.*' -printf '%T@ %p\n' 2>/dev/null | sort -rn | cut -d' ' -f2-)
  local p; p=$(gum filter --height 15 --header "$(m "In quale progetto? (scrivi per cercare · ↑↓ · INVIO)" "Which project? (type to search · ↑↓ · ENTER)")" \
    --placeholder "$(m "cerca…" "search…")" \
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

# Window title = the project you're on (Konsole shows it because the launcher starts it with tab title format %w).
set_title() { printf '\e]0;%s\a' "$*" > /dev/tty 2>/dev/null; }
menu_title() { if [[ -n $CUR ]]; then set_title "$(basename "$CUR") — vibedrive"; else set_title "vibedrive"; fi; }

# Reasonance: the window interface over the same CLIs. On the disk (~/.local/bin, kept at the latest release by
# reasonance-update.sh) or, until it gets there, the copy in the image. The terminal waits while its window is open.
has_reasonance() { command -v reasonance >/dev/null 2>&1; }
run_reasonance() {  # run_reasonance dir
  local dir=$1 t0=$SECONDS rc log="$STATE/reasonance.log"
  set_title "$(basename "$dir") · Reasonance — vibedrive"
  if [[ -n $RS_PID ]] && kill -0 "$RS_PID" 2>/dev/null; then   # the check of this start is still running: wait for it
    gum spin --title "$(m "Controllo se c'è un Reasonance nuovo (se sì lo scarico, circa 45 MB)…" "Checking for a new Reasonance (downloading it if so, about 45 MB)…")" -- \
      bash -c "while kill -0 $RS_PID 2>/dev/null; do sleep 0.3; done"
  elif [[ ! -x $RS_BIN ]]; then   # first time: bring it onto the disk (offline → the image's copy opens)
    gum spin --title "$(m "Porto Reasonance sul disco, così da ora si aggiorna da solo (circa 45 MB, solo la prima volta)…" "Putting Reasonance on the disk, so it updates itself from now on (about 45 MB, first time only)…")" -- bash "$RS_UPDATE"
  fi
  RS_PID=""
  show_changes
  t0=$SECONDS   # after the wait above: "closed right away" counts from the launch
  gum style --faint "$(m "Reasonance è aperto in una finestra. Chiudila per tornare al menu." "Reasonance is open in a window. Close it to go back to the menu.")"
  (cd "$dir" && reasonance "$dir" >"$log" 2>&1); rc=$?
  if (( rc != 0 && SECONDS - t0 < 10 )); then
    echo; tail -n 15 "$log"
    echo; gum style --foreground 1 "$(m "Reasonance si è chiuso subito con un errore (vedi sopra; tutto in $log). Puoi usare un assistente AI nel terminale dal menu." "Reasonance closed right away with an error (see above; full log in $log). You can use an AI assistant in the terminal from the menu.")"
    pause
  fi
}

run_tool() {  # run_tool id|shell|reasonance dir
  local t=$1 dir=$2 t0 rc
  clear
  echo "$t" > "$LAST_TOOL"
  if [[ $t == reasonance ]]; then run_reasonance "$dir"; return; fi
  if [[ $t == shell ]]; then set_title "$(basename "$dir") · $(m "Terminale" "Terminal") — vibedrive"; else set_title "$(basename "$dir") · ${NAME[$t]} — vibedrive"; fi
  if [[ $t == shell ]]; then
    gum style --faint "$(m "Shell in $dir — scrivi 'exit' per tornare al menu" "Shell in $dir — type 'exit' to go back to the menu")"
    (cd "$dir" && bash -i); return
  fi
  t0=$SECONDS; local -a fl; read -ra fl <<<"${FLAGS[$t]}"
  (cd "$dir" && "${CMD[$t]}" "${fl[@]}"); rc=$?
  if (( rc != 0 && SECONDS - t0 < 10 )); then
    echo; gum style --foreground 1 "$(m "${NAME[$t]} si è chiuso subito con un errore (vedi sopra). Prova ⚙ Manutenzione → Aggiorna ora CLI e Reasonance; se non basta, segnala l'errore." "${NAME[$t]} closed right away with an error (see above). Try ⚙ Maintenance → Update the CLIs and Reasonance now.")"
    pause
  fi
}

# Turn off the CLIs' own self-updaters (see env.sh for why); these ones only have a setting in their config file.
json_set() {  # json_set file jq-filter: edit a JSON settings file in place, leave it alone if it isn't plain JSON
  local f=$1 tmp; mkdir -p "$(dirname "$f")"; [[ -s $f ]] || echo '{}' > "$f"
  tmp=$(jq "$2" "$f" 2>/dev/null) && [[ $tmp != "$(cat "$f")" ]] && printf '%s\n' "$tmp" > "$f"
}
no_self_update() {
  local c="$HOME/.codex/config.toml"
  mkdir -p "$HOME/.codex"; touch "$c"
  if ! grep -qs '^check_for_update_on_startup' "$c"; then   # top-level key: must come before any [table]
    { echo 'check_for_update_on_startup = false'; cat "$c"; } > "$c.tmp" && cat "$c.tmp" > "$c"; rm -f "$c.tmp"
  fi
  json_set "$HOME/.gemini/settings.json" '.general.enableAutoUpdate = false | .general.enableAutoUpdateNotification = false'
  json_set "$HOME/.qwen/settings.json" '.general.enableAutoUpdate = false'
}

# ── privacy: what the CLIs send besides the conversation, and the claude.ai / ChatGPT links ──
# Usage statistics, error reports, /feedback uploads and surveys go off where the user hasn't set them (a value
# the user set stays). claude.ai connectors and artifacts and ChatGPT apps follow the ⚙ Maintenance switch,
# off by default: on, any session could read mail or publish pages to the account without being asked.
# Model training is a setting of the online account: vibedrive can't change it, it reminds it at login.
cloud_links_wanted() { [[ $(cat "$STATE/cloud-links" 2>/dev/null) == on ]]; }
toml_set() { python3 -I "$VD/container/toml-set.py" "$@"; }
privacy_apply() {
  local cs="$HOME/.claude/settings.json" cx="$HOME/.codex/config.toml"
  json_set "$cs" '.env.DISABLE_TELEMETRY //= "1" | .env.DISABLE_ERROR_REPORTING //= "1" | .env.DISABLE_FEEDBACK_COMMAND //= "1" | .env.CLAUDE_CODE_DISABLE_FEEDBACK_SURVEY //= "1"'
  mkdir -p "$HOME/.codex"; touch "$cx"
  toml_set "$cx" analytics enabled false --if-missing
  toml_set "$cx" feedback enabled false --if-missing
  json_set "$HOME/.gemini/settings.json" '.privacy.usageStatisticsEnabled //= false'
  json_set "$HOME/.qwen/settings.json" '.privacy.usageStatisticsEnabled //= false'
  [[ -d $HOME/.config/opencode ]] && for f in "$HOME"/.config/opencode/opencode.json{,c}; do
    [[ -f $f ]] && json_set "$f" '.share //= "disabled"'; done   # .jsonc with comments isn't plain JSON: left alone
  if cloud_links_wanted; then
    json_set "$cs" 'del(.disableClaudeAiConnectors) | del(.enableArtifact)'
    toml_set "$cx" features apps true; toml_set "$cx" apps._default enabled true
  else
    json_set "$cs" '.disableClaudeAiConnectors = true | .enableArtifact = false'
    toml_set "$cx" features apps false; toml_set "$cx" apps._default enabled false
  fi
}
cloud_links_label() { if cloud_links_wanted; then m "Connettori claude.ai e app ChatGPT: accesi → spegni" "claude.ai connectors and ChatGPT apps: on → turn off"; else m "Connettori claude.ai e app ChatGPT: spenti → accendi" "claude.ai connectors and ChatGPT apps: off → turn on"; fi; }
# Standing instructions (no flattery, say what was verified, nothing published unless asked), written only
# where the user has none: an existing file is never touched.
instructions_apply() {
  local f; for f in "$HOME/.claude/CLAUDE.md" "$HOME/.codex/AGENTS.md" "$HOME/.gemini/GEMINI.md" "$HOME/.qwen/QWEN.md"                     "$HOME/.config/opencode/AGENTS.md" "$HOME/.config/lumo-cli/LUMO.md"; do
    [[ -d $(dirname "$f") && ! -e $f ]] && cp "$VD/container/defaults/working-with-me.md" "$f"
  done
}
training_reminder() {  # training_reminder id: where to switch off model training for that account
  local where=""
  case $1 in
    claude) where="claude.ai → Settings → Privacy → \"Help improve our AI models\"" ;;
    codex)  where="chatgpt.com → Settings → Data controls → \"Improve the model for everyone\"" ;;
  esac
  [[ -n $where ]] && gum style --foreground 3 "$(m "Privacy: con un account personale ${NAME[$1]} può usare le tue conversazioni (codice compreso) per addestrare i modelli. Si spegne dal sito, non da qui: $where." "Privacy: with a personal account ${NAME[$1]} may use your conversations (code included) to train models. Switch it off on the website, not here: $where.")"
}

resolve_cli() {  # resolve_cli name → id (by id or command name)
  local id; for id in "${IDS[@]}"; do [[ $1 == "$id" || $1 == "${CMD[$id]}" ]] && { echo "$id"; return; }; done
}

# ── main ──
adblock_apply
no_self_update
privacy_apply
instructions_apply
[[ -f $SELECTED ]] || first_run
start_daily_update
start_reasonance_update
trap 'finish_update' EXIT

# "vibedrive claude": start that CLI straight away (in the current project, or after picking one)
if [[ -n ${VIBEDRIVE_CLI:-} ]]; then
  id=$(resolve_cli "$VIBEDRIVE_CLI")
  [[ $VIBEDRIVE_CLI == reasonance ]] && has_reasonance && id=reasonance
  if [[ $id == reasonance ]] || { [[ -n $id ]] && installed "$id"; }; then
    [[ -n $CUR ]] || CUR=$(pick_project) || CUR=""
    [[ -d $CUR ]] && run_tool "$id" "$CUR"
  else
    header; gum style --foreground 3 "$(m "\"$VIBEDRIVE_CLI\" non è installato: puoi aggiungerlo da ⚙ Manutenzione → Installa / rimuovi." "\"$VIBEDRIVE_CLI\" is not installed: add it from ⚙ Maintenance → Install / remove.")"
    pause
  fi
fi

while true; do
  refresh_if_updated
  menu_title
  header
  show_changes
  opts=(); n_ai=0
  # Reasonance first (or whatever was opened last), then the AI CLIs in the terminal: both ways stay available.
  has_reasonance && opts+=("$(col "Reasonance" 16 "$(m "in una finestra: chat, anteprima, voce · usa i tuoi assistenti AI" "in a window: chat, preview, voice · uses your AI assistants")")|reasonance")
  for id in $(selected_ids); do
    [[ ${KIND[$id]} == ai ]] && installed "$id" && { opts+=("$(col "${NAME[$id]}" 16 "$(m "assistente AI nel terminale" "AI assistant in the terminal")")|$id"); ((n_ai++)); }
  done
  (( n_ai )) || opts+=("$(col "+ $(m "Assistente AI" "AI assistant")" 16 "$(m "non ne hai ancora: installane uno" "you have none yet: install one")")|add")
  opts+=("$(col "$(m "Terminale" "Terminal")" 16 "$(m "comandi a mano nel progetto, senza AI" "type commands yourself, no AI")")|shell")
  if [[ -s $LAST_TOOL ]]; then   # the last one opened goes first
    last=$(<"$LAST_TOOL"); first=(); rest=()
    for o in "${opts[@]}"; do if [[ ${o##*|} == "$last" ]]; then first+=("$o"); else rest+=("$o"); fi; done
    opts=("${first[@]}" "${rest[@]}")
  fi
  opts+=(
         ${CUR:+"$(col "⇄ $(m "Altro progetto" "Other project")" 16 "$(m "cambia la cartella su cui lavori" "switch the folder you work on")")|switch"}
         "$(col "⚙ $(m "Manutenzione" "Maintenance")" 16 "$(m "aggiungi/togli assistenti · login · aggiornamenti" "add/remove assistants · logins · updates")")|maint"
         "✕ $(m "Esci" "Exit")|exit")
  choice=$(gum choose --height 15 --no-show-help --label-delimiter "|" \
    --header "$( if [[ -n $CUR ]]; then m "Cosa vuoi aprire in ${CUR#/workspace/}?" "What do you want to open in ${CUR#/workspace/}?"; else m "Cosa vuoi aprire? Dopo scegli il progetto." "What do you want to open? Then you pick the project."; fi)"$'\n'"$(m "↑↓ muoviti · INVIO conferma" "↑↓ move · ENTER confirm")" \
    "${opts[@]}") || choice=exit
  case $choice in
    exit) break ;;
    maint) maintenance; continue ;;
    add) header; change_selection; continue ;;
    switch) CUR=""; d=$(pick_project) && [[ -d $d ]] && CUR=$d; continue ;;
  esac
  if [[ -z $CUR ]]; then d=$(pick_project) && [[ -d $d ]] && CUR=$d || continue; fi
  run_tool "$choice" "$CUR"
done
finish_update
exit 0

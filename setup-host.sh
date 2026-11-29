#!/usr/bin/env bash
# setup-host.sh — prepare a Linux PC to run vibedrive from the external disk.
#
# Usage:
#   ./setup-host.sh                       prepare this PC (asks before changing things)
#   ./setup-host.sh --yes                 prepare this PC without questions
#   ./setup-host.sh --check               only check, change nothing
#   ./setup-host.sh --no-shortcut         skip the menu icon and the plug-in notification
#   ./setup-host.sh --uninstall-shortcut  remove the "vibedrive" command, the menu icon and the plug-in notification
#
# Exit codes: 0 = PC ready, 1 = something is missing or failed, 2 = bad usage.
set -uo pipefail

SCRIPT_DIR=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
# shellcheck source=vibedrive/lib/common.sh
. "$SCRIPT_DIR/vibedrive/lib/common.sh" || { echo "vibedrive/lib/common.sh not found next to setup-host.sh"; exit 1; }

# ─────────────────────────── settings ───────────────────────────
PODMAN_MIN="4.4"
TEST_IMAGE="docker.io/library/alpine:latest"
SUB_COUNT=65536
HELPER_DIR="$HOME/.local/share/vibedrive"
HELPER="$HELPER_DIR/vibedrive-open"
DESKTOP_FILE="$HOME/.local/share/applications/vibedrive.desktop"
UNIT_DIR="$HOME/.config/systemd/user"
UNIT_FILE="$UNIT_DIR/vibedrive-plugged.service"
UDEV_RULE="/etc/udev/rules.d/99-vibedrive.rules"
SRC_HELPER="$SCRIPT_DIR/vibedrive/host/vibedrive-open"
CMD_LINK="$HOME/.local/bin/vibedrive"
PATH_MARK="# vibedrive: ~/.local/bin in PATH"

# ─────────────────────────── options ───────────────────────────
MODE=install; ASSUME_YES=0; SHORTCUT=ask
for a in "$@"; do
  case "$a" in
    --check) MODE=check ;;
    --yes|-y) ASSUME_YES=1 ;;
    --no-shortcut) SHORTCUT=no ;;
    --uninstall-shortcut) MODE=uninstall ;;
    -h|--help) sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "$(m "Opzione sconosciuta" "Unknown option"): $a (--help)"; exit 2 ;;
  esac
done

[[ $EUID -ne 0 ]] || die "$(m "Non lanciarlo con sudo: lancialo come utente normale, la password la chiede lui quando serve." \
                              "Don't run it with sudo: run it as your normal user, it asks for the password when needed.")"

if [[ -d "$SCRIPT_DIR/vibedrive/logs" && -w "$SCRIPT_DIR/vibedrive/logs" ]]; then LOG_DIR="$SCRIPT_DIR/vibedrive/logs"
else LOG_DIR="$HOME/.cache/vibedrive"; fi
start_log "$LOG_DIR/setup-$(hostname -s 2>/dev/null || echo pc)-$(date +%Y%m%d-%H%M%S).log"

SUDO_OK=0
need_sudo() {
  [[ $SUDO_OK == 1 ]] && return 0
  echo; info "$(m "Serve la password di amministratore (una volta sola)." "Administrator password needed (only once).")"
  sudo -v || die "$(m "Senza permessi di amministratore non posso preparare il PC." "Without administrator rights I can't prepare this PC.")"
  SUDO_OK=1
  ( while sleep 50; do sudo -n true 2>/dev/null || exit; kill -0 $$ 2>/dev/null || exit; done ) &
}

# ─────────────────────────── distribution ───────────────────────────
# shellcheck disable=SC1091
. /etc/os-release 2>/dev/null || die "$(m "Non riesco a riconoscere la distribuzione." "Can't detect the Linux distribution.") (/etc/os-release)"
FAMILY=""
for id in $ID ${ID_LIKE:-}; do
  case "$id" in
    arch) FAMILY=arch; break ;;
    debian|ubuntu) FAMILY=debian; break ;;
    fedora|rhel|centos) FAMILY=fedora; break ;;
    suse|opensuse|opensuse-tumbleweed|opensuse-leap|sles) FAMILY=suse; break ;;
  esac
done

pkg_install() {
  need_sudo
  case $FAMILY in
    arch)   sudo pacman -S --needed --noconfirm "$@" ;;
    debian) sudo apt-get update -qq && sudo DEBIAN_FRONTEND=noninteractive apt-get install -y "$@" ;;
    fedora) sudo dnf install -y "$@" ;;
    suse)   sudo zypper -n install "$@" ;;
  esac
}

# required command → package name per family (arch debian fedora suse) | description it | description en
REQS=(
  "podman|podman podman podman podman|Podman (motore dei container)|Podman (container engine)"
  "crun|crun crun crun crun|crun (avvio dei container)|crun (container runtime)"
  "catatonit|catatonit catatonit catatonit catatonit|catatonit (spegne vibedrive quando chiudi la finestra)|catatonit (stops vibedrive when you close the window)"
  "pasta|passt passt passt passt|pasta (rete dei container)|pasta (container networking)"
  "newuidmap|shadow uidmap shadow-utils shadow|newuidmap (container senza root)|newuidmap (rootless containers)"
  "zstd|zstd zstd zstd zstd|zstd (copia di riserva dell'immagine)|zstd (offline image backup)"
  "fsck.exfat|exfatprogs exfatprogs exfatprogs exfatprogs|exfatprogs (riparazione della partizione dati)|exfatprogs (repair of the data partition)"
  "cryptsetup|cryptsetup cryptsetup cryptsetup cryptsetup|cryptsetup (partizione cifrata)|cryptsetup (encrypted partition)"
  "notify-send|libnotify libnotify-bin libnotify libnotify-tools|notify-send (notifiche sul desktop)|notify-send (desktop notifications)"
)
fam_idx() { case $FAMILY in arch) echo 1;; debian) echo 2;; fedora) echo 3;; suse) echo 4;; esac; }
have_cmd() { command -v "$1" >/dev/null 2>&1 || [[ -x /usr/sbin/$1 || -x /sbin/$1 || -x /usr/libexec/podman/$1 || -x /usr/lib/podman/$1 || -x /usr/libexec/$1/$1 ]]; }

# ─────────────────────────── uninstall shortcuts ───────────────────────────
if [[ $MODE == uninstall ]]; then
  title "$(m "Rimuovo comando, icona e avviso al collegamento" "Removing command, menu icon and plug-in notification")"
  [[ -L $CMD_LINK && $(readlink "$CMD_LINK") == "$HELPER" ]] && rm -f "$CMD_LINK"
  for rc in "$HOME/.bashrc" "$HOME/.zshrc"; do [[ -f $rc ]] && sed -i "\|$PATH_MARK|d" "$rc"; done
  systemctl --user disable --now vibedrive-plugged.service 2>/dev/null
  rm -f "$DESKTOP_FILE" "$UNIT_FILE" "$HELPER"; rmdir "$HELPER_DIR" 2>/dev/null
  systemctl --user daemon-reload 2>/dev/null
  if [[ -e $UDEV_RULE ]]; then need_sudo; sudo rm -f "$UDEV_RULE" && sudo udevadm control --reload; fi
  ok "$(m "Rimossi." "Removed.")"
  exit 0
fi

printf '%svibedrive · %s%s  %s(%s)%s\n' "$B" "$(m "preparazione di questo PC" "preparing this PC")" "$N" "$D" \
  "$([[ $MODE == check ]] && m "solo controllo" "check only" || m "installazione" "install")" "$N"
info "PC: $(hostname) · ${PRETTY_NAME:-$ID} · kernel $(uname -r)"
info "Log: $VD_LOG"
[[ $(uname -m) == x86_64 ]] || warn "$(m "Architettura $(uname -m): vibedrive è pensato per x86_64." "Architecture $(uname -m): vibedrive targets x86_64.")"

# ─────────────────────────── 1. packages ───────────────────────────
title "1. $(m "Programmi necessari" "Required programs")"
if [[ -z $FAMILY ]]; then
  ko "$(m "Distribuzione '${PRETTY_NAME:-$ID}' non supportata in automatico." "Distribution '${PRETTY_NAME:-$ID}' is not supported automatically.")"
  hint "$(m "Installa a mano" "Install manually"): podman crun catatonit passt uidmap zstd exfatprogs cryptsetup libnotify"
fi
MISSING=()
for r in "${REQS[@]}"; do
  IFS='|' read -r cmd pk dit den <<<"$r"
  if have_cmd "$cmd"; then ok "$(m "$dit" "$den")"; else MISSING+=("$r"); fi
done
if (( ${#MISSING[@]} )); then
  if [[ $MODE == check || -z $FAMILY ]]; then
    for r in "${MISSING[@]}"; do IFS='|' read -r cmd pk dit den <<<"$r"; ko "$(m "$dit — manca" "$den — missing")"; done
  else
    PKGS=()
    for r in "${MISSING[@]}"; do
      IFS='|' read -r cmd pk dit den <<<"$r"
      PKGS+=("$(echo "$pk" | cut -d' ' -f"$(fam_idx)")"); info "$(m "Da installare" "To install"): $(m "$dit" "$den")"
    done
    if ask "$(m "Installo i programmi mancanti?" "Install the missing programs?")"; then
      # shellcheck disable=SC2046
      if pkg_install $(printf '%s\n' "${PKGS[@]}" | sort -u); then
        for r in "${MISSING[@]}"; do
          IFS='|' read -r cmd pk dit den <<<"$r"
          if have_cmd "$cmd"; then ok "$(m "$dit — installato" "$den — installed")"; else ko "$(m "$dit — installazione fallita" "$den — install failed")"; fi
        done
      else
        ko "$(m "Installazione fallita" "Installation failed")"
        hint "$(m "Guarda il messaggio sopra (internet assente? gestore pacchetti occupato?) e rilancia." "See the message above (no internet? package manager busy?) and run again.")"
      fi
    else
      for r in "${MISSING[@]}"; do IFS='|' read -r cmd pk dit den <<<"$r"; ko "$(m "$dit — manca" "$den — missing")"; done
    fi
  fi
fi

if command -v podman >/dev/null; then
  PV=$(podman version --format '{{.Client.Version}}' 2>/dev/null || podman --version | awk '{print $3}')
  if version_ge "$PV" "$PODMAN_MIN"; then ok "$(m "Versione di Podman" "Podman version"): $PV"
  else
    ko "$(m "Podman $PV è troppo vecchio (serve almeno $PODMAN_MIN)" "Podman $PV is too old (need at least $PODMAN_MIN)")"
    hint "$(m "Aggiorna la distribuzione o installa Podman da un repository più recente." "Upgrade your distribution or install Podman from a newer repository.")"
  fi
fi

# ─────────────────────────── 2. subuid/subgid ───────────────────────────
title "2. $(m "Container senza root (subuid/subgid)" "Rootless containers (subuid/subgid)")"
sub_ok() { grep -q "^$USER:" "/etc/$1" 2>/dev/null || grep -q "^$(id -u):" "/etc/$1" 2>/dev/null; }
if sub_ok subuid && sub_ok subgid; then ok "$(m "Intervalli di ID assegnati a $USER" "ID ranges assigned to $USER")"
elif [[ $MODE == check ]]; then ko "$(m "Mancano gli intervalli di ID per $USER" "No ID ranges for $USER") (/etc/subuid, /etc/subgid)"
else
  START=$(cat /etc/subuid /etc/subgid 2>/dev/null | awk -F: 'BEGIN{m=100000} {e=$2+$3; if(e>m)m=e} END{print m}')
  END=$((START + SUB_COUNT - 1))
  info "$(m "Assegno a $USER gli ID" "Assigning to $USER the IDs") $START–$END"
  need_sudo
  if sudo usermod --add-subuids "$START-$END" --add-subgids "$START-$END" "$USER"; then
    podman system migrate >/dev/null 2>&1
    ok "$(m "Intervalli di ID assegnati" "ID ranges assigned")"
  else
    ko "$(m "Non riesco ad assegnare gli intervalli" "Could not assign the ranges")"
    hint "$(m "Aggiungi a mano" "Add manually") '$USER:$START:$SUB_COUNT' → /etc/subuid, /etc/subgid"
  fi
fi

# ─────────────────────────── 3. GPU ───────────────────────────
title "3. $(m "Scheda grafica" "Graphics card")"
HAS_NVIDIA=0; GPU_DESC=()
for v in $(cat /sys/class/drm/card*/device/vendor 2>/dev/null | sort -u); do
  case $v in
    0x1002) GPU_DESC+=("AMD") ;;
    0x8086) GPU_DESC+=("Intel") ;;
    0x10de) GPU_DESC+=("NVIDIA"); HAS_NVIDIA=1 ;;
  esac
done
if (( ${#GPU_DESC[@]} == 0 )); then warn "$(m "Nessuna scheda grafica riconosciuta: il container userà la grafica software (più lenta)." "No GPU detected: the container will use software rendering (slower).")"
else ok "$(m "Trovata" "Found"): ${GPU_DESC[*]}"; fi

RENDER=$(ls /dev/dri/renderD* 2>/dev/null | head -1)
if [[ -n $RENDER && -r $RENDER && -w $RENDER ]]; then ok "$(m "Accesso alla GPU" "GPU access") ($RENDER)"
elif [[ -n $RENDER ]]; then
  ko "$(m "Non hai accesso a $RENDER" "No access to $RENDER")"
  hint "sudo usermod -aG render $USER — $(m "poi esci e rientra nella sessione." "then log out and back in.")"
fi

if (( HAS_NVIDIA )); then
  if ! command -v nvidia-smi >/dev/null || ! nvidia-smi -L >/dev/null 2>&1; then
    warn "$(m "Driver NVIDIA proprietario non attivo: la GPU NVIDIA non sarà usata dal container." "Proprietary NVIDIA driver not active: the NVIDIA GPU won't be used by the container.")"
  else
    if ! command -v nvidia-ctk >/dev/null; then
      if [[ $MODE == check ]]; then ko "$(m "NVIDIA Container Toolkit mancante" "NVIDIA Container Toolkit missing")"
      elif ask "$(m "Installo NVIDIA Container Toolkit (serve per usare la GPU NVIDIA nel container)?" "Install NVIDIA Container Toolkit (needed to use the NVIDIA GPU in the container)?")"; then
        need_sudo
        case $FAMILY in
          arch) sudo pacman -S --needed --noconfirm nvidia-container-toolkit ;;
          debian)
            curl -fsSL https://nvidia.github.io/libnvidia-container/gpgkey | sudo gpg --dearmor --yes -o /usr/share/keyrings/nvidia-container-toolkit-keyring.gpg &&
            curl -fsSL https://nvidia.github.io/libnvidia-container/stable/deb/nvidia-container-toolkit.list |
              sed 's#deb https://#deb [signed-by=/usr/share/keyrings/nvidia-container-toolkit-keyring.gpg] https://#g' |
              sudo tee /etc/apt/sources.list.d/nvidia-container-toolkit.list >/dev/null &&
            sudo apt-get update -qq && sudo apt-get install -y nvidia-container-toolkit ;;
          fedora)
            curl -fsSL https://nvidia.github.io/libnvidia-container/stable/rpm/nvidia-container-toolkit.repo |
              sudo tee /etc/yum.repos.d/nvidia-container-toolkit.repo >/dev/null && sudo dnf install -y nvidia-container-toolkit ;;
          suse)
            sudo zypper -n addrepo -f https://nvidia.github.io/libnvidia-container/stable/rpm/nvidia-container-toolkit.repo 2>/dev/null
            sudo zypper -n --gpg-auto-import-keys install nvidia-container-toolkit ;;
        esac
        if command -v nvidia-ctk >/dev/null; then ok "$(m "NVIDIA Container Toolkit installato" "NVIDIA Container Toolkit installed")"
        else ko "$(m "Installazione di NVIDIA Container Toolkit fallita" "NVIDIA Container Toolkit install failed")"; fi
      else warn "$(m "GPU NVIDIA non usata dal container." "NVIDIA GPU not used by the container.")"; fi
    else ok "$(m "NVIDIA Container Toolkit presente" "NVIDIA Container Toolkit present")"; fi
    if command -v nvidia-ctk >/dev/null; then
      if nvidia-ctk cdi list 2>/dev/null | grep -q 'nvidia.com/gpu=all'; then ok "$(m "GPU NVIDIA disponibile per i container (CDI)" "NVIDIA GPU available to containers (CDI)")"
      elif [[ $MODE == check ]]; then ko "$(m "Specifica CDI NVIDIA mancante" "NVIDIA CDI spec missing")"
      else
        need_sudo
        sudo mkdir -p /etc/cdi && sudo nvidia-ctk cdi generate --output=/etc/cdi/nvidia.yaml >/dev/null 2>&1
        if nvidia-ctk cdi list 2>/dev/null | grep -q 'nvidia.com/gpu=all'; then ok "$(m "GPU NVIDIA disponibile per i container (CDI)" "NVIDIA GPU available to containers (CDI)")"
        else ko "$(m "Generazione della specifica CDI fallita" "CDI spec generation failed")"; fi
      fi
      info "$(m "Dopo un aggiornamento del driver NVIDIA rilancia questo script." "Run this script again after an NVIDIA driver update.")"
    fi
  fi
fi

# ─────────────────────────── 4. audio & display ───────────────────────────
title "4. $(m "Audio, microfono e schermo" "Audio, microphone and display")"
RT=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}
if [[ -S $RT/pipewire-0 ]]; then ok "$(m "PipeWire attivo (audio e microfono)" "PipeWire running (audio and microphone)")"
else ko "$(m "PipeWire non trovato" "PipeWire not found")"; hint "$(m "vibedrive usa PipeWire per audio e microfono: installalo e attivalo." "vibedrive uses PipeWire for audio and microphone: install and enable it.")"; fi
if [[ -S $RT/pulse/native ]]; then ok "$(m "Compatibilità PulseAudio attiva" "PulseAudio compatibility running")"
else warn "$(m "pipewire-pulse non attivo: alcune app nel container potrebbero non avere audio." "pipewire-pulse not running: some apps in the container may have no sound.")"; fi
[[ -n ${WAYLAND_DISPLAY:-} && -S $RT/${WAYLAND_DISPLAY:-x} ]] && ok "$(m "Sessione Wayland" "Wayland session") ($WAYLAND_DISPLAY)"
[[ -n ${DISPLAY:-} ]] && ok "$(m "Schermo X11/XWayland" "X11/XWayland display") ($DISPLAY)"
if [[ -z ${WAYLAND_DISPLAY:-} && -z ${DISPLAY:-} ]]; then
  warn "$(m "Nessuno schermo grafico in questo terminale: le app grafiche nel container non si vedranno." "No graphical display in this terminal: GUI apps in the container won't show.")"
  hint "$(m "Normale se sei in SSH. Dal desktop funziona." "Normal over SSH. From the desktop it works.")"
fi

# ─────────────────────────── 5. terminal command ───────────────────────────
title "5. $(m "Comando \"vibedrive\" nel terminale" "\"vibedrive\" terminal command")"
cmd_ok() { [[ -L $CMD_LINK && $(readlink "$CMD_LINK") == "$HELPER" ]] && cmp -s "$SRC_HELPER" "$HELPER" 2>/dev/null; }
if cmd_ok; then ok "$(m "Installato: scrivi vibedrive in un terminale (dentro projects/<nome> apre quel progetto)" "Installed: type vibedrive in a terminal (inside projects/<name> it opens that project)")"
elif [[ $MODE == check ]]; then warn "$(m "Non installato o vecchio (rilancia senza --check)" "Not installed or outdated (run without --check)")"
elif [[ ! -f $SRC_HELPER ]]; then warn "vibedrive/host/vibedrive-open $(m "non trovato: salto." "not found: skipping.")"
elif [[ -e $CMD_LINK || -L $CMD_LINK ]] && [[ $(readlink "$CMD_LINK" 2>/dev/null) != "$HELPER" ]]; then
  warn "$(m "Esiste già un altro $CMD_LINK: non lo tocco." "Another $CMD_LINK already exists: leaving it alone.")"
else
  mkdir -p "$HELPER_DIR" "$(dirname "$CMD_LINK")"
  install -m 755 "$SRC_HELPER" "$HELPER" && ln -sfn "$HELPER" "$CMD_LINK"
  if cmd_ok; then ok "$(m "Installato: scrivi vibedrive in un terminale (dentro projects/<nome> apre quel progetto)" "Installed: type vibedrive in a terminal (inside projects/<name> it opens that project)")"
  else ko "$(m "Installazione del comando non riuscita" "Command install failed")"; fi
fi
if [[ $MODE != check ]] && cmd_ok; then
  case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) for rc in "$HOME/.bashrc" "$HOME/.zshrc"; do
         [[ -f $rc ]] && ! grep -qF "$PATH_MARK" "$rc" && \
           printf '%s\n' "case \":\$PATH:\" in *\":\$HOME/.local/bin:\"*) ;; *) export PATH=\"\$HOME/.local/bin:\$PATH\" ;; esac  $PATH_MARK" >> "$rc"
       done
       hint "$(m "Apri un terminale nuovo perché il comando venga trovato." "Open a new terminal so the command is found.")" ;;
  esac
fi

# ─────────────────────────── 6. menu icon & plug-in notification ───────────────────────────
title "6. $(m "Icona nel menu e avviso al collegamento del disco" "Menu icon and plug-in notification")"
shortcut_installed() { [[ -x $HELPER && -f $DESKTOP_FILE && -f $UNIT_FILE && -f $UDEV_RULE ]]; }
if shortcut_installed && cmp -s "$SRC_HELPER" "$HELPER" 2>/dev/null; then ok "$(m "Icona e avviso al collegamento installati" "Menu icon and plug-in notification installed")"
elif shortcut_installed; then
  if [[ $MODE == check ]]; then warn "$(m "Icona e avviso installati in una versione vecchia (rilancia senza --check)" "Icon and notification installed but outdated (run without --check)")"
  else install -m 755 "$SRC_HELPER" "$HELPER" && ok "$(m "Icona e avviso aggiornati" "Icon and notification updated")"; fi
elif [[ $MODE == check ]]; then info "$(m "Icona e avviso non installati (facoltativi)" "Icon and notification not installed (optional)")"
elif [[ $SHORTCUT == no ]]; then info "$(m "Saltato" "Skipped") (--no-shortcut)"
elif [[ ! -f $SRC_HELPER ]]; then warn "vibedrive/host/vibedrive-open $(m "non trovato: salto." "not found: skipping.")"
elif ask "$(m "Aggiungo l'icona \"vibedrive\" al menu e un avviso \"Disco collegato — avvio vibedrive?\" quando colleghi il disco?" \
              "Add a \"vibedrive\" menu icon and a \"Disk connected — start vibedrive?\" notification when you plug in the disk?")"; then
  mkdir -p "$HELPER_DIR" "$(dirname "$DESKTOP_FILE")" "$UNIT_DIR"
  install -m 755 "$SRC_HELPER" "$HELPER"
  cat > "$DESKTOP_FILE" <<EOF
[Desktop Entry]
Type=Application
Name=vibedrive
Comment=Portable AI coding environment on an external disk
Comment[it]=Ambiente di vibecoding portatile su disco esterno
Exec=$HELPER
Icon=utilities-terminal
Terminal=false
Categories=Development;
EOF
  cat > "$UNIT_FILE" <<EOF
[Unit]
Description=vibedrive: notification when the disk is plugged in

[Service]
Type=oneshot
ExecStart=$HELPER --notify
TimeoutStartSec=15min
EOF
  need_sudo
  sudo tee "$UDEV_RULE" >/dev/null <<'EOF'
# vibedrive: when the encrypted VIBE partition appears, ask the user whether to start vibedrive.
# It never runs anything by itself: it only shows a notification. Remove with: setup-host.sh --uninstall-shortcut
ACTION=="add", SUBSYSTEM=="block", ENV{ID_FS_TYPE}=="crypto_LUKS", ENV{ID_FS_LABEL}=="VIBE", TAG+="systemd", ENV{SYSTEMD_USER_WANTS}+="vibedrive-plugged.service"
EOF
  sudo udevadm control --reload
  systemctl --user daemon-reload
  update-desktop-database "$(dirname "$DESKTOP_FILE")" >/dev/null 2>&1
  if shortcut_installed; then ok "$(m "Icona e avviso al collegamento installati" "Menu icon and plug-in notification installed")"
  else ko "$(m "Installazione di icona/avviso incompleta" "Icon/notification install incomplete")"; fi
else info "$(m "Saltato" "Skipped")"; fi

# ─────────────────────────── 7. final test ───────────────────────────
title "7. $(m "Test finale: un container di prova" "Final test: a throwaway container")"
if ! command -v podman >/dev/null; then ko "$(m "Impossibile: Podman non c'è" "Impossible: Podman is missing")"
elif [[ $MODE == check ]] && ! podman image exists "$TEST_IMAGE" 2>/dev/null; then
  info "$(m "Saltato in modalità --check (richiederebbe di scaricare un'immagine di prova)" "Skipped in --check mode (it would download a test image)")"
else
  HAD_IMAGE=0; podman image exists "$TEST_IMAGE" 2>/dev/null && HAD_IMAGE=1
  if (( ! HAD_IMAGE )); then
    info "$(m "Scarico un'immagine di prova (pochi MB)…" "Downloading a test image (a few MB)…")"
    podman pull -q "$TEST_IMAGE" >/dev/null 2>&1 || ko "$(m "Download dell'immagine di prova fallito (internet?)" "Test image download failed (internet?)")"
  fi
  if podman image exists "$TEST_IMAGE" 2>/dev/null; then
    T=$(mktemp -d "${TMPDIR:-/tmp}/vibedrive-test.XXXXXX")
    ARGS=(--rm --userns=keep-id --security-opt label=disable -v "$T:/t")
    [[ -n $RENDER ]] && ARGS+=(--device /dev/dri)
    [[ -S $RT/pipewire-0 ]] && ARGS+=(-v "$RT/pipewire-0:/run/pw")
    NV=0; (( HAS_NVIDIA )) && nvidia-ctk cdi list 2>/dev/null | grep -q 'nvidia.com/gpu=all' && { ARGS+=(--device nvidia.com/gpu=all); NV=1; }
    OUT=$(podman run "${ARGS[@]}" "$TEST_IMAGE" sh -c '
      echo "uid=$(id -u) gid=$(id -g)"
      for r in /dev/dri/renderD*; do [ -w "$r" ] && echo gpu-ok; break; done
      [ -S /run/pw ] && echo audio-ok
      ls /dev/nvidia0 >/dev/null 2>&1 && echo nvidia-ok
      touch /t/probe && echo file-ok' 2>&1)
    if [[ $? -ne 0 ]]; then
      ko "$(m "Il container di prova non parte" "The test container doesn't start")"; info "$OUT"
      hint "$(m "Allega il log a una segnalazione" "Attach the log to an issue"): $VD_LOG"
    else
      ok "$(m "Il container parte" "The container starts")"
      if [[ $OUT == *"uid=$(id -u) gid=$(id -g)"* && $(stat -c '%u:%g' "$T/probe" 2>/dev/null) == "$(id -u):$(id -g)" ]]
      then ok "$(m "I file creati nel container appartengono a te" "Files created in the container belong to you") ($(id -un), uid $(id -u), gid $(id -g))"
      else ko "$(m "I file creati nel container hanno il proprietario sbagliato" "Files created in the container have the wrong owner")"; info "$OUT · $(stat -c '%u:%g' "$T/probe" 2>/dev/null)"; fi
      if [[ -n $RENDER ]]; then [[ $OUT == *gpu-ok* ]] && ok "$(m "La GPU è visibile nel container" "The GPU is visible in the container")" || ko "$(m "La GPU non è utilizzabile nel container" "The GPU is not usable in the container")"; fi
      if [[ -S $RT/pipewire-0 ]]; then [[ $OUT == *audio-ok* ]] && ok "$(m "L'audio è collegato al container" "Audio reaches the container")" || ko "$(m "L'audio non arriva al container" "Audio doesn't reach the container")"; fi
      if (( NV )); then [[ $OUT == *nvidia-ok* ]] && ok "$(m "La GPU NVIDIA è visibile nel container" "The NVIDIA GPU is visible in the container")" || ko "$(m "La GPU NVIDIA non arriva al container" "The NVIDIA GPU doesn't reach the container")"; fi
    fi
    rm -rf "$T"
    (( HAD_IMAGE )) || podman rmi -f "$TEST_IMAGE" >/dev/null 2>&1
  fi
fi

# ─────────────────────────── summary ───────────────────────────
echo
if (( FAILS == 0 )); then
  printf '%s✅ %s%s' "$G$B" "$(m "Questo PC è pronto per vibedrive." "This PC is ready for vibedrive.")" "$N"
  (( WARNS )) && printf '  %s(%d %s)%s' "$Y" "$WARNS" "$(m "avvisi, vedi sopra" "warnings, see above")" "$N"
  echo; exit 0
else
  printf '%s❌ %d %s%s\n' "$R$B" "$FAILS" "$(m "problemi da sistemare (righe ❌ sopra)." "problems to fix (❌ lines above).")" "$N"
  [[ $MODE == check ]] && echo "   $(m "Per sistemarli in automatico: rilancia senza --check." "To fix them automatically: run again without --check.")"
  echo "   Log: $VD_LOG"
  exit 1
fi

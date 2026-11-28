#!/usr/bin/env bash
# prepare-disk.sh — turn an external SSD/NVMe into a vibedrive disk.
# ⚠️  ERASES THE WHOLE SELECTED DISK.
#
# Usage:  sudo ./prepare-disk.sh [options]
#   --data-size SIZE   size of the DATA partition (exFAT, readable everywhere), e.g. 200GiB; 0 = no DATA partition
#   --data-label NAME  label of the DATA partition (default: DATI in Italian, DATA otherwise)
#   --no-encryption    do not encrypt the VIBE partition (not recommended: it will hold your logins and API keys)
#
# Layout (GPT):  1) DATA  exFAT, unencrypted (optional)   2) VIBE  LUKS2 + ext4 (rest of the disk)
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
# shellcheck source=vibedrive/lib/common.sh
. "$SCRIPT_DIR/vibedrive/lib/common.sh"

DATA_SIZE=""; DATA_LABEL=$(m DATI DATA); ENCRYPT=1
while (( $# )); do
  case "$1" in
    --data-size) DATA_SIZE=${2:?}; shift ;;
    --data-label) DATA_LABEL=${2:?}; shift ;;
    --no-encryption) ENCRYPT=0 ;;
    -h|--help) sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) die "$(m "Opzione sconosciuta" "Unknown option"): $1" ;;
  esac
  shift
done

[[ $EUID -eq 0 ]] || die "$(m "Lancialo con sudo:" "Run it with sudo:") sudo $0"
OWNER="${SUDO_USER:-}"
[[ -n $OWNER && $OWNER != root ]] || die "$(m "Lancialo con sudo dal tuo utente normale (serve sapere a chi intestare i file)." "Run it with sudo from your normal user (needed to set file ownership).")"
OWNER_UID=$(id -u "$OWNER"); OWNER_GID=$(id -g "$OWNER")
for c in parted wipefs mkfs.ext4 lsblk udevadm; do command -v $c >/dev/null || die "$(m "Manca il programma" "Missing program"): $c"; done
command -v mkfs.exfat >/dev/null || [[ $DATA_SIZE == 0 ]] || die "$(m "Manca mkfs.exfat (pacchetto exfatprogs)." "mkfs.exfat missing (package exfatprogs).")"
(( ! ENCRYPT )) || command -v cryptsetup >/dev/null || die "$(m "Manca cryptsetup." "cryptsetup missing.")"

printf '%svibedrive · %s%s\n' "$B" "$(m "preparazione del disco esterno" "external disk preparation")" "$N"

# ─────────────── 1. choose the disk ───────────────
title "1. $(m "Quale disco?" "Which disk?")"
SYS_DISKS=$(for mp in / /boot /boot/efi /home /var; do
  src=$(findmnt -no SOURCE "$mp" 2>/dev/null) || continue
  lsblk -spno NAME,TYPE "$src" 2>/dev/null | awk '$2=="disk"{print $1}'
done | sort -u)

CANDIDATES=()
for path in $(lsblk -dnpo PATH); do
  grep -qx "$path" <<<"$SYS_DISKS" && continue
  tran=$(lsblk -dno TRAN "$path" | xargs); [[ $tran == usb || $tran == thunderbolt ]] || continue
  size=$(lsblk -dno SIZE "$path" | xargs); model=$(lsblk -dno MODEL "$path" | xargs)
  CANDIDATES+=("$path"); printf '  %s%d)%s %-10s %8s  %s\n' "$C" "${#CANDIDATES[@]}" "$N" "$path" "$size" "${model:-?}"
done
(( ${#CANDIDATES[@]} )) || die "$(m "Nessun disco esterno (USB/Thunderbolt) trovato. È collegato?" "No external (USB/Thunderbolt) disk found. Is it plugged in?")"
read -rp "  $(m "Numero del disco" "Disk number"): " n
[[ $n =~ ^[0-9]+$ && $n -ge 1 && $n -le ${#CANDIDATES[@]} ]] || die "$(m "Scelta non valida." "Invalid choice.")"
DEV=${CANDIDATES[$((n-1))]}
DEV_NAME=$(basename "$DEV")
SIZE_B=$(lsblk -dnbo SIZE "$DEV")
SIZE_G=$((SIZE_B / 1024 / 1024 / 1024))

# ─────────────── 2. show what will be lost ───────────────
title "2. $(m "Cosa c'è adesso su $DEV" "What is on $DEV now")"
lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINTS "$DEV" | sed 's/^/  /'
HAS_DATA=0
while read -r p fstype; do
  [[ -n $fstype && $fstype != crypto_LUKS ]] || { [[ $fstype == crypto_LUKS ]] && { warn "$p: $(m "partizione cifrata, non posso vedere cosa contiene" "encrypted partition, can't see its contents")"; HAS_DATA=1; }; continue; }
  tmp=$(mktemp -d); used=""
  if mount -o ro "$p" "$tmp" 2>/dev/null; then
    used=$(du -sh --exclude=lost+found "$tmp" 2>/dev/null | cut -f1); n_items=$(ls -A "$tmp" | grep -vcx 'lost+found' || true)
    umount "$tmp"
    if (( n_items > 0 )); then warn "$p ($fstype): $n_items $(m "elementi" "items"), $used"; HAS_DATA=1; else info "$p ($fstype): $(m "vuota" "empty")"; fi
  fi
  rmdir "$tmp"
done < <(lsblk -lnpo PATH,FSTYPE "$DEV" | tail -n +2)
(( HAS_DATA )) && printf '\n  %s%s%s\n' "$R$B" "$(m "ATTENZIONE: questo disco contiene dati. Andranno PERSI." "WARNING: this disk contains data. It will be LOST.")" "$N"

# ─────────────── 3. layout ───────────────
title "3. $(m "Partizioni" "Partitions")"
if [[ -z $DATA_SIZE ]]; then
  def=$(( SIZE_G >= 500 ? 200 : SIZE_G / 4 ))
  echo "  $(m "La partizione $DATA_LABEL (exFAT, non cifrata) si legge da Windows, macOS e Linux: per archivio e scambio file." \
               "The $DATA_LABEL partition (exFAT, unencrypted) is readable from Windows, macOS and Linux: for storage and file exchange.")"
  read -rp "  $(m "Dimensione in GiB (0 = nessuna)" "Size in GiB (0 = none)") [$def]: " ds
  ds=${ds:-$def}; [[ $ds =~ ^[0-9]+$ ]] || die "$(m "Numero non valido." "Invalid number.")"
  DATA_SIZE="${ds}GiB"; [[ $ds == 0 ]] && DATA_SIZE=0
fi
DS_G=${DATA_SIZE%GiB}; DS_G=${DS_G%G}
[[ $DATA_SIZE == 0 ]] || (( DS_G < SIZE_G - 50 )) || die "$(m "Partizione dati troppo grande: lascia almeno 50 GiB a VIBE." "Data partition too large: leave at least 50 GiB for VIBE.")"
[[ $DATA_SIZE == 0 ]] || echo "  1) $DATA_LABEL  exFAT  ${DS_G} GiB  $(m "non cifrata" "unencrypted")"
echo "  $([[ $DATA_SIZE == 0 ]] && echo 1 || echo 2)) VIBE  $( ((ENCRYPT)) && echo 'LUKS2 + ext4' || echo ext4 )  $(m "resto del disco" "rest of the disk") (~$(( SIZE_G - ${DS_G:-0} )) GiB)"

# ─────────────── 4. confirm ───────────────
echo
read -rp "  $(m "Per CANCELLARE TUTTO su $DEV scrivi il suo nome" "To ERASE EVERYTHING on $DEV type its name") ($DEV_NAME): " c
[[ $c == "$DEV_NAME" ]] || die "$(m "Annullato." "Cancelled.")"

# ─────────────── 5. do it ───────────────
MAPPER="vibedrive_prep"; MNT=""
cleanup() { [[ -n $MNT ]] && umount "$MNT" 2>/dev/null; [[ -e /dev/mapper/$MAPPER ]] && cryptsetup close "$MAPPER"; [[ -n $MNT ]] && rmdir "$MNT" 2>/dev/null; true; }
trap cleanup EXIT

title "4. $(m "Formattazione" "Formatting")"
for p in $(lsblk -lnpo PATH "$DEV" | tail -n +2); do umount "$p" 2>/dev/null || true; done
for p in $(lsblk -lnpo PATH,TYPE "$DEV" | awk '$2=="crypt"{print $1}'); do cryptsetup close "$p" 2>/dev/null || true; done
for p in $(lsblk -lnpo PATH "$DEV" | tail -n +2); do wipefs -aq "$p" 2>/dev/null || true; done
wipefs -aq "$DEV"
if [[ $DATA_SIZE == 0 ]]; then
  parted -s -a optimal "$DEV" mklabel gpt mkpart VIBE 1MiB 100%
else
  parted -s -a optimal "$DEV" mklabel gpt mkpart "$DATA_LABEL" 1MiB "${DS_G}GiB" set 1 msftdata on mkpart VIBE "${DS_G}GiB" 100%
fi
udevadm settle
PARTS=(); for _ in $(seq 20); do mapfile -t PARTS < <(lsblk -lnpo PATH "$DEV" | tail -n +2); (( ${#PARTS[@]} == ($([[ $DATA_SIZE == 0 ]] && echo 1 || echo 2)) )) && break; sleep 0.5; done
if [[ $DATA_SIZE == 0 ]]; then P_VIBE=${PARTS[0]}; else P_DATA=${PARTS[0]}; P_VIBE=${PARTS[1]}; fi

if [[ $DATA_SIZE != 0 ]]; then
  info "$DATA_LABEL → exFAT"
  mkfs.exfat -L "$DATA_LABEL" "$P_DATA" >/dev/null
fi

if (( ENCRYPT )); then
  echo
  echo "  🔒 $(m "Ora scegli la password del disco (due volte)." "Now choose the disk password (twice).")"
  echo "     $(m "Sceglila lunga (es. 4-5 parole). Se la perdi, il contenuto di VIBE è irrecuperabile." "Make it long (e.g. 4-5 words). If you lose it, the content of VIBE is unrecoverable.")"
  cryptsetup luksFormat -q --type luks2 --label VIBE --verify-passphrase "$P_VIBE"
  echo "  $(m "Ancora una volta per aprirla:" "Once more to open it:")"
  cryptsetup open "$P_VIBE" "$MAPPER"
  FS_DEV=/dev/mapper/$MAPPER
else
  FS_DEV=$P_VIBE
fi
info "VIBE → ext4"
mkfs.ext4 -q -L VIBE -m 0 "$FS_DEV"

# ─────────────── 6. folders and files ───────────────
title "5. $(m "Cartelle e file di vibedrive" "vibedrive folders and files")"
MNT=$(mktemp -d); mount "$FS_DEV" "$MNT"
mkdir -p "$MNT"/{home,projects,vibedrive/{logs,image}}
# copy the distribution (this repository) onto the disk, without git metadata
tar -C "$SCRIPT_DIR" --exclude=.git --exclude=.github --exclude='vibedrive/logs/*' --exclude='vibedrive/image/*' -cf - . | tar -C "$MNT" -xf -
cat > "$MNT/vibedrive/config.env" <<EOF
# vibedrive disk configuration (written by prepare-disk.sh on $(date +%F))
DATA_LABEL=$([[ $DATA_SIZE == 0 ]] && echo "" || echo "$DATA_LABEL")
ENCRYPTED=$ENCRYPT
EOF
chown -R "$OWNER_UID:$OWNER_GID" "$MNT"
chown root:root "$MNT/lost+found"
umount "$MNT"; rmdir "$MNT"; MNT=""
(( ENCRYPT )) && cryptsetup close "$MAPPER"

if [[ $DATA_SIZE != 0 ]]; then
  MNT=$(mktemp -d); mount -o "uid=$OWNER_UID,gid=$OWNER_GID" "$P_DATA" "$MNT"
  mkdir -p "$MNT/$(m scambio exchange)"
  cp "$SCRIPT_DIR/README.md" "$MNT/README-vibedrive.md" 2>/dev/null || true
  [[ $VD_LANG == it ]] && cp "$SCRIPT_DIR/README.it.md" "$MNT/LEGGIMI-vibedrive.md" 2>/dev/null || true
  umount "$MNT"; rmdir "$MNT"; MNT=""
fi

title "✅ $(m "Disco pronto" "Disk ready")"
lsblk -o NAME,SIZE,FSTYPE,LABEL "$DEV" | sed 's/^/  /'
echo
echo "  $(m "Ora: stacca e ricollega il disco, apri VIBE dal file manager (chiede la password)," "Next: unplug and replug the disk, open VIBE from your file manager (it asks for the password),")"
echo "  $(m "poi lancia ./setup-host.sh dalla cartella VIBE." "then run ./setup-host.sh from the VIBE folder.")"

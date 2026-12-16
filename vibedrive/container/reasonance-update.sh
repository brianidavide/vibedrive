#!/usr/bin/env bash
# reasonance-update.sh [--force]
# Keeps Reasonance on the disk (~/.local/bin/reasonance, first in PATH) at the latest release, like the AI CLIs.
# The menu runs it in the background at every start once Reasonance is on the disk, and in the foreground the
# first time Reasonance is opened. The image keeps its own copy (/usr/bin/reasonance) with the libraries it needs:
# that copy is used when the disk has none (first start offline).
#
# A new version is installed only if its minisign signature checks out against Reasonance's release key (the same
# key the app's own updater uses) and its libraries are all in the image; otherwise the current one stays.
# The previous version is kept for ⚙ Maintenance → roll back.
#
# Exit codes: 0 up to date or updated, 1 could not check or download (offline: not reported),
#             2 refused (bad signature or missing libraries: reported in the menu), 3 on hold after a rollback.
set -uo pipefail

MANIFEST=https://github.com/RSNNC/reasonance-build/releases/latest/download/latest.json
URL_PREFIX=https://github.com/RSNNC/reasonance-build/releases/download/
PUBKEY=RWS9iMBoiokCIqsqxtOjgFNoDPq9LcaYmffZXBf53ov72i7izw1r1GnC
BIN="$HOME/.local/bin/reasonance"
DIR="$HOME/.local/state/vibedrive/reasonance"   # version, previous version, changes, log, lock
FORCE=0; [[ ${1:-} == --force ]] && FORCE=1

mkdir -p "$DIR" "$(dirname "$BIN")"
exec 9>"$DIR/lock"
flock -w 900 9 || exit 1          # another window is updating: wait for it, then find it up to date
exec >>"$DIR/update.log" 2>&1
log() { echo "$(date '+%F %T') $*"; }
refuse() { log "REFUSED: $*"; echo "FAILED $*" > "$DIR/changes"; exit 2; }   # refuse <signature|libraries|manifest> [version] [detail…]
(( $(wc -l < "$DIR/update.log") > 400 )) && { tail -n 200 "$DIR/update.log" > "$DIR/update.log.tmp"; cat "$DIR/update.log.tmp" > "$DIR/update.log"; rm -f "$DIR/update.log.tmp"; }

if (( ! FORCE )) && [[ $(cat "$DIR/hold" 2>/dev/null) == "$(date +%F)" ]]; then exit 3; fi
rm -f "$DIR/hold"

rm -rf "$DIR"/tmp.* 2>/dev/null   # leftovers of a download cut short (window closed); we hold the lock
T=$(mktemp -d "$DIR/tmp.XXXXXX"); trap 'rm -rf "$T"' EXIT

hex() { base64 -d 2>/dev/null | od -An -v -tx1 | tr -d ' \n'; }
unhex() { printf '%b' "$(sed 's/../\\x&/g')"; }

# minisign_ok file sigfile: minisign signature (prehashed Ed25519, as Tauri makes them) by PUBKEY, global signature too
minisign_ok() {
  local f=$1 s=$2 pk sg tc
  pk=$(hex <<<"$PUBKEY"); sg=$(sed -n 2p "$s" | hex)
  [[ ${#pk} == 84 && ${pk:0:4} == 4564 ]] || return 1            # "Ed" + key id (8) + key (32)
  [[ ${#sg} == 148 && ${sg:0:4} == 4544 ]] || return 1           # "ED" (BLAKE2b-prehashed) + key id + signature (64)
  [[ ${sg:4:16} == "${pk:4:16}" ]] || return 1                   # signed with this key
  printf '302a300506032b6570032100%s' "${pk:20}" | unhex > "$T/pub.der"
  printf '%s' "${sg:20}" | unhex > "$T/sig"
  b2sum -l 512 "$f" | cut -d' ' -f1 | unhex > "$T/hash"
  openssl pkeyutl -verify -pubin -inkey "$T/pub.der" -keyform DER -rawin -in "$T/hash" -sigfile "$T/sig" >/dev/null 2>&1 || return 1
  tc=$(sed -n 3p "$s"); [[ $tc == "trusted comment: "* ]] || return 1; tc=${tc#trusted comment: }
  { cat "$T/sig"; printf '%s' "$tc"; } > "$T/gmsg"
  sed -n 4p "$s" | base64 -d > "$T/gsig" 2>/dev/null
  openssl pkeyutl -verify -pubin -inkey "$T/pub.der" -keyform DER -rawin -in "$T/gmsg" -sigfile "$T/gsig" >/dev/null 2>&1
}

curl -fsSL -m 15 "$MANIFEST" -o "$T/latest.json" || { log "offline or GitHub unreachable"; exit 1; }
ver=$(jq -r '.version // empty' "$T/latest.json"); url=$(jq -r '.url // empty' "$T/latest.json")
jq -r '.signature // empty' "$T/latest.json" > "$T/latest.sig"
[[ $ver =~ ^[0-9][0-9A-Za-z.+-]*$ && $url == "$URL_PREFIX"* && -s $T/latest.sig ]] || refuse manifest

if [[ -x $BIN ]] && minisign_ok "$BIN" "$T/latest.sig"; then   # already this version (also if the app updated itself)
  [[ $(cat "$DIR/version" 2>/dev/null) == "$ver" ]] || echo "$ver" > "$DIR/version"
  exit 0
fi

log "downloading $ver"
curl -fL --retry 2 -m 900 --max-filesize 500000000 -s "$url" -o "$T/reasonance" || { log "download failed"; exit 1; }
minisign_ok "$T/reasonance" "$T/latest.sig" || refuse signature "$ver"
chmod 755 "$T/reasonance"
missing=$(ldd "$T/reasonance" 2>/dev/null | awk '/not found/ {print $1}' | paste -sd ' ')
[[ -z $missing ]] || refuse libraries "$ver" "$missing"

old=""; [[ -x $BIN ]] && old=$(cat "$DIR/version" 2>/dev/null || echo "?")
if [[ -x $BIN ]]; then   # keep the previous one (hard link: a running Reasonance keeps working, nothing is copied)
  ln -f "$BIN" "$DIR/reasonance.prev" && echo "$old" > "$DIR/version.prev"
fi
mv -f "$T/reasonance" "$BIN"      # same filesystem: atomic
echo "$ver" > "$DIR/version"
if [[ $old == "$ver" ]]; then : > "$DIR/changes"; else echo "Reasonance ${old:-—} → $ver" > "$DIR/changes"; fi
log "installed $ver (was ${old:-none})"
exit 0

#!/usr/bin/env bash
# spazio.sh [--elenca] [--si]
# ⚙ Maintenance → Free up space. Removes ONLY what can be rebuilt or is already saved elsewhere:
#   1. build folders marked as cache (a CACHEDIR.TAG inside, e.g. Rust's target/) untouched for 14 days;
#   2. download caches in the home: npm, pip, uv, go (each tool's own clean command);
#   3. git worktrees with nothing unsaved, whose last commit is on GitHub, untouched for 7 days and not in use.
# Anything else (screenshots, tests, videos, conversations, files git doesn't know) is never touched: whether
# they still matter is the project's business, not vibedrive's.
# First it lists what it found and how much space it would free, then it asks. Nothing is removed without a yes.
#   --elenca  only list (nothing is removed)
#   --si      don't ask (tests)
# Environment: VIBEDRIVE_SPAZIO_ROOT (default /workspace) = where the projects are.
set -uo pipefail

ROOT=${VIBEDRIVE_SPAZIO_ROOT:-/workspace}
BUILD_DAYS=14; WT_DAYS=7
LIST_ONLY=0; YES=0
for a in "$@"; do case $a in --elenca) LIST_ONLY=1 ;; --si) YES=1 ;; esac; done
case "${VIBEDRIVE_LANG:-${LANG:-en}}" in it*) VD_LANG=it ;; *) VD_LANG=en ;; esac
m() { if [[ $VD_LANG == it ]]; then printf '%s' "$1"; else printf '%s' "$2"; fi; }
STATE="$HOME/.local/state/vibedrive"; mkdir -p "$STATE"; LOG="$STATE/spazio.log"
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
log() { echo "$(date '+%F %T') $*" >> "$LOG"; }
mb() { du -s --block-size=1M -- "$1" 2>/dev/null | cut -f1; }
human() { awk -v m="${1:-0}" 'BEGIN{ if (m >= 1024) printf "%.1f GB", m/1024; else printf "%d MB", m }'; }
recent() { [[ -n $(find "$1" -newermt "$2 days ago" -print -quit 2>/dev/null) ]]; }   # recent dir days: anything changed lately?
in_use() { local p; for p in /proc/[0-9]*/cwd; do [[ $(readlink "$p" 2>/dev/null)/ == "$1"/* ]] && return 0; done; return 1; }
gum_ok() { command -v gum >/dev/null 2>&1 && [[ -t 0 ]]; }
say() { if gum_ok; then gum style "$@"; else printf '%s\n' "${@: -1}"; fi; }

# ── 1. build folders (CACHEDIR.TAG = "this folder is a cache", https://bford.info/cachedir/) ──
scan_builds() {
  find "$ROOT" -xdev \( -name .git -o -name node_modules \) -prune -o -name CACHEDIR.TAG -type f -print 2>/dev/null |
  while IFS= read -r tag; do
    local d; d=$(dirname "$tag")
    [[ $d == "$HOME"* || $d == "$ROOT" ]] && continue
    grep -qs '^Signature: 8a477f597d28d172789f06886806bc55' "$tag" || continue   # the standard says the file starts so
    [[ -f $d/pyvenv.cfg ]] && continue          # a Python venv may hold packages installed by hand: not a pure cache
    recent "$d" "$BUILD_DAYS" && continue
    in_use "$d" && continue
    printf '%s\t%s\n' "$(mb "$d")" "$d"
  done > "$WORK/builds"
  # a cache folder inside another one is counted once
  sort -t$'\t' -k2 "$WORK/builds" | awk -F'\t' 'prev == "" || index($2, prev "/") != 1 { print; prev = $2 }' > "$WORK/builds.top"
}

# ── 2. download caches in the home ──
CACHE_IDS=(npm pip uv go)
cache_dir() { case $1 in
  npm) echo "$HOME/.npm/_cacache" ;; pip) echo "$HOME/.cache/pip" ;;
  uv) echo "$HOME/.cache/uv" ;; go) echo "$HOME/.cache/go-build" ;; esac; }
cache_clean() { case $1 in
  npm) npm cache clean --force ;; pip) pip cache purge ;;
  uv) uv cache clean ;; go) go clean -cache ;; esac; }
scan_caches() {
  : > "$WORK/caches"
  local id d; for id in "${CACHE_IDS[@]}"; do
    d=$(cache_dir "$id"); [[ -d $d ]] || continue
    command -v "$id" >/dev/null 2>&1 || continue          # clean only with the tool's own command
    printf '%s\t%s\t%s\n' "$(mb "$d")" "$id" "$d" >> "$WORK/caches"
  done
}

# ── 3. git worktrees ──
lock_holder_alive() {  # the lock reason written by Claude Code names its pid: a dead pid means a stale lock
  local reason=$1 pid; pid=$(sed -n 's/.*(pid \([0-9]*\).*/\1/p' <<<"$reason")
  [[ -z $pid ]] && return 0          # a lock without a pid was put there by a person: respect it
  kill -0 "$pid" 2>/dev/null
}
# Removing a worktree also removes the files git ignores in it: keep it if some of them may be data found nowhere
# else (local databases, wrangler state, env files with secrets).
has_local_data() {
  git -C "$1" ls-files --others --ignored --exclude-standard --directory 2>/dev/null |
    grep -qE '(^|/)(\.wrangler|\.env[^/]*|\.dev\.vars|[^/]+\.(sqlite3?|db))/?$'
}
judge_worktree() {  # judge_worktree repo worktree lock-reason → removable (wts) or kept with the reason (wts.kept)
  local repo=$1 w=$2 locked=$3 why="" head
  head=$(git -C "$w" rev-parse --verify -q HEAD 2>/dev/null)
  if [[ -z $head ]]; then why=broken          # git can't read this copy: leave it to a person
  elif [[ -n $locked ]] && lock_holder_alive "$locked"; then why=locked
  elif [[ -n $(git -C "$w" status --porcelain 2>/dev/null) ]]; then why=unsaved
  elif [[ -z $(git -C "$repo" branch -r --contains "$head" 2>/dev/null) ]]; then why=not-on-github
  elif has_local_data "$w"; then why=local-data
  elif recent "$w" "$WT_DAYS"; then why=recent
  elif in_use "$w"; then why=in-use; fi
  if [[ -z $why ]]; then printf '%s\t%s\t%s\t%s\n' "$(mb "$w")" "$repo" "$w" "${locked:+locked}" >> "$WORK/wts"
  else printf '%s\t%s\n' "$why" "$w" >> "$WORK/wts.kept"; fi
}
scan_worktrees() {
  : > "$WORK/wts"; : > "$WORK/wts.kept"
  local repo
  while IFS= read -r g; do
    repo=$(dirname "$g")
    git -C "$repo" rev-parse --git-dir >/dev/null 2>&1 || continue
    [[ $(git -C "$repo" worktree list --porcelain 2>/dev/null | grep -c '^worktree ') -gt 1 ]] || continue
    if ! GIT_TERMINAL_PROMPT=0 timeout 60 git -C "$repo" fetch --quiet --prune 2>/dev/null; then   # fresh view of what is on GitHub
      echo "$repo" >> "$WORK/wts.nofetch"; continue
    fi
    local w="" locked="" line
    while IFS= read -r line; do
      case $line in
        "worktree "*) w=${line#worktree }; locked="" ;;
        locked*) locked=${line#locked}; locked=${locked# }; [[ -n $locked ]] || locked="(no reason)" ;;
        "") [[ -n $w && $w != "$repo" && -d $w ]] && judge_worktree "$repo" "$w" "$locked"; w="" ;;
      esac
    done < <(git -C "$repo" worktree list --porcelain 2>/dev/null; echo)
  done < <(find "$ROOT" -xdev -maxdepth 5 \( -name node_modules -o -path '*/.claude/worktrees' \) -prune -o -name .git -type d -print 2>/dev/null)
}

sum() { awk -F'\t' '{ s += $1 } END { print s + 0 }' "$1"; }

# ── scan ──
scan_all() { scan_builds; scan_caches; scan_worktrees; }
if gum_ok; then
  export -f scan_all scan_builds scan_caches scan_worktrees judge_worktree has_local_data cache_dir lock_holder_alive mb recent in_use
  export ROOT BUILD_DAYS WT_DAYS WORK HOME
  CACHE_IDS_S="${CACHE_IDS[*]}"; export CACHE_IDS_S
  gum spin --title "$(m "Cerco cosa si può togliere senza danni (può durare qualche minuto)…" "Looking for what can go without harm (may take a few minutes)…")" -- \
    bash -c 'CACHE_IDS=($CACHE_IDS_S); scan_all'
else
  scan_all
fi

B=$(sum "$WORK/builds.top"); C=$(sum "$WORK/caches"); W=$(sum "$WORK/wts")
nb=$(wc -l < "$WORK/builds.top"); nc=$(wc -l < "$WORK/caches"); nw=$(wc -l < "$WORK/wts")

echo
say --bold "$(m "Si può togliere senza perdere niente:" "Can go without losing anything:")"
printf '  %-11s %3d  %s\n' "$(human "$B")" "$nb" "$(m "cartelle di build (si ricreano alla prossima compilazione, più lenta)" "build folders (rebuilt by the next, slower, build)")"
while IFS=$'\t' read -r s d; do printf '      %-9s %s\n' "$(human "$s")" "${d#"$ROOT"/}"; done < "$WORK/builds.top"
printf '  %-11s %3d  %s\n' "$(human "$C")" "$nc" "$(m "cache di download (npm, pip, uv, go: si riscaricano quando servono)" "download caches (npm, pip, uv, go: downloaded again when needed)")"
printf '  %-11s %3d  %s\n' "$(human "$W")" "$nw" "$(m "copie di lavoro git (worktree) già salvate su GitHub e ferme da $WT_DAYS giorni" "git working copies (worktrees) already on GitHub and idle for $WT_DAYS days")"
while IFS=$'\t' read -r s r w l; do printf '      %-9s %s\n' "$(human "$s")" "${w#"$ROOT"/}"; done < "$WORK/wts"
if [[ -s $WORK/wts.kept || -s $WORK/wts.nofetch ]]; then
  echo
  say "$(m "Copie di lavoro tenute: $(grep -c unsaved "$WORK/wts.kept") con modifiche non salvate, $(grep -c not-on-github "$WORK/wts.kept") non ancora su GitHub, $(grep -c local-data "$WORK/wts.kept") con dati locali (database, .env, .wrangler), $(grep -cE 'recent|in-use|locked' "$WORK/wts.kept") in uso o recenti$( [[ -s $WORK/wts.nofetch ]] && echo ", più quelle di $(wc -l < "$WORK/wts.nofetch") progetti che non ho potuto confrontare con GitHub")." \
                 "Working copies kept: $(grep -c unsaved "$WORK/wts.kept") with unsaved changes, $(grep -c not-on-github "$WORK/wts.kept") not on GitHub yet, $(grep -c local-data "$WORK/wts.kept") with local data (databases, .env, .wrangler), $(grep -cE 'recent|in-use|locked' "$WORK/wts.kept") in use or recent$( [[ -s $WORK/wts.nofetch ]] && echo ", plus those of $(wc -l < "$WORK/wts.nofetch") projects I couldn't compare with GitHub").")"
fi
echo
say "$(m "Non tocco mai screenshot, video, prove, conversazioni né file che git non conosce: se servono ancora lo decide il progetto." "I never touch screenshots, videos, tests, conversations or files git doesn't know: whether they still matter is up to the project.")"

(( B + C + W == 0 )) && { echo; say "$(m "Niente da togliere." "Nothing to remove.")"; exit 0; }
(( LIST_ONLY )) && exit 0

# ── choose and confirm ──
labels=(); (( nb )) && labels+=("$(m "Cartelle di build" "Build folders") ($(human "$B"))")
(( nc )) && labels+=("$(m "Cache di download" "Download caches") ($(human "$C"))")
(( nw )) && labels+=("$(m "Copie di lavoro (worktree)" "Working copies (worktrees)") ($(human "$W"))")
if (( YES )); then chosen=$(printf '%s\n' "${labels[@]}")
else
  echo
  sel=(); for l in "${labels[@]}"; do sel+=(--selected "$l"); done
  chosen=$(gum choose --no-limit "${sel[@]}" --header "$(m "Cosa tolgo? (TAB o X per togliere/mettere la spunta, INVIO conferma, Esc annulla)" "What should I remove? (TAB or X to toggle, ENTER to confirm, Esc to cancel)")" "${labels[@]}") || exit 0
  [[ -n $chosen ]] || exit 0
  gum confirm --affirmative "$(m "Sì, togli" "Yes, remove")" --negative "No" "$(m "Confermi? Non si può annullare." "Sure? It can't be undone.")" || exit 0
fi

before=$(df -BM --output=avail "$ROOT" | tail -1 | tr -dc 0-9)
log "start: $(tr '\n' ';' <<<"$chosen")"
if grep -q "$(m "Cartelle di build" "Build folders")" <<<"$chosen"; then
  while IFS=$'\t' read -r s d; do
    # check again right before removing: a build may have started since the scan
    [[ -f $d/CACHEDIR.TAG ]] && ! recent "$d" "$BUILD_DAYS" && ! in_use "$d" || { log "skip build (changed) $d"; continue; }
    rm -rf --one-file-system -- "$d" && log "removed build $d ($s MB)"
  done < "$WORK/builds.top"
fi
if grep -q "$(m "Cache di download" "Download caches")" <<<"$chosen"; then
  while IFS=$'\t' read -r s id d; do cache_clean "$id" >/dev/null 2>&1 && log "cleaned cache $id ($s MB)" || log "cache $id: clean failed"; done < "$WORK/caches"
fi
if grep -q "$(m "Copie di lavoro" "Working copies")" <<<"$chosen"; then
  while IFS=$'\t' read -r s repo w locked; do
    [[ -z $(git -C "$w" status --porcelain 2>/dev/null) ]] && ! has_local_data "$w" && ! in_use "$w" || { log "skip worktree (changed) $w"; continue; }
    [[ -n $locked ]] && git -C "$repo" worktree unlock "$w" 2>/dev/null
    # no --force: git itself refuses if anything unsaved appeared in the meantime
    if git -C "$repo" worktree remove "$w" 2>>"$LOG"; then log "removed worktree $w ($s MB)"; else log "worktree kept (git refused) $w"; fi
  done < "$WORK/wts"
fi
after=$(df -BM --output=avail "$ROOT" | tail -1 | tr -dc 0-9)
log "done: freed $(( after - before )) MB"
echo; say --bold "$(m "Fatto: liberati $(human $(( after - before )))." "Done: freed $(human $(( after - before ))).")"
say "$(m "Cosa è stato tolto: $LOG" "What was removed: $LOG")"

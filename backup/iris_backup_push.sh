#!/usr/bin/env bash
#
# iris_backup_push.sh   (runs on the EC2 host, for the NON-container IRIS in /usr/irissys only)
#
# External backup (freeze / copy / thaw) of the host IRIS instance, PUSHED to the Mac through a reverse
# SSH tunnel (the Mac opens "ssh -R 2222:localhost:22" to the EC2, see deploy-backup.sh). The containers
# (dev/prod) are NOT concerned.
#
# Flow (same idea as zenetude "version 3": the freeze only lasts the time of a LOCAL copy):
#   1. checks: tunnel/SSH to the Mac, free space on both sides, cpf parsing   (nothing frozen yet)
#   2. iris freeze
#   3. local copy to <STAGE_ROOT>/<date>.partial, bounded by FREEZE_MAX seconds
#   4. iris thaw (always executed, even on error: trap EXIT)
#   5. local copy of the journals written during the freeze
#   6. push of the whole directory to the Mac, OUT of the freeze (PUSH_RETRIES attempts)
#   7. commit on the Mac (<date>.partial -> <date>, LAST_SUCCESS, retention RETENTION_COUNT)
#   8. local cleanup (the staging copy is removed once pushed; kept if the push failed: exit code 3)
#
# IRIS authentication: "iris freeze" needs an IRIS login on this instance (OS authentication is off).
# Either enable OS-based authentication for %Service_Console, or put a dedicated IRIS user in
# $CRED_FILE (mode 600):   IRIS_BACKUP_USER=...   IRIS_BACKUP_PASSWORD=...
#
# Usage: ./iris_backup_push.sh            full backup
#        DRY_RUN=1 ./iris_backup_push.sh  checks and report only: nothing is frozen, copied or deleted

set -Eeuo pipefail

### Configuration ##############################################################
REMOTE_HOST="${REMOTE_HOST:-localhost}"          # the end of the reverse tunnel, on the EC2
REMOTE_PORT="${REMOTE_PORT:-2222}"
REMOTE_USER="${REMOTE_USER:-guilbaud}"           # user of the Mac
REMOTE_DEST="${REMOTE_DEST:-/Users/guilbaud/backup/iris-aws}"   # absolute path on the Mac (must match the receiver)
SSH_KEY="${SSH_KEY:-$HOME/.ssh/id_backup_mac}"

IRIS_INSTANCE="${IRIS_INSTANCE:-IRIS}"
IRIS_HOME="${IRIS_HOME:-/usr/irissys}"
IRIS_OS_USER="${IRIS_OS_USER:-ubuntu}"           # OS owner of the instance
EXCLUDE_DBS="${EXCLUDE_DBS-IRISTEMP IRISLOCALDATA IRISLIB ENSLIB}"   # temporary + read-only databases (empty = all)
CRED_FILE="${CRED_FILE:-$HOME/.iris_backup_credentials}"

STAGE_ROOT="${STAGE_ROOT:-$HOME/iris-backup/stage}"
FREEZE_MAX="${FREEZE_MAX:-480}"                  # seconds; IRIS suspends everything after its freeze timeout (600 s)
RETENTION_COUNT="${RETENTION_COUNT:-3}"          # backups kept on the Mac
PUSH_RETRIES="${PUSH_RETRIES:-3}"
BWLIMIT="${BWLIMIT:-0}"                          # KB/s, 0 = unlimited
DRY_RUN="${DRY_RUN:-0}"
LOG="${LOG:-$HOME/iris-backup/iris_backup.log}"
LOCK="${LOCK:-$HOME/iris-backup/.iris_backup.lock}"
################################################################################

mkdir -p "$(dirname "$LOG")" "$STAGE_ROOT"

# HostKeyAlias: the tunnel end is always "localhost:2222", do not mix it with other known_hosts entries
SSH_OPTS=(-i "$SSH_KEY" -p "$REMOTE_PORT" -o BatchMode=yes -o ConnectTimeout=15
          -o ServerAliveInterval=15 -o ServerAliveCountMax=4
          -o HostKeyAlias=mac-backup -o StrictHostKeyChecking=accept-new -o IdentitiesOnly=yes)
SSH=(ssh "${SSH_OPTS[@]}" "${REMOTE_USER}@${REMOTE_HOST}")
RSYNC_PUSH=(rsync -a --whole-file --numeric-ids --bwlimit="$BWLIMIT" -e "ssh ${SSH_OPTS[*]}")

if [[ "$(id -un)" == "$IRIS_OS_USER" ]]; then SUDO=""; else SUDO="sudo -n -u $IRIS_OS_USER"; fi

STAMP="$(date +%F_%H%M%S)"
STAGE_PARTIAL="$STAGE_ROOT/$STAMP.partial"
STAGE_FINAL="$STAGE_ROOT/$STAMP"
FROZEN=0
log() { printf '%s [%s] %s\n' "$(date '+%F %T')" "$$" "$*" | tee -a "$LOG" >&2; }

exec 9>"$LOCK"
flock -n 9 || { log "A backup is already running, abort."; exit 1; }

# iris <freeze|thaw>: feeds the IRIS login on stdin when a credentials file exists
iris_cmd() {
  local verb="$1"; shift
  if [[ -r "$CRED_FILE" ]]; then
    # shellcheck disable=SC1090
    ( source "$CRED_FILE"; printf '%s\n%s\n' "$IRIS_BACKUP_USER" "$IRIS_BACKUP_PASSWORD" \
        | $SUDO "$IRIS_HOME/bin/iris" "$verb" "$IRIS_INSTANCE" "$@" ) 2>&1 | tee -a "$LOG"
  else
    $SUDO "$IRIS_HOME/bin/iris" "$verb" "$IRIS_INSTANCE" "$@" </dev/null 2>&1 | tee -a "$LOG"
  fi
  return "${PIPESTATUS[0]}"
}

thaw() {
  if (( FROZEN )); then
    log "THAW IRIS..."
    if iris_cmd thaw; then FROZEN=0; log "IRIS thawed."
    else log "!!! THAW FAILED: IMMEDIATE manual action required (iris thaw $IRIS_INSTANCE) !!!"; return 1; fi
  fi
}
trap 'rc=$?; thaw || rc=2; log "End (code $rc)"; exit $rc' EXIT
trap 'log "Error line $LINENO"' ERR

### 1. Checks, BEFORE freezing anything ########################################
log "SSH test to ${REMOTE_USER}@${REMOTE_HOST}:${REMOTE_PORT} (reverse tunnel to the Mac)"
AVAIL="$("${SSH[@]}" check)" || { log "The Mac is not reachable (tunnel down? Mac asleep?), nothing frozen, abort."; exit 1; }

CPF="$IRIS_HOME/iris.cpf"
log "Reading $CPF"
mapfile -t DB_DIRS < <(awk -v excl=" $EXCLUDE_DBS " '
  /^\[/ {s=($0=="[Databases]"); next}
  s && /=/ {n=toupper(substr($0,1,index($0,"=")-1)); split(substr($0,index($0,"=")+1),b,",")
            if (b[2]!="") next
            if (index(toupper(excl), " " n " ")) next
            print b[1]}' "$CPF" | sort -u)
mapfile -t JRN_DIRS < <(awk -F= '
  /^\[/ {s=($0=="[Journal]"); next}
  s && ($1=="CurrentDirectory" || $1=="AlternateDirectory") && $2!="" {print $2}' "$CPF" | sort -u)
WIJ_DIR="$(awk -F= '/^\[/ {s=($0=="[config]"); next} s && $1=="wijdir" {print $2}' "$CPF")"
WIJ_FILE="${WIJ_DIR:-$IRIS_HOME/mgr}/IRIS.WIJ"; WIJ_FILE="${WIJ_FILE//\/\//\/}"

(( ${#DB_DIRS[@]} )) || { log "No database found in the cpf"; exit 1; }
(( ${#JRN_DIRS[@]} )) || { log "No journal directory found in the cpf"; exit 1; }
log "Excluded databases: ${EXCLUDE_DBS:-none}"
log "Databases: ${DB_DIRS[*]}"; log "Journals: ${JRN_DIRS[*]}"; log "WIJ: $WIJ_FILE"

SRC_PATHS=("$WIJ_FILE" "$CPF")
for d in "${DB_DIRS[@]}"; do SRC_PATHS+=("${d%/}/IRIS.DAT"); done
for d in "${JRN_DIRS[@]}"; do SRC_PATHS+=("${d%/}"); done
NEED="$(du -sbc "${SRC_PATHS[@]}" | tail -1 | cut -f1)"
LOCAL_AVAIL="$(df -B1 --output=avail "$STAGE_ROOT" | tail -1 | tr -d ' ')"
log "Needed: $((NEED / 1048576)) MB; free on the Mac: $((AVAIL / 1048576)) MB; free for staging here: $((LOCAL_AVAIL / 1048576)) MB"
(( AVAIL > NEED )) || { log "Not enough space on the Mac, abort (nothing frozen)."; exit 1; }
(( LOCAL_AVAIL > 2 * NEED )) || { log "Not enough space for the local staging copy, abort (nothing frozen)."; exit 1; }

if (( DRY_RUN )); then
  for p in "${SRC_PATHS[@]}"; do log "  $p ($(du -sh "$p" 2>/dev/null | cut -f1))"; done
  [[ -r "$CRED_FILE" ]] && log "IRIS credentials file: $CRED_FILE (present)" \
                        || log "IRIS credentials file: absent -> OS-based authentication will be required by 'iris freeze'"
  log "DRY_RUN done: $((NEED / 1048576)) MB to back up. Run without DRY_RUN to back up."
  exit 0
fi

# Remove staging leftovers of an interrupted run, then prepare the Mac side
find "$STAGE_ROOT" -maxdepth 1 -name '*.partial' -exec rm -rf {} +
mkdir -p "$STAGE_PARTIAL"/{databases,journals,wij,cpf}
"${SSH[@]}" begin "$STAMP"

# stage <local path> <subdir> [rsync options]: local copy, absolute tree kept (--relative)
# Run as root: some journal files belong to irisusr (mode 660, written by the journal compression); the copy is handed back to us.
stage() { local src="$1" sub="$2"; shift 2
  sudo -n rsync -a --whole-file --relative --chown="$(id -un):$(id -gn)" "$@" "$src" "$STAGE_PARTIAL/$sub/"; }
stage_journals() { for d in "${JRN_DIRS[@]}"; do stage "${d%/}/" journals --exclude='*.tmp'; done; }

### 2-3. Freeze and bounded local copy #########################################
log "=== FREEZE IRIS ==="
FROZEN=1   # armed before the call: the trap thaws even if the call fails halfway
iris_cmd freeze timeout=$(( FREEZE_MAX + 60 )) || { log "Freeze failed (IRIS login required? see header)"; exit 1; }
T0=$SECONDS
copy_frozen() {
  for d in "${DB_DIRS[@]}"; do stage "${d%/}/IRIS.DAT" databases; done
  stage "$WIJ_FILE" wij
  stage "$CPF" cpf
  stage_journals
}
copy_frozen &
CP=$!
while kill -0 "$CP" 2>/dev/null; do
  if (( SECONDS - T0 > FREEZE_MAX )); then kill "$CP" 2>/dev/null || true; log "Local copy exceeds FREEZE_MAX (${FREEZE_MAX}s): abort and thaw"; exit 1; fi
  sleep 1
done
wait "$CP" || { log "Local copy failed"; exit 1; }

### 4-5. Thaw, then the journals written during the freeze #####################
thaw
log "Freeze duration: $((SECONDS - T0)) s"
stage_journals
mv "$STAGE_PARTIAL" "$STAGE_FINAL"

### 6-7. Push out of the freeze, commit on the Mac ##############################
ok=0
for (( i = 1; i <= PUSH_RETRIES; i++ )); do
  log "Push to the Mac (attempt $i/$PUSH_RETRIES)"
  if "${RSYNC_PUSH[@]}" "$STAGE_FINAL/" "${REMOTE_USER}@${REMOTE_HOST}:${REMOTE_DEST}/$STAMP.partial/"; then ok=1; break; fi
  sleep 30
done
if (( ! ok )); then
  log "PUSH FAILED after $PUSH_RETRIES attempts. The local copy $STAGE_FINAL is valid: push it by hand or run again."
  trap - EXIT; exit 3
fi
"${SSH[@]}" commit "$STAMP" "$RETENTION_COUNT"
rm -rf "$STAGE_FINAL"
log "Backup done: $STAMP on the Mac (kept: $RETENTION_COUNT)"

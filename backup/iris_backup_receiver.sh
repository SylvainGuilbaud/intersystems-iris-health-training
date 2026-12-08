#!/usr/bin/env bash
#
# iris_backup_receiver.sh   (runs on the MAC, as the SSH forced command of the EC2 backup key)
#
# The EC2 pushes its IRIS backup to this Mac through a reverse SSH tunnel. The key of the EC2 is
# restricted in ~/.ssh/authorized_keys with command="<this script>": whatever the EC2 asks for,
# only the few verbs below can run, and rsync can only WRITE under $DEST. The EC2 never gets a shell
# and can never read anything from the Mac.
#
# Verbs (sent by iris_backup_push.sh as the SSH command):
#   check                      create $DEST if needed, check it is writable, print the free bytes
#   begin <stamp>              remove old *.partial, create <stamp>.partial/{databases,journals,wij,cpf}
#   commit <stamp> <keep>      <stamp>.partial -> <stamp>, write LAST_SUCCESS, keep the <keep> newest backups
#   rsync --server ...         receiving side of an rsync push (validated, see below)

set -euo pipefail

DEST="${BACKUP_DEST:-$HOME/backup/iris-aws}"
RSYNC_BIN="${RSYNC_BIN:-}"
if [[ -z "$RSYNC_BIN" ]]; then
  for c in /opt/homebrew/bin/rsync /usr/local/bin/rsync /usr/bin/rsync; do
    [[ -x "$c" ]] && { RSYNC_BIN="$c"; break; }
  done
fi

deny() { echo "iris_backup_receiver: refused: $*" >&2; exit 126; }

CMD="${SSH_ORIGINAL_COMMAND:-}"
[[ -n "$CMD" ]] || deny "no command (interactive shell not allowed)"
read -r -a W <<<"$CMD"

STAMP_RE='^20[0-9]{2}-[0-9]{2}-[0-9]{2}_[0-9]{6}$'

case "${W[0]}" in
  check)
    mkdir -p "$DEST"
    [[ -w "$DEST" ]] || deny "$DEST is not writable"
    df -Pk "$DEST" | awk 'NR==2 {print $4 * 1024}'
    ;;
  begin)
    [[ "${W[1]:-}" =~ $STAMP_RE ]] || deny "bad stamp"
    mkdir -p "$DEST"
    find "$DEST" -maxdepth 1 -name '*.partial' -exec rm -rf {} +
    mkdir -p "$DEST/${W[1]}.partial"/{databases,journals,wij,cpf}
    ;;
  commit)
    [[ "${W[1]:-}" =~ $STAMP_RE ]] || deny "bad stamp"
    [[ "${W[2]:-}" =~ ^[0-9]+$ && "${W[2]}" -ge 1 ]] || deny "bad retention count"
    [[ -d "$DEST/${W[1]}.partial" ]] || deny "no ${W[1]}.partial to commit"
    mv "$DEST/${W[1]}.partial" "$DEST/${W[1]}"
    echo "${W[1]}" > "$DEST/LAST_SUCCESS"
    cd "$DEST"
    { ls -1d 20??-??-??_?????? 2>/dev/null || true; } | sort -r | tail -n +$(( W[2] + 1 )) \
      | while read -r old; do rm -rf -- "$old"; done
    ;;
  rsync)
    # Receiving side only: "rsync --server [options] . <dest>" with a destination under $DEST.
    [[ "${W[1]:-}" == "--server" ]] || deny "only rsync --server is allowed"
    for a in "${W[@]:2}"; do
      case "$a" in
        --sender) deny "reading from the Mac is not allowed" ;;
        --numeric-ids|--whole-file|--no-W|--bwlimit=[0-9]*|--relative|--no-implied-dirs|--partial|--delete|--ignore-errors) ;;
        --*) deny "option not allowed: $a" ;;
        -[a-zA-Z0-9.]*) ;;
        *..*) deny "path with '..' not allowed" ;;
      esac
    done
    last="${W[${#W[@]}-1]}"
    [[ "$last" == "$DEST"/* ]] || deny "destination outside $DEST"
    [[ "$last" != *..* ]] || deny "path with '..' not allowed"
    [[ -n "$RSYNC_BIN" ]] || deny "rsync not found on the Mac"
    exec "$RSYNC_BIN" "${W[@]:1}"
    ;;
  *)
    deny "unknown command: ${W[0]}"
    ;;
esac

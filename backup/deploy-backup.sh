#!/usr/bin/env bash
# Sets up the PUSH backup of the non-container IRIS of the EC2 host to this Mac. Idempotent.
# Run from this Mac. See backup/README.md.
#
# Usage: backup/deploy-backup.sh [stage ...]      stages (default: all but cron), in this order:
#   mac     install the receiver in ~/backup, check Remote Login (sshd) and a recent rsync (brew)
#   key     dedicated key pair on the EC2 (~/.ssh/id_backup_mac), authorized here with a FORCED command
#   ec2     copy iris_backup_push.sh to the EC2 (~/iris-backup)
#   tunnel  launchd agent: reverse SSH tunnel Mac -> EC2 (2222 on the EC2 loopback), restarted if it drops
#   test    DRY_RUN of the backup on the EC2 (nothing frozen)
#   cron    NOT in the default list: nightly cron on the EC2 (CRON_SCHEDULE, default "0 2 * * *" = 02:00 UTC)
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck disable=SC1091
source cloudenv
KEY="$ACCESS_KEY_FILENAME"; KEYABS="$(cd "$(dirname "$KEY")" && pwd)/$(basename "$KEY")"
HOST="$PUBLIC_DNS"; EC2="$CLOUD_USERNAME@$HOST"
SSH=(ssh -i "$KEY" -o ConnectTimeout=15 "$EC2")
RECV="$HOME/backup/iris-backup-receiver.sh"
DEST="$HOME/backup/iris-aws"
LABEL="com.iris-health-training.backup-tunnel"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
PUB_COMMENT="iris-backup-ec2-to-mac"
STAGES=("$@"); [ ${#STAGES[@]} -gt 0 ] || STAGES=(mac key ec2 tunnel test)

stage_mac() {
  echo "== mac"
  mkdir -p "$HOME/backup" "$DEST"
  install -m 700 backup/iris_backup_receiver.sh "$RECV"
  echo "  receiver: $RECV ; destination: $DEST"
  if nc -z -w2 localhost 22; then echo "  Remote Login (sshd): on"
  else echo "  !! Remote Login is OFF: run   sudo systemsetup -setremotelogin on   (or System Settings > General > Sharing)"; fi
  if [ -x /opt/homebrew/bin/rsync ] || [ -x /usr/local/bin/rsync ]; then echo "  rsync (Homebrew): present"
  else echo "  installing rsync 3.x with Homebrew (the macOS rsync is openrsync, protocol 29)"; brew install rsync; fi
}

stage_key() {
  echo "== key"
  "${SSH[@]}" '[ -f ~/.ssh/id_backup_mac ] || ssh-keygen -q -t ed25519 -N "" -C "'"$PUB_COMMENT"'" -f ~/.ssh/id_backup_mac'
  local pub; pub="$("${SSH[@]}" 'cat ~/.ssh/id_backup_mac.pub')"
  mkdir -p ~/.ssh; touch ~/.ssh/authorized_keys; chmod 600 ~/.ssh/authorized_keys
  if grep -q "$PUB_COMMENT" ~/.ssh/authorized_keys; then
    grep -v "$PUB_COMMENT" ~/.ssh/authorized_keys > ~/.ssh/authorized_keys.new; mv ~/.ssh/authorized_keys.new ~/.ssh/authorized_keys; chmod 600 ~/.ssh/authorized_keys
  fi
  # forced command + restrict (no pty, no forwarding) + only from the tunnel (loopback)
  echo "command=\"$RECV\",restrict,from=\"127.0.0.1,::1\" $pub" >> ~/.ssh/authorized_keys
  echo "  EC2 key authorized on this Mac with a forced command (it cannot open a shell nor read files)"
}

stage_ec2() {
  echo "== ec2"
  "${SSH[@]}" 'mkdir -p ~/iris-backup'
  scp -q -i "$KEY" backup/iris_backup_push.sh "$EC2:iris-backup/iris_backup_push.sh"
  "${SSH[@]}" 'chmod 700 ~/iris-backup/iris_backup_push.sh; command -v rsync flock >/dev/null && echo "  rsync/flock present"'
}

stage_tunnel() {
  echo "== tunnel"
  mkdir -p "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
  cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array>
    <string>/usr/bin/ssh</string><string>-N</string>
    <string>-i</string><string>$KEYABS</string>
    <string>-o</string><string>ExitOnForwardFailure=yes</string>
    <string>-o</string><string>ServerAliveInterval=30</string>
    <string>-o</string><string>ServerAliveCountMax=3</string>
    <string>-o</string><string>BatchMode=yes</string>
    <string>-R</string><string>127.0.0.1:2222:localhost:22</string>
    <string>$EC2</string>
  </array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ThrottleInterval</key><integer>30</integer>
  <key>StandardErrorPath</key><string>$HOME/Library/Logs/iris-backup-tunnel.log</string>
</dict></plist>
EOF
  launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
  launchctl bootstrap "gui/$(id -u)" "$PLIST"
  sleep 5
  "${SSH[@]}" 'ss -ltn | grep -q "127.0.0.1:2222" && echo "  tunnel up: 127.0.0.1:2222 listens on the EC2" || echo "  !! tunnel not up yet (see ~/Library/Logs/iris-backup-tunnel.log)"'
}

stage_test() {
  echo "== test (DRY_RUN)"
  "${SSH[@]}" 'DRY_RUN=1 ~/iris-backup/iris_backup_push.sh' 2>&1 | sed 's/^/  /'
}

stage_cron() {
  echo "== cron"
  local sched="${CRON_SCHEDULE:-0 2 * * *}"
  "${SSH[@]}" "( crontab -l 2>/dev/null | grep -v iris_backup_push.sh; echo '$sched \$HOME/iris-backup/iris_backup_push.sh >/dev/null 2>&1' ) | crontab - && crontab -l"
}

for s in "${STAGES[@]}"; do
  case "$s" in mac|key|ec2|tunnel|test|cron) "stage_$s" ;; *) echo "unknown stage: $s" >&2; exit 1 ;; esac
done

#!/usr/bin/env bash
# Automatic renewal of the Let's Encrypt certificates of the AWS host (63-177-72-122.sslip.io, formation.…, pharma.…).
#
# HOW IT WORKS
#   * The certificates live in nginx/letsencrypt (mounted read-only in the nginx container). Each one was obtained by
#     ./sslip-cert.sh with certbot "webroot": certbot writes the HTTP-01 challenge in nginx/certbot-www, which nginx serves on
#     port 80 under /.well-known/acme-challenge/ (see nginx/nginx.conf). The method is stored in nginx/letsencrypt/renewal/*.conf.
#   * `certbot renew` reads those files and renews ONLY the certificates that expire in less than 30 days; otherwise it does
#     nothing. It is therefore safe (and recommended by Let's Encrypt) to run it twice a day.
#   * After the run, nginx is reloaded (nginx -s reload) so that it reads the new files. The paths do not change:
#     live/<name>/fullchain.pem and live/current -> <public host>.
#   * certbot runs in the certbot/certbot Docker image (there is no certbot on the host). Root is needed because
#     nginx/letsencrypt/archive is owned by root: the schedule is a ROOT cron file, /etc/cron.d/iris-certs-renew.
#   * The self-signed fallback certificate of the EC2 name is not renewed (not in renewal/): it is valid 365 days and unused.
#
# USAGE
#   ./renew-certs.sh install      FROM THIS MACHINE: copies this script to the host and installs the cron job
#                                 (03:17 and 15:17 every day, log in /var/log/iris-certs-renew.log) and tests it (--dry-run)
#   ./renew-certs.sh status       FROM THIS MACHINE: expiry date of each certificate, cron job, last log lines
#   ./renew-certs.sh dry-run      FROM THIS MACHINE: certbot renew --dry-run on the host (Let's Encrypt staging, changes nothing)
#   ./renew-certs.sh run          ON THE HOST (what cron runs): renews what must be, then reloads nginx
#   ./renew-certs.sh uninstall    FROM THIS MACHINE: removes the cron job
# Add a new name (new nginx server block): ./sslip-cert.sh <prefix>; it is renewed automatically from then on.
set -euo pipefail

REMOTE_DIR="intersystems-iris-health-training"
CRON_FILE="/etc/cron.d/iris-certs-renew"
LOG="/var/log/iris-certs-renew.log"
NGINX_CONTAINER="iris-health-training-nginx"

ssh_host() { # runs the command given as argument on the AWS host, in the project directory
    # shellcheck disable=SC1091
    source "$(dirname "$0")/cloudenv"
    ssh -i "$(dirname "$0")/$ACCESS_KEY_FILENAME" -o ConnectTimeout=15 "$CLOUD_USERNAME@$PUBLIC_DNS" "cd $REMOTE_DIR && $1"
}

case "${1:-}" in
    run)  # ---- on the host, as root (cron) ----
        cd "$(dirname "$(readlink -f "$0")")"
        echo "== $(date '+%F %T') certbot renew"
        docker run --rm -v "$PWD/nginx/letsencrypt:/etc/letsencrypt" -v "$PWD/nginx/certbot-www:/var/www/certbot" \
            certbot/certbot renew --non-interactive
        docker exec "$NGINX_CONTAINER" nginx -t
        docker exec "$NGINX_CONTAINER" nginx -s reload
        echo "== done"
        ;;
    dry-run)
        ssh_host "sudo docker run --rm -v \$PWD/nginx/letsencrypt:/etc/letsencrypt -v \$PWD/nginx/certbot-www:/var/www/certbot certbot/certbot renew --dry-run --non-interactive 2>&1 | tail -15"
        ;;
    install)
        # shellcheck disable=SC1091
        source "$(dirname "$0")/cloudenv"
        scp -q -i "$(dirname "$0")/$ACCESS_KEY_FILENAME" "$0" "$CLOUD_USERNAME@$PUBLIC_DNS:$REMOTE_DIR/renew-certs.sh"
        ssh_host "chmod +x renew-certs.sh && printf '%s\n' \
'# Renews the Let'\\''s Encrypt certificates (sslip.io) twice a day; certbot acts only below 30 days. See renew-certs.sh.' \
'SHELL=/bin/bash' 'PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin' \
\"17 3,15 * * * root \$PWD/renew-certs.sh run >> $LOG 2>&1\" | sudo tee $CRON_FILE >/dev/null && sudo chmod 644 $CRON_FILE && cat $CRON_FILE"
        echo "-- test (dry-run, Let's Encrypt staging)"
        "$0" dry-run
        ;;
    uninstall)
        ssh_host "sudo rm -f $CRON_FILE && echo 'cron job removed'"
        ;;
    status)
        ssh_host "for d in nginx/letsencrypt/live/*/; do n=\$(basename \$d); sudo test -f \$d/fullchain.pem && printf '%-40s %s\n' \$n \"\$(sudo openssl x509 -in \$d/fullchain.pem -noout -enddate | cut -d= -f2)\"; done
echo '-- cron:'; cat $CRON_FILE 2>/dev/null || echo '(not installed)'
echo '-- log:'; tail -5 $LOG 2>/dev/null || echo '(no run yet)'"
        ;;
    *)
        sed -n '2,/^set /p' "$0" | sed 's/^# \{0,1\}//' | head -n -1
        exit 1 ;;
esac

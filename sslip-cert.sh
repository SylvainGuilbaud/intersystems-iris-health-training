#!/usr/bin/env bash
# HTTPS for a <prefix>.<ip-with-dashes>.sslip.io name on the AWS host (e.g. formation.63-177-72-122.sslip.io):
# gets a Let's Encrypt certificate (certbot webroot, ECDSA) into nginx/letsencrypt, then reloads nginx.
# The nginx server block for the name must exist in nginx/tls.aws.conf (see the "formation" and "pharma" blocks,
# certificate path /etc/letsencrypt/live/<name>/). Renewal is automatic (cron on the host): see ./renew-certs.sh install | status.
#
# Usage: ./sslip-cert.sh [prefix]       e.g. ./sslip-cert.sh formation   (no prefix: 63-177-72-122.sslip.io itself, the public host)
#   Prefix "formation" = Keycloak admin console: https://formation.<ip>.sslip.io/auth/admin/
#   (docker-compose.aws-keycloak.yml: KC_HOSTNAME_ADMIN; nginx block "formation"; deploy: ./deploy-keycloak-aws.sh up)
set -euo pipefail
cd "$(dirname "$0")"
PREFIX="${1:-}"
source cloudenv
IPDASH="$(dig +short "$PUBLIC_DNS" | head -1 | tr . -)"
NAME="${PREFIX:+$PREFIX.}$IPDASH.sslip.io"
REMOTE="intersystems-iris-health-training"
echo "Certificate for $NAME"
ssh -i "$ACCESS_KEY_FILENAME" "$CLOUD_USERNAME@$PUBLIC_DNS" "set -e; cd $REMOTE
sudo docker run --rm -v \$PWD/nginx/letsencrypt:/etc/letsencrypt -v \$PWD/nginx/certbot-www:/var/www/certbot certbot/certbot \
  certonly --webroot -w /var/www/certbot -d $NAME --key-type ecdsa --non-interactive --agree-tos --register-unsafely-without-email
docker exec iris-health-training-nginx nginx -t && docker exec iris-health-training-nginx nginx -s reload"
echo "OK: https://$NAME"

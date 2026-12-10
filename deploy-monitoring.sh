#!/usr/bin/env bash
# Deploys the observability stack (Prometheus, Loki, Alloy, Grafana) next to the two IRIS instances (dev + prod), locally or on the
# AWS host, and registers the application flow metrics in IRIS. See docs/Monitoring-IRIS.md. Idempotent: every stage can be replayed.
#
# Usage: ./deploy-monitoring.sh [--target local|aws] [--dry-run] [stage ...]
# Stages (default: all, in this order):
#   prepare  aws only: copy docker-compose.monitoring.yml, monitoring/ and iris/src/adm/metrics to the host. Both targets:
#            generate monitoring/secrets.env (Grafana admin password) ON the target if it does not exist, validate the compose files
#   up       start prometheus, loki, alloy and grafana (the IRIS containers are NOT touched: --no-deps)
#   iris     load adm.metrics.* in COMMON (visible from every namespace) and AdmSAM.Metrics in %SYS of iris-dev and iris-prod, enable the native interoperability
#            metrics in every interop namespace, create the scheduled task (every minute), register the SAM class with the metrics API
#   verify   metrics endpoints, Prometheus targets and training_* series, Loki, Grafana
# Local target: the IRIS console asks for a login: set IRIS_LOGIN_USER and IRIS_LOGIN_PASSWORD (or you are prompted).
# AWS target: ssh with the key of ./cloudenv; the console of the AWS containers needs no login.
# Grafana is never published: http://localhost:3300 (local) or, on AWS, ssh -L 3300:localhost:3300 (see the end of the output).
set -euo pipefail
cd "$(dirname "$0")"

TARGET=local; DRYRUN=0; STAGES=()
while [ $# -gt 0 ]; do
    case "$1" in
        --target)  TARGET="${2:-}"; shift 2 ;;
        --dry-run) DRYRUN=1; shift ;;
        -h|--help) sed -n '2,/^set /p' "$0" | sed 's/^# \{0,1\}//' | head -n -1; exit 0 ;;
        prepare|up|iris|verify) STAGES+=("$1"); shift ;;
        *) echo "Unknown argument: $1" >&2; exit 1 ;;
    esac
done
case "$TARGET" in local|aws) ;; *) echo "ERROR: --target local|aws" >&2; exit 1 ;; esac
[ ${#STAGES[@]} -gt 0 ] || STAGES=(prepare up iris verify)

# shellcheck disable=SC1091
source .env
N="${IRIS_INSTANCE_NAME:-iris-health-training}"
REMOTE="intersystems-iris-health-training"
GPORT="${GRAFANA_PORT:-3300}"
if [ "$TARGET" = aws ]; then
    # shellcheck disable=SC1091
    source cloudenv
    SSH=(ssh -i "$ACCESS_KEY_FILENAME" -o ConnectTimeout=15 "$CLOUD_USERNAME@$PUBLIC_DNS")
fi

# on_target <label>: runs the bash script read on stdin on the target, from the project directory
on_target() {
    local label="$1" script; script="$(cat)"
    echo "  -> $label"
    if [ "$DRYRUN" = 1 ]; then printf '%s\n' "$script" | sed 's/^/       | /'; return 0; fi
    if [ "$TARGET" = aws ]; then "${SSH[@]}" "cd $REMOTE && bash -s" <<<"$script"; else bash -s <<<"$script"; fi
}
copy() { # <local path> <path relative to the project, on the target>
    [ "$TARGET" = aws ] || return 0
    echo "  -> copy $1 -> $2"
    [ "$DRYRUN" = 1 ] || scp -q -r -i "$ACCESS_KEY_FILENAME" "$1" "$CLOUD_USERNAME@$PUBLIC_DNS:$REMOTE/$2"
}
DC="docker compose -p $N -f docker-compose.yml -f docker-compose.monitoring.yml"

# iris_run <instance dev|prod>: ObjectScript from stdin, run in the COMMON namespace of the container
iris_run() {
    local c="$N-$1" os; os="$(cat)"
    if [ "$DRYRUN" = 1 ]; then echo "  [dry-run] $c: iris session IRIS -U COMMON <<<"; printf '%s\n' "$os" | sed 's/^/       | /'; return 0; fi
    if [ "$TARGET" = local ]; then
        { printf '%s\n%s\n' "$IRIS_LOGIN_USER" "$IRIS_LOGIN_PASSWORD"; printf '%s\n' "$os"; } | docker exec -i "$c" iris session IRIS -U COMMON 2>&1
    else
        printf '%s\n' "$os" | "${SSH[@]}" "docker exec -i $c iris session IRIS -U COMMON" 2>&1
    fi | grep -vE '^$|Node:|Username:|Password:|^[A-Za-z0-9._-]+:[A-Z%]+>$' | sed -E 's/^[A-Za-z0-9._-]+:[A-Z%]+>//' | grep -v '^$' || true
}

for stage in "${STAGES[@]}"; do
    echo "=== [$TARGET] $stage"
    case "$stage" in
    prepare)
        # the host copy only: locally the sources ARE the working tree
        if [ "$TARGET" = aws ]; then on_target "remove stale files on the host" <<<"rm -rf monitoring.new iris/src/adm/metrics iris/src/AdmSAM; mkdir -p iris/src/adm"; fi
        copy docker-compose.monitoring.yml docker-compose.monitoring.yml
        if [ "$TARGET" = aws ]; then   # tar, not scp -r: the local monitoring/secrets.env must never reach the host
            echo "  -> copy monitoring/ -> monitoring.new (without secrets.env)"
            [ "$DRYRUN" = 1 ] || COPYFILE_DISABLE=1 tar -C monitoring --exclude=secrets.env --exclude=.DS_Store -cf - . \
                | "${SSH[@]}" "mkdir -p $REMOTE/monitoring.new && tar -C $REMOTE/monitoring.new -xf -"
        fi
        copy iris/src/adm/metrics iris/src/adm/
        copy iris/src/AdmSAM iris/src/
        on_target "install files, generate the Grafana password, validate the compose files" <<EOT
set -e
if [ -d monitoring.new ]; then
    # copy IN PLACE (same directory and file inodes): the containers bind-mount monitoring/, a mv would leave them on the old copy
    mkdir -p monitoring
    find monitoring -mindepth 1 ! -name secrets.env ! -path 'monitoring/secrets.env' -delete 2>/dev/null || true
    cp -a monitoring.new/. monitoring/
    rm -rf monitoring.new
fi
if [ ! -f monitoring/secrets.env ]; then
    printf 'GF_SECURITY_ADMIN_PASSWORD=%s\n' "\$(openssl rand -base64 24 | tr -d '/+=')" > monitoring/secrets.env
    chmod 600 monitoring/secrets.env
    echo "     monitoring/secrets.env generated"
fi
$DC config --quiet && echo "     compose files valid"
EOT
        ;;
    up)
        on_target "start prometheus loki alloy grafana (IRIS containers untouched)" <<EOT
set -e
$DC pull -q prometheus loki alloy grafana
$DC up -d --no-deps prometheus loki alloy grafana
$DC ps prometheus loki alloy grafana --format 'table {{.Name}}\t{{.Status}}'
EOT
        ;;
    iris)
        if [ "$TARGET" = local ] && [ "$DRYRUN" = 0 ]; then
            if [ -z "${IRIS_LOGIN_USER:-}" ]; then read -r -p "IRIS user: " IRIS_LOGIN_USER; fi
            if [ -z "${IRIS_LOGIN_PASSWORD:-}" ]; then read -r -s -p "IRIS password: " IRIS_LOGIN_PASSWORD; echo; fi
        fi
        for s in dev prod; do
            echo "  -- $N-$s"
            iris_run "$s" <<'EOS'
set sc=$SYSTEM.OBJ.LoadDir("/code/adm/metrics","ck")
write "load: ",$select(sc:"OK",1:$system.Status.GetErrorText(sc)),!
set sc=##class(adm.metrics.Collector).Install()
write "install: ",$select(sc:"OK",1:$system.Status.GetErrorText(sc)),!
write "measures: ",$order(^IRIS.Temp.AdmMetrics("m","")),!
halt
EOS
        done
        ;;
    verify)
        on_target "endpoints, Prometheus, Loki, Grafana" <<EOT
for s in dev prod; do
    n=\$(docker exec $N-webgateway curl -s -m 15 http://localhost/$N-\$s/api/monitor/metrics | grep -c '^training_' || true)
    echo "     \$s: \$n training_* series on /api/monitor/metrics"
done
sleep 20
docker exec $N-prometheus wget -qO- http://localhost:9090/api/v1/targets | python3 -c "
import json,sys
for t in json.load(sys.stdin)['data']['activeTargets']:
    print('     target', t['labels'].get('instance'), t['labels'].get('job'), t['health'], t.get('lastError',''))" || true
docker exec $N-prometheus wget -qO- 'http://localhost:9090/api/v1/query?query=count(%7B__name__%3D~%22training_.%2B%22%7D)by(instance)' | python3 -c "
import json,sys
for r in json.load(sys.stdin)['data']['result']: print('     prometheus', r['metric'].get('instance'), r['value'][1], 'training_* series')" || true
docker exec $N-loki wget -qO- http://localhost:3100/ready | sed 's/^/     loki: /'
curl -s http://127.0.0.1:$GPORT/api/health | tr -d '\n' | sed 's/^/     grafana: /'; echo
EOT
        ;;
    esac
done
if [ "$TARGET" = aws ] && [ "$DRYRUN" = 0 ]; then
    cat <<EOT

Grafana (not published): ssh -i $ACCESS_KEY_FILENAME -L $GPORT:localhost:$GPORT $CLOUD_USERNAME@$PUBLIC_DNS, then http://localhost:$GPORT  (user admin)
Password: ssh -i $ACCESS_KEY_FILENAME $CLOUD_USERNAME@$PUBLIC_DNS "grep GF_SECURITY_ADMIN_PASSWORD $REMOTE/monitoring/secrets.env"
EOT
fi

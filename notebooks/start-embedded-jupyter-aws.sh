#!/usr/bin/env bash
# Starts JupyterLab INSIDE an AWS IRIS container (irispython: Embedded Python, no iris.connect) and opens an SSH tunnel to it.
# Usage: notebooks/start-embedded-jupyter-aws.sh [start|stop] [dev|prod]   (default: start dev; cloudenv: ACCESS_KEY_FILENAME, CLOUD_USERNAME, PUBLIC_DNS)
#   dev  : container iris-health-training-dev,  port 9100 (published range 9000-9200)
#   prod : container iris-health-training-prod, port 9600 (published range 9500-9700)
# JupyterLab lives in the durable /databases/mgr/python of the container (installed once by this script). The port is NOT open from the
# Internet: the server is only reachable through the tunnel (http://localhost:<port>, random token). One IRIS license unit per kernel.
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck disable=SC1091
source cloudenv
ACTION="${1:-start}"; ENVNAME="${2:-dev}"
case "$ENVNAME" in
    dev)  C="${AWS_CONTAINER:-iris-health-training-dev}";  PORT="${JUPYTER_PORT:-9100}" ;;
    prod) C="${AWS_CONTAINER:-iris-health-training-prod}"; PORT="${JUPYTER_PORT:-9600}" ;;
    *)    echo "Usage: $0 [start|stop] [dev|prod]" >&2; exit 1 ;;
esac
PY=/usr/irissys/bin/irispython; DIR=/home/irisowner/notebooks; NB=notebooks/aws-embedded.ipynb
SSH=(ssh -i "$ACCESS_KEY_FILENAME" -o ConnectTimeout=15 "$CLOUD_USERNAME@$PUBLIC_DNS")
stop_tunnel() { pkill -f "ssh .*-L $PORT:localhost:$PORT" 2>/dev/null || true; }

if [ "$ACTION" = stop ]; then
    "${SSH[@]}" "docker exec -u irisowner $C pkill -f 'jupyterlab.*--port=$PORT'" || true
    stop_tunnel; echo "JupyterLab and tunnel stopped"; exit 0
fi

if ! "${SSH[@]}" "docker exec -u irisowner $C $PY -c 'import jupyterlab'" 2>/dev/null; then
    echo "Installing JupyterLab in $C:/databases/mgr/python (once)..."
    "${SSH[@]}" "docker exec -u irisowner $C sh -c 'cd /tmp && $PY -m pip install --quiet --target /databases/mgr/python jupyterlab ipykernel'"
fi
TOKEN="$(openssl rand -hex 16)"
"${SSH[@]}" "docker exec -u irisowner $C mkdir -p $DIR && docker exec -i -u irisowner $C sh -c 'cat > $DIR/aws-embedded.ipynb'" < "$NB"
"${SSH[@]}" "docker exec -u irisowner $C pkill -f 'jupyterlab.*--port=$PORT' || true"
"${SSH[@]}" "docker exec -d -u irisowner $C sh -c 'cd $DIR && exec $PY -m jupyterlab --ip=0.0.0.0 --port=$PORT --no-browser --ServerApp.token=$TOKEN --ServerApp.root_dir=$DIR >/tmp/jupyter.log 2>&1'"
stop_tunnel
ssh -i "$ACCESS_KEY_FILENAME" -f -N -o ExitOnForwardFailure=yes -L "$PORT:localhost:$PORT" "$CLOUD_USERNAME@$PUBLIC_DNS"
for _ in $(seq 1 15); do
    [ "$(curl -s -o /dev/null -w '%{http_code}' "http://localhost:$PORT/api")" = 200 ] && break; sleep 2
done
echo "JupyterLab (aws-$ENVNAME, tunnel SSH): http://localhost:$PORT/lab?token=$TOKEN"
echo "VS Code: Select Kernel > Existing Jupyter Server > http://localhost:$PORT/?token=$TOKEN"
echo "Stop: notebooks/start-embedded-jupyter-aws.sh stop $ENVNAME"

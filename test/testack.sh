#!/usr/bin/env bash
# Reproduces the warning "Reply message type ACK_A28_ACK does not match expected type ACK_A28"
#   usage: test/testack.sh
#   IRIS connection: operating system authentication first, then IRIS_USER / IRIS_PASSWORD (see IRIS_AUTH below)
set -u -o pipefail
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
echo "ROOT_DIR=$ROOT_DIR"
CONTAINER="${IRIS_CONTAINER:-iris-test}"
NS="${IRIS_NAMESPACE:-IRISAPP}"
IRIS_USER="${IRIS_USER:-_SYSTEM}"
IRIS_PASSWORD="${IRIS_PASSWORD:-SYS}"
# IRIS_AUTH: auto (default) = operating system authentication first, then IRIS_USER / IRIS_PASSWORD;
#            os = operating system authentication only; password = IRIS_USER / IRIS_PASSWORD only
IRIS_AUTH="${IRIS_AUTH:-auto}"
PORT="${TESTACK_PORT:-19100}"

# --- IRIS connection ---------------------------------------------------------------------------------
# 1. Operating system authentication first: "iris session" opens without asking for credentials when the instance
#    authenticates the OS user of "docker exec". The attempt is a probe. If OS authentication is refused, iris session asks
#    "Username:" and takes the probe lines as credentials: the answer is "Access Denied", and the probe is not harmful.
# 2. Otherwise IRIS_USER / IRIS_PASSWORD are sent, as before.
docker inspect -f '{{.State.Running}}' "$CONTAINER" 2>/dev/null | grep -q true || { echo "Container $CONTAINER is not running (IRIS_CONTAINER=...)"; exit 1; }
os_auth_works() {
    local probe
    probe="$(printf 'w !,"OSAUTH_OK"\nhalt\n' | docker exec -i "$CONTAINER" iris session IRIS -U "$NS" 2>&1)"
    grep -q '^OSAUTH_OK' <<<"$probe"     # here-string, not a pipe: "grep -q" stops early and pipefail would flag the SIGPIPE
}
case "$IRIS_AUTH" in
    auto)     if os_auth_works; then AUTH_MODE=os; else AUTH_MODE=password; fi ;;
    os)       os_auth_works || { echo "Operating system authentication refused by $CONTAINER (IRIS_AUTH=os)"; exit 1; }; AUTH_MODE=os ;;
    password) AUTH_MODE=password ;;
    *)        echo "IRIS_AUTH must be auto, os or password (got: $IRIS_AUTH)"; exit 1 ;;
esac
if [ "$AUTH_MODE" = os ]; then
    echo "IRIS connection: operating system authentication ($CONTAINER, namespace $NS)"
else
    echo "IRIS connection: user $IRIS_USER and password ($CONTAINER, namespace $NS)$([ "$IRIS_AUTH" = auto ] && echo ' - operating system authentication was not available')"
fi
iris() {
    if [ "$AUTH_MODE" = os ]; then
        printf '%s\nhalt\n' "$1" | docker exec -i "$CONTAINER" iris session IRIS -U "$NS" 2>&1
    else
        printf '%s\n%s\n%s\nhalt\n' "$IRIS_USER" "$IRIS_PASSWORD" "$1" | docker exec -i "$CONTAINER" iris session IRIS -U "$NS" 2>&1
    fi
}
# --- end IRIS connection -----------------------------------------------------------------------------

echo "== loading and compiling classes (iris-test/src/production)"
# Copy the sources of this repo into the container (its mounts may point to another checkout),
# import + compile every class, then check the status and that each class is really compiled.
SRC_DIR="$ROOT_DIR/iris-test/src/production"
REMOTE_DIR="/tmp/testack_production_$$"   # unique per run (files copied by docker cp are root-owned)
[ -d "$SRC_DIR" ] || { echo "Source directory not found: $SRC_DIR"; exit 1; }
docker cp "$SRC_DIR" "$CONTAINER:$REMOTE_DIR" || { echo "docker cp failed"; exit 1; }
# Class names to check = "Class <name>" declarations of the .cls files
CLASSES="$(grep -h -i -E '^Class[[:space:]]+[A-Za-z%][A-Za-z0-9_.]*' "$SRC_DIR"/*.cls | awk '{print $2}')"
[ -n "$CLASSES" ] || { echo "No class found in $SRC_DIR"; exit 1; }
CHECK=""; for c in $CLASSES; do CHECK="$CHECK w !,\"CLASS $c \",\$select(##class(%Dictionary.CompiledClass).%ExistsId(\"$c\"):\"COMPILED\",1:\"NOT_COMPILED\")"; done
out="$(iris 'set sc=$SYSTEM.OBJ.Import("'"$REMOTE_DIR"'","ck") w !,"IMPORT_STATUS=",$select(sc:"OK",1:$SYSTEM.Status.GetErrorText(sc))'"$CHECK")"
echo "$out" | grep -E "^(IMPORT_STATUS|CLASS )"
if ! echo "$out" | grep -q "^IMPORT_STATUS=OK" || echo "$out" | grep -q "NOT_COMPILED" \
   || [ "$(echo "$out" | grep -c ' COMPILED$')" -ne "$(echo "$CLASSES" | wc -l | tr -d ' ')" ]; then
    echo "COMPILATION FAILED for iris-test/src/production:"; echo "$out"; exit 1
fi
echo "compilation OK"

echo "== starting production.testack"
switch_to() { iris "do ##class(Ens.Director).StopProduction(0,1) do ##class(Ens.Director).CleanProduction(1) w ##class(Ens.Director).StartProduction(\"$1\")" | grep -i "error"; sleep 3; }
switch_to production.testack

echo "== sending ADT^A28"
python3 -I - "$PORT" <<'PY'
import socket, sys
from datetime import datetime
now = datetime.now().strftime("%Y%m%d%H%M%S")
msg = "\r".join([
    f"MSH|^~\\&|PAS|HOSPITAL|IRIS|LAB|{now}||ADT^A28^ADT_A05|testack-{now}|P|2.5",
    f"EVN|A28|{now}",
    "PID|1||123456789^^^PAS^MR||DOE^JOHN||19800101|M",
    "PV1|1|N",
])
s = socket.create_connection(("localhost", int(sys.argv[1])), timeout=20)
s.sendall(b"\x0b" + msg.encode() + b"\x1c\x0d")
r = b""
while b"\x1c" not in r:
    c = s.recv(4096)
    if not c: break
    r += c
print("ACK received:", r.replace(b"\x0b", b"").replace(b"\x1c", b"").replace(b"\r", b" | ").decode(errors="replace"))
PY

echo "== event log"
LOG="$(iris 'set rs=##class(%SQL.Statement).%ExecDirect(,"SELECT TOP 5 Text FROM Ens_Util.Log WHERE ConfigName=? AND Type IN (2,3) ORDER BY ID DESC","testack operation") while rs.%Next(){w !,"LOG>",rs.Text}')"
echo "$LOG" | grep "LOG>" | cut -c1-400

if echo "$LOG" | grep -q "does not match expected type ACK_A28"; then
    echo "REPRODUCED: ACK^A28^ACK rejected (ACK_A28_ACK != ACK_A28)"; exit 0
fi
echo "NOT REPRODUCED: warning missing"; exit 1

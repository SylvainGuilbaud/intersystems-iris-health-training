#!/usr/bin/env bash
# Deploy a FHIR R4 repository with the FR Core 2.2.0 profile and enable $validate on it.
# Reproduces the environment used in fhirValidator.http / fhirValidator.ipynb.
#
# Usage:  ./deploy-fr-fhir-repo.sh [--target local|aws] [--instance dev|prod]   (or: ./deploy-fr-fhir-repo.sh aws dev)
#         [container] [namespace] [endpoint] [port]
#   local (default): docker on this machine; defaults container=iris-test namespace=irisapp endpoint=/csp/healthshare/irisapp/fhir/r4 port=10773
#                    Env: FRDEPLOY_USER (default _SYSTEM)  FRDEPLOY_PASSWORD (default SYS)
#   aws:             docker on the AWS host over ssh (key of ../../cloudenv); defaults container=iris-health-training-<instance>,
#                    namespace=TRAINING, endpoint=/csp/healthshare/training/fhir/r4. The AWS console needs no login.
#                    The smoke test goes through the web gateway (http://AWS_DEV_HOST/iris-health-training-<instance>) with
#                    IRIS_AWS_USER / IRIS_AWS_PASSWORD (environment or ../../http/.env).
#
# Steps
#   1. download hl7.fhir.fr.core@2.2.0 and all its dependencies (packages.simplifier.net)
#   2. import them in the IRIS package store (HS.FHIRMeta.Load.NpmLoader)
#   3. create the FHIR endpoint (JsonAdvSQL strategy, R4 core) if it does not exist
#   4. add the FR Core packages to the endpoint
#   5. point FHIR_Validation_Server to the validator jar really present in the container
#      and (re)initialize the profile validator
#   6. smoke test with a $validate call
set -euo pipefail

TARGET=local; INSTANCE=dev; ARGS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --target)   TARGET="${2:-}"; shift 2 ;;
    --instance) INSTANCE="${2:-}"; shift 2 ;;
    -h|--help)  sed -n '2,/^set /p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) ARGS+=("$1"); shift ;;
  esac
done
case "$TARGET" in local|aws) ;; *) echo "ERROR: --target local|aws" >&2; exit 1 ;; esac
case "$INSTANCE" in dev|prod) ;; *) echo "ERROR: --instance dev|prod" >&2; exit 1 ;; esac
set -- ${ARGS[@]+"${ARGS[@]}"}
# shorthand: ./deploy-fr-fhir-repo.sh aws dev   (= --target aws --instance dev)
case "${1:-}" in local|aws) TARGET="$1"; shift; case "${1:-}" in dev|prod) INSTANCE="$1"; shift ;; esac ;; esac

if [ "$TARGET" = aws ]; then
  REPO="$(cd "$(dirname "$0")/../.." && pwd)"
  # shellcheck disable=SC1091
  source "$REPO/.env"; source "$REPO/cloudenv"
  SSH=(ssh -i "$(cd "$REPO" && cd "$(dirname "$ACCESS_KEY_FILENAME")" && pwd)/$(basename "$ACCESS_KEY_FILENAME")" -o ConnectTimeout=15 "$CLOUD_USERNAME@$PUBLIC_DNS")
  [ -f "$REPO/http/.env" ] && { set -a; source "$REPO/http/.env"; set +a; }
  CONTAINER="${1:-${IRIS_INSTANCE_NAME:-iris-health-training}-$INSTANCE}"
  NS="${2:-TRAINING}"
  ENDPOINT="${3:-/csp/healthshare/training/fhir/r4}"
  BASE_URL="http://$AWS_DEV_HOST/${IRIS_INSTANCE_NAME:-iris-health-training}-$INSTANCE"
  U="${IRIS_AWS_USER:-}"; P="${IRIS_AWS_PASSWORD:-}"
  [ -n "$U" ] || read -r -p "IRIS user (smoke test): " U
  [ -n "$P" ] || { read -r -s -p "IRIS password (smoke test): " P; echo; }
else
  CONTAINER="${1:-iris-test}"
  NS="${2:-irisapp}"
  ENDPOINT="${3:-/csp/healthshare/irisapp/fhir/r4}"   # existing endpoint is reused, otherwise it is created
  PORT="${4:-10773}"                                   # host port mapped to the web server (52773)
  BASE_URL="http://localhost:$PORT"
  U="${FRDEPLOY_USER:-_SYSTEM}"; P="${FRDEPLOY_PASSWORD:-SYS}"
fi
ROOT_PKG="hl7.fhir.fr.core"; ROOT_VER="2.2.0"

WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT

dk() { # docker on the target (local, or the AWS host over ssh); stdin is forwarded
  if [ "$TARGET" = aws ]; then "${SSH[@]}" "docker $(printf '%q ' "$@")"; else docker "$@"; fi
}

iris_run() { # reads ObjectScript lines on stdin, runs them in namespace $1 (the AWS console needs no login)
  { [ "$TARGET" = aws ] || printf '%s\n%s\n' "$U" "$P"; printf 'zn "%s"\n' "$1"; cat; echo halt; } |
    dk exec -i "$CONTAINER" iris session IRIS -U %SYS
}

echo "== 1/6 Download packages"
python3 -I - "$WORK" "$ROOT_PKG" "$ROOT_VER" <<'PY'
import json, os, subprocess, sys, tarfile, io
work, root, ver = sys.argv[1:4]
order, seen = [], set()
def fetch(n, v):
    if (n, v) in seen: return
    seen.add((n, v))
    data = subprocess.run(["curl", "-sfL", "-m", "180", f"https://packages.simplifier.net/{n}/{v}"],
                          capture_output=True, check=True).stdout
    d = f"{work}/pkgs/{n}-{v}"; os.makedirs(d, exist_ok=True)
    t = tarfile.open(fileobj=io.BytesIO(data))
    for m in t.getmembers():
        m.name = m.name.split("/", 1)[1] if "/" in m.name else ""
        if m.name: t.extract(m, d)
    for dn, dv in json.load(open(d + "/package.json")).get("dependencies", {}).items():
        if dn != "hl7.fhir.r4.core": fetch(dn, dv)      # R4 core is shipped with IRIS
    order.append(f"{n}-{v}")                              # dependencies first
fetch(root, ver)
open(f"{work}/order.txt", "w").write("\n".join(order) + "\n")
print("\n".join(order))
PY

echo "== 2/6 Import packages in IRIS"
dk exec -u 0 "$CONTAINER" rm -rf /tmp/frpkgs
dk exec -u 0 "$CONTAINER" mkdir /tmp/frpkgs
COPYFILE_DISABLE=1 tar -C "$WORK/pkgs" -cf - . | dk exec -i -u 0 "$CONTAINER" tar -C /tmp/frpkgs -xf -
dk exec -u 0 "$CONTAINER" chmod -R a+rX /tmp/frpkgs
while read -r d; do
  iris_run "$NS" <<EOS | grep -E "^IMPORT" || true
try { do ##class(HS.FHIRMeta.Load.NpmLoader).importPackages("/tmp/frpkgs/$d") write "IMPORT $d ok",! } catch e { write "IMPORT $d ERR ",e.DisplayString(),! }
EOS
done < "$WORK/order.txt"

echo "== 3/6 FHIR endpoint $ENDPOINT"
iris_run "$NS" <<EOS | grep -E "^ENDPOINT"
if ##class(HS.FHIRServer.ServiceInstance).ExistsByUrl("$ENDPOINT") { write "ENDPOINT exists",! } else { set sc=##class(HS.FHIRServer.Installer).InstallInstance("$ENDPOINT","HS.FHIRServer.Storage.JsonAdvSQL.InteractionsStrategy","hl7.fhir.r4.core@4.0.1") write "ENDPOINT created ",\$system.Status.GetErrorText(sc),! }
EOS

echo "== 4/6 Add FR Core packages to the endpoint"
iris_run "$NS" <<EOS | grep -E "^(PKGS|ADD)"
set i=##class(HS.FHIRServer.ServiceInstance).FindByUrl("$ENDPOINT")
set sc=##class(HS.FHIRServer.Installer).AddPackagesToInstance(i.serviceId,\$listbuild("$ROOT_PKG@$ROOT_VER"))
write "ADD ",\$system.Status.GetErrorText(sc),!
set i=##class(HS.FHIRServer.ServiceInstance).GetById(i.serviceId)
write "PKGS ",\$listtostring(i.packageList,", "),!
EOS

echo "== 5/6 Validator (FHIR_Validation_Server)"
JAR="$(dk exec "$CONTAINER" bash -c 'ls -1 /usr/irissys/dev/fhir/java/fhir-validate-*.jar | tail -1')"
echo "jar: $JAR"
iris_run "%SYS" <<EOS | grep -E "^VALIDATOR"
set p("ClassPath")="$JAR"
if ##class(Config.Gateways).Exists("FHIR_Validation_Server") { set sc=##class(Config.Gateways).Modify("FHIR_Validation_Server",.p) do ##class(%Net.Remote.Service).StopGateway("FHIR_Validation_Server") }
do ##class(%Net.Remote.Service).StartGateway("FHIR_Validation_Server")
hang 5
zn "$NS"
set sc=##class(HS.FHIRServer.Installer).InitializeProfileValidator(.msg)
write "VALIDATOR init=",\$system.Status.GetErrorText(sc)," ",\$get(msg),!
EOS

echo "== 6/6 Smoke test: \$validate against fr-core-patient|$ROOT_VER"
curl -s -m 600 -u "$U:$P" -H "Content-Type: application/fhir+json" \
  "$BASE_URL$ENDPOINT/Patient/\$validate?profile=https://hl7.fr/ig/fhir/core/StructureDefinition/fr-core-patient%7C$ROOT_VER" \
  -d '{"resourceType":"Patient","identifier":[{"use":"usual","type":{"coding":[{"system":"http://terminology.hl7.org/CodeSystem/v2-0203","code":"PI"}]},"system":"https://example.org/sid/ipp","value":"123456"}],"name":[{"use":"official","family":"TEST","given":["Fictif"]}],"gender":"female","birthDate":"1980-01-01"}' |
  python3 -I -c "import sys,json
for i in json.load(sys.stdin)['issue']: print(i['severity'], i.get('details',{}).get('text','')[:160])"
echo "Expected with the defect: 2 errors (memberOf on identifier.use). See fhirValidator.http."

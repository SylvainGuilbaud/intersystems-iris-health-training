#!/usr/bin/env bash
# Installs the patient referential flow in the TRAINING namespace of the dev instance, locally (local-dev) or on the AWS host (aws-dev):
# every ADT received by the "Patient Information from IHE PAM" services is also transformed (training.referential.ADTToPatient) and stored
# in the table data.patient (upsert by IPP). Only the TRAINING namespace is touched. Idempotent. See iris/src/training/referential/Setup.cls.
#
# Usage: ./deploy-referential.sh [--target local|aws] [--instance dev|prod] [--dry-run]
#   local: the sources are the working tree (bind-mounted as /code); the IRIS console asks for a login: set IRIS_LOGIN_USER and
#          IRIS_LOGIN_PASSWORD (or you are prompted)
#   aws:   the sources are copied to the host first (ssh key of ./cloudenv); the console of the AWS containers needs no login
set -euo pipefail
cd "$(dirname "$0")"

TARGET=local; INSTANCE=dev; DRYRUN=0
while [ $# -gt 0 ]; do
    case "$1" in
        --target)   TARGET="${2:-}"; shift 2 ;;
        --instance) INSTANCE="${2:-}"; shift 2 ;;
        --dry-run)  DRYRUN=1; shift ;;
        -h|--help)  sed -n '2,/^set /p' "$0" | sed 's/^# \{0,1\}//' | head -n -1; exit 0 ;;
        *) echo "Unknown argument: $1" >&2; exit 1 ;;
    esac
done
case "$TARGET" in local|aws) ;; *) echo "ERROR: --target local|aws" >&2; exit 1 ;; esac
case "$INSTANCE" in dev|prod) ;; *) echo "ERROR: --instance dev|prod" >&2; exit 1 ;; esac

# shellcheck disable=SC1091
source .env
C="${IRIS_INSTANCE_NAME:-iris-health-training}-$INSTANCE"
REMOTE="intersystems-iris-health-training"
if [ "$TARGET" = aws ]; then
    # shellcheck disable=SC1091
    source cloudenv
    SSH=(ssh -i "$ACCESS_KEY_FILENAME" -o ConnectTimeout=15 "$CLOUD_USERNAME@$PUBLIC_DNS")
fi

echo "=== [$TARGET-$INSTANCE] patient referential in TRAINING ($C)"
if [ "$TARGET" = aws ]; then
    echo "  -> copy iris/src/training/referential and iris/src/data/{patient,address}.cls to the host"
    if [ "$DRYRUN" = 0 ]; then
        COPYFILE_DISABLE=1 tar -C iris/src --exclude=.DS_Store -cf - training/referential ref data/address.cls data/patient.cls \
            | "${SSH[@]}" "tar -C $REMOTE/iris/src -xf -"
    fi
fi

# data.address (postal code and city no longer required: an ADT may have no address) and data.patient are compiled first (new index IPPIdx), then the referential classes, then the flow is installed in the productions
OS='zn "TRAINING"
set sc=$SYSTEM.OBJ.Load("/code/data/address.cls","ck") write "data.address: ",$select(sc:"OK",1:$SYSTEM.Status.GetErrorText(sc)),!
set sc=$SYSTEM.OBJ.Load("/code/ref/country.cls","ck") write "ref.country: ",$select(sc:"OK",1:$SYSTEM.Status.GetErrorText(sc)),!
set sc=##class(ref.country).Load("/code/ref/country.csv")
set sc=$SYSTEM.OBJ.Load("/code/data/patient.cls","ck") write "data.patient: ",$select(sc:"OK",1:$SYSTEM.Status.GetErrorText(sc)),!
set sc=$SYSTEM.OBJ.ImportDir("/code/training/referential","*.cls","ck",,1) write "referential classes: ",$select(sc:"OK",1:$SYSTEM.Status.GetErrorText(sc)),!
set sc=##class(training.referential.Setup).Install() write "install: ",$select(sc:"OK",1:$SYSTEM.Status.GetErrorText(sc)),!
halt'

if [ "$DRYRUN" = 1 ]; then echo "  [dry-run] $C: iris session IRIS -U TRAINING <<<"; printf '%s\n' "$OS" | sed 's/^/       | /'; exit 0; fi
if [ "$TARGET" = local ]; then
    if [ -z "${IRIS_LOGIN_USER:-}" ]; then read -r -p "IRIS user: " IRIS_LOGIN_USER; fi
    if [ -z "${IRIS_LOGIN_PASSWORD:-}" ]; then read -r -s -p "IRIS password: " IRIS_LOGIN_PASSWORD; echo; fi
    { printf '%s\n%s\n' "$IRIS_LOGIN_USER" "$IRIS_LOGIN_PASSWORD"; printf '%s\n' "$OS"; } | docker exec -i "$C" iris session IRIS -U TRAINING 2>&1
else
    printf '%s\n' "$OS" | "${SSH[@]}" "docker exec -i $C iris session IRIS -U TRAINING" 2>&1
fi | grep -vE '^$|Node:|Username:|Password:|^[A-Za-z0-9._-]+:[A-Z%]+>$' | sed -E 's/^[A-Za-z0-9._-]+:[A-Z%]+>//' | grep -v '^$' || true

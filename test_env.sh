#!/usr/bin/env bash
#
# test_env.sh : lance check_env.sh sur l'instance IRIS, soit dans un conteneur Docker
# (docker-compose.yml de ce dépôt : conteneurs ${IRIS_INSTANCE_NAME}-dev et ${IRIS_INSTANCE_NAME}-prod,
# données durables dans /${ISC_DATA_DIRECTORY}, soit /databases), soit sur l'hôte local.
# Lecture seule, ne gèle pas IRIS.
#
# Usage : TARGET=aws ./test_env.sh          (instance EC2 par ssh, via cloudenv ; pose la question de la cible sinon)
#         TARGET=aws AWS_ENV=prod ./test_env.sh   (dev ou prod sur AWS ; demandé si AWS_ENV est absent)
#         TARGET=aws CONTAINER=iris-health-training-dev ./test_env.sh
#         ./test_env.sh                      (liste les conteneurs IRIS de docker-compose.yml (avec leur état) et demande lequel)
#         CONTAINER=iris-health-training-prod ./test_env.sh   (conteneur imposé, sans question)
#         CONTAINER=none IRIS_HOME=/iris ./test_env.sh        (hôte local)

set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Nom d'instance du dépôt (.env, repris par docker-compose.yml) : conteneurs <instance>-dev / <instance>-prod
IRIS_INSTANCE_NAME="${IRIS_INSTANCE_NAME:-$(sed -n 's/^IRIS_INSTANCE_NAME=//p' "$DIR/.env" 2>/dev/null | head -1 | tr -d '\r"')}"
IRIS_INSTANCE_NAME="${IRIS_INSTANCE_NAME:-iris-health-training}"

# --- Cible : ce poste ou l'instance EC2 --------------------------------------
# TARGET=local (défaut) : docker de ce poste. TARGET=aws : mêmes commandes docker, exécutées par ssh sur l'hôte EC2
# (cloudenv : ACCESS_KEY_FILENAME, CLOUD_USERNAME, PUBLIC_DNS). Rien n'est installé sur l'hôte ni dans le conteneur.
if [[ -z "${TARGET:-}" ]]; then
  if [[ -n "${CONTAINER:-}" ]]; then TARGET=local
  else
    read -r -p "Cible : local ou aws (EC2) [local] : " ANSWER
    TARGET="${ANSWER:-local}"
  fi
fi
case "$TARGET" in
  local) ;;
  aws)
    [[ -r "$DIR/cloudenv" ]] || { echo "Erreur : $DIR/cloudenv introuvable (ACCESS_KEY_FILENAME, CLOUD_USERNAME, PUBLIC_DNS)." >&2; exit 1; }
    # shellcheck disable=SC1091
    source "$DIR/cloudenv"
    SSH_CMD=(ssh -i "$ACCESS_KEY_FILENAME" -o ConnectTimeout=15 -o BatchMode=yes "$CLOUD_USERNAME@$PUBLIC_DNS")
    echo "Cible : AWS ($CLOUD_USERNAME@$PUBLIC_DNS)"
    ;;
  *) echo "Erreur : TARGET doit valoir local ou aws (reçu : $TARGET)." >&2; exit 1 ;;
esac
# dk : docker, ici ou sur l'hôte EC2 (arguments transmis tels quels, protégés pour le shell distant)
dk() {
  if [[ "$TARGET" == aws ]]; then "${SSH_CMD[@]}" "docker $(printf '%q ' "$@")"; else docker "$@"; fi
}
if [[ "$TARGET" == local ]]; then command -v docker >/dev/null 2>&1 || HAVE_NO_DOCKER=1; fi

# --- Conteneur Docker ---------------------------------------------------------
# Sur AWS : choix de l'environnement, dev ou prod (AWS_ENV=dev|prod pour répondre d'avance)
if [[ "$TARGET" == aws && -z "${CONTAINER:-}" ]]; then
  AWS_ENV="${AWS_ENV:-}"
  if [[ -z "$AWS_ENV" ]]; then
    read -r -p "Environnement AWS : dev ou prod [dev] : " ANSWER
    AWS_ENV="${ANSWER:-dev}"
  fi
  case "$AWS_ENV" in
    dev|prod) CONTAINER="$IRIS_INSTANCE_NAME-$AWS_ENV" ;;
    *) echo "Erreur : AWS_ENV doit valoir dev ou prod (reçu : $AWS_ENV)." >&2; exit 1 ;;
  esac
fi
if [[ -z "${CONTAINER:-}" ]]; then
  # Conteneurs IRIS : les services de docker-compose.yml dont l'environnement porte ISC_DATA_DIRECTORY (écarte nginx,
  # webgateway, keycloak...). Sur AWS (compose non lu ici) : conteneurs <instance>-* qui portent cette variable.
  # Repli : <instance>-dev et <instance>-prod.
  CANDS=(); STATES=(); NAMES=""
  if [[ "$TARGET" == aws ]]; then
    while IFS= read -r c; do
      [[ "$c" == "$IRIS_INSTANCE_NAME"-* ]] || continue
      dk inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "$c" 2>/dev/null | grep -q '^ISC_DATA_DIRECTORY=' && NAMES+="$c"$'\n'
    done < <(dk ps -a --format '{{.Names}}' 2>/dev/null | tr -d '\r')
  elif [[ -z "${HAVE_NO_DOCKER:-}" ]]; then
    NAMES="$(docker compose -f "$DIR/docker-compose.yml" --project-directory "$DIR" config --format json 2>/dev/null \
      | python3 -I -c "import sys,json
for n,s in json.load(sys.stdin)['services'].items():
    if 'ISC_DATA_DIRECTORY' in (s.get('environment') or {}): print(s.get('container_name') or n)" 2>/dev/null)"
  fi
  if [[ -z "$NAMES" && -z "${HAVE_NO_DOCKER:-}" ]]; then NAMES="$IRIS_INSTANCE_NAME-dev"$'\n'"$IRIS_INSTANCE_NAME-prod"; fi
  while IFS= read -r c; do
    [[ -z "$c" ]] && continue
    CANDS+=("$c")
    st="$(dk inspect -f '{{.State.Status}}' "$c" 2>/dev/null | tr -d '\r')" || st=""
    STATES+=("${st:-non créé}")
  done <<<"$NAMES"
  if (( ${#CANDS[@]} == 0 )); then
    [[ "$TARGET" == aws ]] && { echo "Aucun conteneur IRIS trouvé sur l'hôte EC2 ($IRIS_INSTANCE_NAME-*)." >&2; exit 1; }
    echo "Aucun conteneur IRIS trouvé dans docker-compose.yml : hôte local."
    CONTAINER=none
  else
    echo "Conteneurs IRIS ($TARGET) :"
    DEFAULT_N=1
    for i in "${!CANDS[@]}"; do
      printf '  %d) %-34s %s\n' $((i + 1)) "${CANDS[$i]}" "${STATES[$i]}"
      [[ "${STATES[$DEFAULT_N-1]}" != running && "${STATES[$i]}" == running ]] && DEFAULT_N=$((i + 1))
    done
    [[ "$TARGET" == local ]] && printf '  0) none (hôte local)\n'
    read -r -p "Choix [$DEFAULT_N] : " ANSWER
    ANSWER="${ANSWER:-$DEFAULT_N}"
    if [[ "$ANSWER" == 0 || "$ANSWER" == none ]]; then CONTAINER=none
    elif [[ "$ANSWER" =~ ^[0-9]+$ ]] && (( ANSWER >= 1 && ANSWER <= ${#CANDS[@]} )); then CONTAINER="${CANDS[$((ANSWER - 1))]}"
    else CONTAINER="$ANSWER"   # nom de conteneur saisi à la main
    fi
  fi
fi
if [[ "$TARGET" == aws && "$CONTAINER" == none ]]; then echo "Erreur : sur AWS, un conteneur est requis." >&2; exit 1; fi

if [[ "$CONTAINER" != none ]]; then
  [[ -z "${HAVE_NO_DOCKER:-}" ]] || { echo "Erreur : docker introuvable." >&2; exit 1; }
  if ! dk ps --format '{{.Names}}' | tr -d '\r' | grep -qx "$CONTAINER"; then
    echo "Erreur : le conteneur '$CONTAINER' n'est pas démarré (docker ps, cible $TARGET)." >&2
    exit 1
  fi
  # Répertoire durable (ISC_DATA_DIRECTORY) sinon répertoire d'installation
  DATA_DIR="$(dk exec "$CONTAINER" printenv ISC_DATA_DIRECTORY 2>/dev/null | tr -d '\r')"
  INSTALL_DIR="$(dk exec "$CONTAINER" printenv ISC_PACKAGE_INSTALLDIR 2>/dev/null | tr -d '\r')"
  INSTALL_DIR="${INSTALL_DIR:-/usr/irissys}"
  CPF_DIR="${DATA_DIR:-$INSTALL_DIR}"; CPF_DIR="${CPF_DIR%/}"
  if ! dk exec "$CONTAINER" test -r "$CPF_DIR/iris.cpf"; then
    echo "Erreur : $CPF_DIR/iris.cpf introuvable dans le conteneur $CONTAINER." >&2
    exit 1
  fi
  echo "Conteneur=$CONTAINER  iris.cpf=$CPF_DIR/iris.cpf  IRIS_HOME=$INSTALL_DIR  cible=$TARGET"
  # check_env.sh est transmis sur l'entrée standard : rien à installer dans le conteneur ni sur l'hôte EC2
  if [[ "$TARGET" == aws ]]; then
    exec "${SSH_CMD[@]}" "docker exec -i -e IRIS_HOME=$(printf '%q' "$INSTALL_DIR") -e IRIS_IN_CONTAINER=1 -e BACKUP_MOUNT=$(printf '%q' "${BACKUP_MOUNT-/backup}") $(printf '%q' "$CONTAINER") bash -s -- $(printf '%q' "$CPF_DIR/iris.cpf")" < "$DIR/check_env.sh"
  fi
  exec docker exec -i \
    -e IRIS_HOME="$INSTALL_DIR" -e IRIS_IN_CONTAINER=1 -e BACKUP_MOUNT="${BACKUP_MOUNT-/backup}" \
    "$CONTAINER" bash -s -- "$CPF_DIR/iris.cpf" < "$DIR/check_env.sh"
fi

# --- Hôte local ---------------------------------------------------------------
DEFAULT="${IRIS_HOME:-/usr/irissys}"
read -r -p "IRIS_HOME (répertoire d'installation d'IRIS) [$DEFAULT] : " ANSWER
IRIS_HOME="${ANSWER:-$DEFAULT}"
IRIS_HOME="${IRIS_HOME%/}"

if [[ ! -r "$IRIS_HOME/iris.cpf" ]]; then
  echo "Erreur : $IRIS_HOME/iris.cpf introuvable ou illisible." >&2
  echo "Astuce : 'iris list' affiche le répertoire d'installation (directory) de chaque instance." >&2
  exit 1
fi

echo "IRIS_HOME=$IRIS_HOME"
export IRIS_HOME IRIS_IN_CONTAINER=0
exec "$DIR/check_env.sh" "$IRIS_HOME/iris.cpf"

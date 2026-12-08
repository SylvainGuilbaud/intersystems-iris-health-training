#!/usr/bin/env bash
#
# check_env.sh : relève, à partir d'un fichier iris.cpf, les informations nécessaires
# pour choisir et configurer les scripts de sauvegarde. LECTURE SEULE : ne modifie rien,
# ne gèle pas IRIS, ne crée aucun snapshot.
#
# À lancer sur le serveur IRIS, de préférence en root (lvs, vgs, zfs, btrfs).
# Compatible bash 3.2 (macOS) et Linux. Sous macOS, le rapport est indicatif : les scripts
# de sauvegarde eux-mêmes sont prévus pour Linux.
#
# Usage : ./check_env.sh [chemin/vers/iris.cpf]
#         IRIS_HOME=/usr/irissys ./check_env.sh
#         BACKUP_MOUNT=/backup ./check_env.sh
#         docker exec -i iris-health-training-dev bash -s -- /databases/iris.cpf < check_env.sh   (conteneur, cf. test_env.sh)
#
# Code de sortie : 0 = rien de bloquant, 1 = au moins un point bloquant.

set -o pipefail

IRIS_HOME="${IRIS_HOME:-/usr/irissys}"
CPF="${1:-$IRIS_HOME/iris.cpf}"
BACKUP_MOUNT="${BACKUP_MOUNT:-/backup}"
OS="$(uname -s)"
# Conteneur Docker (docker-compose.yml de ce dépôt : données durables dans /databases) : IRIS_IN_CONTAINER=1 pour forcer
if [[ -z "${IRIS_IN_CONTAINER:-}" ]]; then
  if [[ -f /.dockerenv ]] || grep -qE 'docker|containerd|kubepods' /proc/1/cgroup 2>/dev/null; then IRIS_IN_CONTAINER=1; else IRIS_IN_CONTAINER=0; fi
fi

BLOCK=0; WARN=0
ok()    { printf '  [ OK ] %s\n' "$*"; }
warn()  { printf '  [WARN] %s\n' "$*"; WARN=$((WARN + 1)); }
bad()   { printf '  [FAIL] %s\n' "$*"; BLOCK=$((BLOCK + 1)); }
title() { printf '\n== %s ==\n' "$*"; }

hs() {  # octets -> taille lisible
  awk -v b="${1:-0}" 'BEGIN{split("o Ko Mo Go To",u," ");i=1;while(b>=1024&&i<5){b/=1024;i++}printf "%.1f %s",b,u[i]}'
}
size_of() {  # taille en octets d'un fichier ou dossier (0 si absent)
  [[ -e "$1" ]] || { echo 0; return; }
  local o
  if o="$(du -sb "$1" 2>/dev/null)"; then echo "${o%%[[:space:]]*}"
  else o="$(du -sk "$1" 2>/dev/null | cut -f1)"; echo $(( ${o:-0} * 1024 )); fi
}
avail_of() {  # octets libres sur le volume qui porte $1
  local o
  if o="$(df -B1 --output=avail "$1" 2>/dev/null | tail -1 | tr -d ' ')" && [[ -n "$o" ]]; then echo "$o"
  else df -Pk "$1" 2>/dev/null | awk 'NR==2{print $4*1024}'; fi
}
mp_of() {  # point de montage qui porte $1
  findmnt -T "$1" -no TARGET 2>/dev/null || df -P "$1" 2>/dev/null | awk 'NR==2{print $NF}'
}
fs_of() {  # système de fichiers d'un point de montage
  findmnt -no FSTYPE "$1" 2>/dev/null \
    || mount 2>/dev/null | awk -v m="$1" '$3==m{t=$4; gsub(/[(,]/,"",t); print t; exit}' | grep . \
    || echo "?"
}
src_of() { findmnt -no SOURCE "$1" 2>/dev/null || df -P "$1" 2>/dev/null | awk 'NR==2{print $1}'; }
snap_of() {  # type de snapshot utilisable par les scripts : lvm | zfs | btrfs | aucun
  local mp="$1" fstype src
  fstype="$(fs_of "$mp")"; src="$(src_of "$mp")"
  case "$fstype" in
    zfs)   echo zfs ;;
    btrfs) echo btrfs ;;
    *)     if command -v lvs >/dev/null 2>&1 && [[ -n "$(lvs --noheadings -o lv_name "$src" 2>/dev/null | tr -d ' ')" ]]; then
             echo lvm
           else
             echo aucun
           fi ;;
  esac
}

# Volumes : deux tableaux parallèles (compatible bash 3.2, pas de tableau associatif)
VOL_MPS=(); VOL_BYTES=(); TOTAL=0; VOL_LAST=""
add_vol() {  # $1 = chemin, $2 = octets
  local mp i found=-1; mp="$(mp_of "$1")"; [[ -z "$mp" ]] && mp="?"
  for i in "${!VOL_MPS[@]}"; do [[ "${VOL_MPS[$i]}" == "$mp" ]] && found=$i; done
  if (( found < 0 )); then VOL_MPS+=("$mp"); VOL_BYTES+=("$2"); else VOL_BYTES[$found]=$(( ${VOL_BYTES[$found]} + $2 )); fi
  TOTAL=$(( TOTAL + $2 )); VOL_LAST="$mp"
}

### 1. Fichier iris.cpf ########################################################
title "Fichier iris.cpf"
if [[ ! -r "$CPF" && -z "${1:-}" && "$IRIS_IN_CONTAINER" == 0 && -z "${CHECK_ENV_NO_DOCKER:-}" ]] \
   && command -v docker >/dev/null 2>&1; then
  _DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  _INST="${IRIS_INSTANCE_NAME:-$(sed -n 's/^IRIS_INSTANCE_NAME=//p' "$_DIR/.env" 2>/dev/null | head -1 | tr -d '\r"')}"
  _INST="${_INST:-iris-health-training}"
  _RUNNING="$(docker ps --format '{{.Names}}' 2>/dev/null)"
  for _C in "$_INST-dev" "$_INST-prod"; do
    if grep -qx "$_C" <<<"$_RUNNING"; then
      echo "  $CPF absent de l'hôte : utilisation du conteneur Docker '$_C'"
      exec env CONTAINER="$_C" "$_DIR/test_env.sh"
    fi
  done
fi
if [[ ! -r "$CPF" ]]; then
  bad "$CPF introuvable ou illisible (passer le chemin en argument, ou IRIS_HOME=...)"
  exit 1
fi
ok "$CPF"
(( IRIS_IN_CONTAINER )) && warn "exécuté dans un conteneur Docker : les snapshots et la sauvegarde se font côté hôte, sur le volume Docker (rapport indicatif)"
[[ "$OS" == Linux ]] || warn "plateforme $OS : rapport indicatif, les scripts de sauvegarde sont prévus pour Linux"

# Même lecture que dans les scripts de sauvegarde
DB_LINES=(); JRN_DIRS=()
while IFS= read -r l; do [[ -n "$l" ]] && DB_LINES+=("$l"); done < <(awk '
  /^\[/ {s=($0=="[Databases]"); next}
  s && /=/ {split($0,a,"="); split(a[2],b,","); print a[1] "\t" b[1]}' "$CPF")
while IFS= read -r l; do [[ -n "$l" ]] && JRN_DIRS+=("$l"); done < <(awk -F= '
  /^\[/ {s=($0=="[Journal]"); next}
  s && ($1=="CurrentDirectory" || $1=="AlternateDirectory") && $2!="" {print $1 "\t" $2}' "$CPF")
WIJ_DIR="$(awk -F= '/^\[/ {s=($0=="[config]"); next} s && $1=="wijdir" {print $2}' "$CPF")"
WIJ_FILE="${WIJ_DIR:-$(dirname "$CPF")/mgr}/IRIS.WIJ"
WIJ_FILE="${WIJ_FILE//\/\//\/}"

### 2. Bases de données ########################################################
title "Bases de données ([Databases])"
printf '  %-18s %-40s %-10s %s\n' NOM RÉPERTOIRE TAILLE VOLUME
(( ${#DB_LINES[@]} )) || bad "Aucune base trouvée dans [Databases]"
for l in "${DB_LINES[@]}"; do
  name="${l%%$'\t'*}"; dir="${l#*$'\t'}"; dat="${dir%/}/IRIS.DAT"
  if [[ -f "$dat" ]]; then
    sz="$(size_of "$dat")"; add_vol "$dat" "$sz"
    printf '  %-18s %-40s %-10s %s\n' "$name" "${dir%/}" "$(hs "$sz")" "$VOL_LAST"
  else
    printf '  %-18s %-40s %-10s %s\n' "$name" "${dir%/}" "-" "(IRIS.DAT absent)"
    [[ "$name" == IRISTEMP || "$name" == IRISLOCALDATA ]] || warn "IRIS.DAT introuvable pour $name ($dat)"
  fi
done
if (( ${#DB_LINES[@]} )) && printf '%s\n' "${DB_LINES[@]}" | grep -q '^IRISTEMP'; then
  warn "IRISTEMP est listée : base temporaire, recréée au démarrage, potentiellement volumineuse (voir README)"
fi

### 3. Journaux ##################################################################
title "Journaux transactionnels ([Journal])"
(( ${#JRN_DIRS[@]} )) || bad "Aucun répertoire de journal (CurrentDirectory / AlternateDirectory)"
SEEN_JRN=""
for l in "${JRN_DIRS[@]}"; do
  key="${l%%$'\t'*}"; dir="${l#*$'\t'}"
  if [[ -d "$dir" ]]; then
    if [[ "$SEEN_JRN" == *"|${dir%/}|"* ]]; then   # même répertoire déjà compté (Current = Alternate)
      printf '  %-22s %-30s %s\n' "$key" "${dir%/}" "(identique à un répertoire déjà compté)"; continue
    fi
    SEEN_JRN+="|${dir%/}|"
    sz="$(size_of "$dir")"; add_vol "$dir" "$sz"
    printf '  %-22s %-30s %-10s %s\n' "$key" "${dir%/}" "$(hs "$sz")" "$VOL_LAST"
  else
    printf '  %-22s %-30s %s\n' "$key" "${dir%/}" "(introuvable)"
    bad "Répertoire de journal introuvable : $dir"
  fi
done

### 4. WIJ et iris.cpf ############################################################
title "WIJ et configuration"
if [[ -f "$WIJ_FILE" ]]; then
  sz="$(size_of "$WIJ_FILE")"; add_vol "$WIJ_FILE" "$sz"
  printf '  %-12s %-40s %-10s %s\n' "IRIS.WIJ" "$WIJ_FILE" "$(hs "$sz")" "$VOL_LAST"
else
  printf '  %-12s %-40s %s\n' "IRIS.WIJ" "$WIJ_FILE" "(introuvable)"
  bad "IRIS.WIJ introuvable : $WIJ_FILE"
fi
sz="$(size_of "$CPF")"; add_vol "$CPF" "$sz"
printf '  %-12s %-40s %-10s %s\n' "iris.cpf" "$CPF" "$(hs "$sz")" "$VOL_LAST"

### 5. Volumes et snapshots #######################################################
title "Volumes qui portent les fichiers IRIS"
printf '  %-22s %-10s %-10s %-10s %-9s %s\n' "POINT DE MONTAGE" "FS" "IRIS" "LIBRE" "SNAPSHOT" "PÉRIPHÉRIQUE"
SNAP_OK=1
for i in "${!VOL_MPS[@]}"; do
  mp="${VOL_MPS[$i]}"; snap="$(snap_of "$mp")"
  [[ "$snap" == aucun ]] && SNAP_OK=0
  printf '  %-22s %-10s %-10s %-10s %-9s %s\n' "$mp" "$(fs_of "$mp")" "$(hs "${VOL_BYTES[$i]}")" \
    "$(hs "$(avail_of "$mp")")" "$snap" "$(src_of "$mp")"
done
(( ${#VOL_MPS[@]} > 1 )) && ok "${#VOL_MPS[@]} volumes distincts : la version 4 les snapshote tous pendant le même gel"
if (( IRIS_IN_CONTAINER )); then
  warn "conteneur : le type de snapshot affiché est celui du système de fichiers du conteneur ; vérifier le volume Docker sur l'hôte (docker volume inspect)"
elif (( SNAP_OK )); then
  ok "Tous les volumes sont snapshotables (version 4 possible)"
else
  warn "Au moins un volume n'est ni LVM, ni ZFS, ni btrfs : version 4 (snapshot) impossible pour ce volume"
fi

if command -v vgs >/dev/null 2>&1; then
  echo "  Espace libre dans les groupes de volumes LVM (pour dimensionner SNAP_SIZE) :"
  vgs --noheadings -o vg_name,vg_size,vg_free 2>/dev/null | sed 's/^/    /'
fi

### 6. Dimensionnement ##############################################################
title "Dimensionnement"
echo "  Taille totale à sauvegarder         : $(hs "$TOTAL")"
echo "  /backup local, version 3           : $(hs $(( TOTAL * 2 ))) minimum (1 copie locale + la nouvelle)"
if [[ -n "$BACKUP_MOUNT" ]]; then
  if command -v mountpoint >/dev/null 2>&1 && mountpoint -q "$BACKUP_MOUNT" 2>/dev/null; then
    av="$(avail_of "$BACKUP_MOUNT")"
    ok "$BACKUP_MOUNT est un point de montage ($(hs "$av") libres sur cette machine)"
    (( av >= TOTAL * 2 )) || warn "$BACKUP_MOUNT local : moins de 2 fois la taille à sauvegarder (version 3 limitée)"
  else
    warn "$BACKUP_MOUNT n'est pas un point de montage sur cette machine (utile seulement pour la version 3 ; pour les logs : voir README)"
  fi
fi

### 7. Outils et IRIS ################################################################
title "Environnement"
for c in rsync ssh awk; do
  if command -v "$c" >/dev/null 2>&1; then ok "$c"
  elif [[ "$c" != awk ]] && (( IRIS_IN_CONTAINER )); then warn "$c absent du conteneur (à utiliser côté hôte)"
  else bad "$c absent"; fi
done
for c in flock mountpoint findmnt timeout; do   # outils Linux : bloquants seulement sous Linux
  if command -v "$c" >/dev/null 2>&1; then ok "$c"
  elif [[ "$OS" == Linux ]]; then bad "$c absent"
  else warn "$c absent (outil Linux, requis par les scripts de sauvegarde)"; fi
done
for c in lvs zfs btrfs; do
  command -v "$c" >/dev/null 2>&1 && ok "$c présent (snapshot possible)" || echo "  [ -- ] $c absent"
done
if [[ ${EUID:-$(id -u)} -eq 0 ]]; then ok "exécuté en root"
elif (( IRIS_IN_CONTAINER )); then ok "utilisateur $(id -un) (irisowner dans le conteneur IRIS)"
else warn "pas root : lvs, vgs, zfs et btrfs peuvent être incomplets (la version 4 exige root)"; fi
# Binaire iris : IRIS_HOME, répertoire du cpf, puis PATH (conteneur : cpf dans /databases, binaires dans /usr/irissys)
IRIS_BIN=""
for c in "$IRIS_HOME/bin/iris" "$(dirname "$CPF")/bin/iris" "${ISC_PACKAGE_INSTALLDIR:-/usr/irissys}/bin/iris" "$(command -v iris 2>/dev/null)"; do
  [[ -n "$c" && -x "$c" ]] && { IRIS_BIN="$c"; break; }
done
if [[ -n "$IRIS_BIN" ]]; then
  ok "commande iris : $IRIS_BIN"
  IRIS_HELP="$("$IRIS_BIN" help 2>&1)"
  if grep -qi 'freeze' <<<"$IRIS_HELP"; then ok "iris freeze disponible"; else bad "iris freeze introuvable dans '$IRIS_BIN help' (voir README : API Backup.General.ExternalFreeze)"; fi
  if grep -qi 'thaw' <<<"$IRIS_HELP"; then ok "iris thaw disponible"; else bad "iris thaw introuvable dans '$IRIS_BIN help'"; fi
  "$IRIS_BIN" list 2>/dev/null | grep -E 'instance|directory|status' | head -4 | sed 's/^/    /'
else
  warn "commande iris introuvable (IRIS_HOME ou PATH ?)"
fi

### 8. Variables suggérées et verdict ###################################################
title "Variables pour les scripts"
if [[ -n "$IRIS_BIN" ]]; then echo "  IRIS_HOME=$(dirname "$(dirname "$IRIS_BIN")")"; else echo "  IRIS_HOME=$(dirname "$CPF")"; fi
(( IRIS_IN_CONTAINER )) && echo "  Données durables : $(dirname "$CPF") (volume Docker)"
echo "  Volumes (version 4) : ${VOL_MPS[*]}"
sizes=""
for mp in "${VOL_MPS[@]}"; do [[ "$(snap_of "$mp")" == lvm ]] && sizes+="$mp=<taille> "; done
[[ -n "$sizes" ]] && echo "  SNAP_SIZE_MAP=\"${sizes% }\"   # à dimensionner : données écrites pendant l'envoi"

title "Versions de script utilisables"
if (( IRIS_IN_CONTAINER )); then echo "  4 (snapshot)  : à vérifier sur l'hôte (volume Docker), non déterminable depuis le conteneur"
elif (( SNAP_OK )); then echo "  4 (snapshot)  : OUI, tous les volumes sont snapshotables  <- recommandée"
else                   echo "  4 (snapshot)  : NON (volume sans snapshot)"; fi
echo "  3 (copie loc.): possible si /backup local a la place et si la copie tient dans FREEZE_MAX (à mesurer)"
echo "  1, 2 (pull/push): gel = durée du transfert réseau ; réservé aux petites bases"

echo
echo "Bilan : $BLOCK point(s) bloquant(s), $WARN avertissement(s)."
exit $(( BLOCK > 0 ? 1 : 0 ))

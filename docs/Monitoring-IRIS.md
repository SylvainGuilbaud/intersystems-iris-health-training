# Supervision des instances IRIS : Prometheus, Loki, Grafana

Les deux instances IRIS (dev et prod), en local comme sur AWS, sont supervisées par la même pile, ajoutée à `docker-compose.yml`
par `docker-compose.monitoring.yml` :

| Service | Rôle | Réseau |
|---|---|---|
| `prometheus` | collecte toutes les 15 s `/api/monitor/metrics` des deux instances (via la Web Gateway) ; rétention 30 jours | réseau Docker seulement |
| `loki` + `alloy` | Alloy lit `messages.log` des deux instances (volumes `*_databases` en lecture seule) et le pousse dans Loki ; rétention 30 jours | réseau Docker seulement |
| `grafana` | tableaux de bord et exploration (dossier « IRIS ») | `127.0.0.1:3300` seulement |

Rien n'est publié sur le réseau. Sur AWS, seul le port 443 est ouvert : Grafana s'atteint par tunnel SSH, comme la console Keycloak.

```text
 iris-dev  ─┐                                             ┌──────────────┐
            ├─ /api/monitor/metrics ──> Web Gateway ──>   │ Prometheus   │ ─┐
 iris-prod ─┘   (iris_* système et interop,               └──────────────┘  │
                 training_* applicatives)                                    ├─> Grafana
 messages.log ──> Alloy ──> Loki ────────────────────────────────────────────┘
```

## Déploiement

```bash
./deploy-monitoring.sh --target aws            # prepare, up, iris, verify
./deploy-monitoring.sh --target local          # idem en local (la console IRIS demande un login : IRIS_LOGIN_USER / IRIS_LOGIN_PASSWORD)
./deploy-monitoring.sh --target aws verify     # une seule étape ; --dry-run affiche sans exécuter
```

Étapes : `prepare` (copie des fichiers vers l'hôte AWS, génération du mot de passe Grafana **sur la cible** dans
`monitoring/secrets.env`, validation du compose), `up` (les conteneurs IRIS ne sont pas touchés : `--no-deps`), `iris`
(enregistrement des métriques applicatives dans dev et prod), `verify`.

Accès à Grafana :

- local : <http://localhost:3300> (utilisateur `admin`, mot de passe dans `monitoring/secrets.env`) ;
- AWS : `ssh -i iris/key/IRIS-Health-TRAINING.pem -L 3300:localhost:3300 ubuntu@<hôte>` puis <http://localhost:3300> ;
  mot de passe : `grep GF_SECURITY_ADMIN_PASSWORD intersystems-iris-health-training/monitoring/secrets.env` sur l'hôte.

## Métriques applicatives de suivi de flux (`training_*`)

L'API de métriques s'exécute **sans authentification** et n'a accès qu'à `%SYS` ; on n'élargit pas ses droits. Le travail est donc
séparé en trois pièces, d'après le projet `todo` :

| Pièce | Où | Rôle |
|---|---|---|
| [adm.metrics.Collector](../iris/src/adm/metrics/Collector.cls) | `COMMON_CODE` (package `adm` mappé dans tous les espaces) | parcourt **tous les espaces d'interopérabilité** (ils sont créés à la volée : la liste est relue à chaque collecte), requête `Ens.MessageHeader`, les files, le journal d'événements, et range le résultat dans `^IRIS.Temp.AdmMetrics` (IRISTEMP, visible de tous les espaces) |
| [adm.metrics.Task](../iris/src/adm/metrics/Task.cls) | idem | tâche planifiée, toutes les minutes, `_SYSTEM` |
| [AdmSAM.Metrics](../iris/src/AdmSAM/Metrics.cls) | `%SYS` (package **non mappé** vers COMMON : l'API n'a aucun droit sur les bases COMMON) | classe SAM générique : publie le contenu du cache sous le préfixe `training_`. Ne fait aucune requête. |

Mesures (toutes des jauges ; Prometheus ajoute `instance` = `iris-health-training-dev` / `-prod`) :

| Métrique | Labels | Sens |
|---|---|---|
| `training_production_state`, `training_production_running` | `ns`, `production` | 1 en cours, 2 arrêtée, 3 suspendue, 4 en difficulté, 5 arrêt réseau |
| `training_flow_messages_recent` | `ns`, `source`, `target` | requêtes échangées entre deux composants sur 5 min (débit) |
| `training_flow_messages_day` | `ns`, `source`, `target`, `status` | idem sur 24 h, par statut (completed, error, queued, suspended…) |
| `training_flow_processing_seconds_avg` / `_max` | `ns`, `target` | délai création → fin de traitement (requêtes des 5 dernières minutes) |
| `training_flow_last_message_timestamp_seconds` | `ns`, `target` | dernière requête reçue par le composant (24 h) |
| `training_flow_queue_depth` | `ns`, `queue` | messages en attente dans la file de chaque composant |
| `training_flow_log_events_hour` | `ns`, `config`, `level` | erreurs / avertissements / alertes du journal d'événements sur 1 h |
| `training_hl_messages_day` | `ns`, `source`, `type` | messages HL7 par structure (ADT_A01, ORU_R01…) sur 24 h |
| `training_metrics_collect_seconds`, `_timestamp_seconds`, `training_metrics_errors{ns,id}` | | santé de la collecte elle-même |

En plus, `Install` active dans chaque espace les métriques d'interopérabilité natives d'IRIS (`iris_interop_*`).

**Ajouter une mesure** : ne modifier que `CollectNamespace` dans `Collector.cls` : `Set pM("nom",..Key("ns",pNS,"label","valeur"))=valeur`,
puis recharger (`./deploy-monitoring.sh --target aws prepare iris`). La classe SAM n'a jamais à changer.

Particularités :

- `Ens.MessageHeader` renvoie les noms de composants **en majuscules** (collation SQLUPPER) : `Collector` rétablit la casse réelle à partir de la
  configuration de la production et des files.
- Une collecte prend de quelques ms à quelques secondes selon le volume (≈ 9 s mesurées sur dev, qui contient une file de 535 000 messages) ;
  elle est visible dans `training_metrics_collect_seconds` (tableau « IRIS · Flow tracking », ligne « Health of the measures »).

## Tableaux de bord (dossier IRIS)

Générés par [monitoring/grafana/gen_dashboards.py](../monitoring/grafana/gen_dashboards.py) (les JSON sont versionnés ; Grafana relit le dossier toutes les 30 s).

- **IRIS · Flow tracking** : état des productions, débit par composant, messages par statut, délais, files, âge du dernier message, messages non livrés, erreurs du journal, HL7 par structure, santé de la collecte ;
- **IRIS · System** : CPU, mémoire, références globales, lectures/écritures, sessions web, SQL, journal, bases et disques ;
- **IRIS · Logs** : `messages.log` des deux instances (filtres instance, gravité, texte).

## Exploitation

| Action | Commande |
|---|---|
| état de la pile | `docker compose -p iris-health-training -f docker-compose.yml -f docker-compose.monitoring.yml ps` |
| cibles Prometheus | `docker exec iris-health-training-prometheus wget -qO- http://localhost:9090/api/v1/targets` |
| rejouer l'enregistrement IRIS | `./deploy-monitoring.sh --target aws iris` (idempotent) |
| arrêter la supervision | `docker compose -p iris-health-training -f docker-compose.yml -f docker-compose.monitoring.yml stop prometheus loki alloy grafana` |
| retirer côté IRIS | `Do ##class(SYS.Monitor.SAM.Config).DeleteApplicationClass("AdmSAM.Metrics")` (%SYS) et supprimer la tâche « adm - application flow metrics (Prometheus) » |

Dépannage :

| Symptôme | Cause probable |
|---|---|
| aucune série `training_*` sur `/api/monitor/metrics` | classe SAM non enregistrée ou compilée ailleurs que dans `%SYS` : rejouer l'étape `iris` |
| `training_metrics_collect_timestamp_seconds` n'avance plus | tâche planifiée suspendue (Portail > Opérations > Gestionnaire de tâches) |
| `training_metrics_errors{id=…}` | un bloc de mesure a échoué dans cet espace (le reste est publié) ; reproduire la requête dans l'espace indiqué |
| Alloy : `timestamp too old` | lignes de `messages.log` de plus de 30 jours : ignorées (filtre `stage.drop`) |

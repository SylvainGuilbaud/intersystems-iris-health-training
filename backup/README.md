# Sauvegarde PUSH de l'IRIS non-container (EC2) vers le Mac

Seule l'instance `IRIS` installée sur l'hôte Ubuntu (`/usr/irissys`) est sauvegardée, pas les conteneurs dev/prod.

```
EC2 (cron 02:00 UTC)                                  Mac
iris_backup_push.sh                                   iris_backup_receiver.sh (commande SSH forcée)
  1. contrôles (liaison, espace)                      ~/backup/iris-aws/<AAAA-MM-JJ_HHMMSS>/
  2. iris freeze  → copie LOCALE bornée → iris thaw          databases/ journals/ wij/ cpf/
  3. push rsync HORS gel, via 127.0.0.1:2222  ───────►  3 sauvegardes conservées, LAST_SUCCESS
        ▲
        └── tunnel inverse ouvert PAR le Mac (launchd) : ssh -R 127.0.0.1:2222:localhost:22 ubuntu@EC2
```

Sécurité : l'EC2 n'ouvre aucun accès entrant sur le Mac au-delà du tunnel. Sa clé (`~/.ssh/id_backup_mac` sur l'EC2) est limitée
côté Mac par `command=…,restrict,from=127.0.0.1` : pas de shell, rsync en écriture seulement sous `~/backup/iris-aws`.

## Installation (depuis le Mac)

```bash
backup/deploy-backup.sh            # mac key ec2 tunnel test   (test = DRY_RUN, rien n'est gelé)
backup/deploy-backup.sh cron       # planifie la nuit (CRON_SCHEDULE="0 2 * * *" par défaut, heure UTC de l'EC2)
```

Prérequis Mac : Connexion à distance activée (`sudo systemsetup -setremotelogin on`), dossier personnel non modifiable par le groupe
(sshd refuse sinon la clé), `brew install rsync` (le rsync de macOS est openrsync). Le Mac doit être allumé, avec le tunnel actif, à l'heure du cron.

## Authentification IRIS pour `iris freeze`

L'authentification par système d'exploitation est désactivée sur l'instance : `iris freeze` demande un identifiant.
Au choix : activer l'authentification OS pour `%Service_Console` (et un utilisateur IRIS correspondant à `ubuntu` avec le rôle
`%Manager` ou équivalent), ou créer un utilisateur IRIS dédié et poser sur l'EC2 `~/.iris_backup_credentials` (mode 600) :

```
IRIS_BACKUP_USER=backup
IRIS_BACKUP_PASSWORD=...
```

## Exploitation

- Journal : `~/iris-backup/iris_backup.log` sur l'EC2 ; tunnel : `~/Library/Logs/iris-backup-tunnel.log` sur le Mac.
- Envoi échoué : code 3, la copie locale reste dans `~/iris-backup/stage/<date>` (à supprimer à la main une fois envoyée).
- Si IRIS reste gelé après un arrêt brutal : `iris thaw IRIS` sur l'EC2.
- Restauration : réinstaller la même version d'IRIS, puis remettre `databases/`, `wij/`, `cpf/` et `journals/` sous leurs chemins d'origine.

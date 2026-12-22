# Data placement and backups

Where the irreplaceable data lives, and how it gets two more copies every night: one in the house
and one offsite in Backblaze B2.

## Why it is arranged this way

In October 2026 the USB-SSD of k3s-worker1 hung and took the only copy of the photo library
offline for five days ([decisions.md](decisions.md#2026-10-10--important-data-on-k3s-master-in-three-copies)).
Two rules came out of it:

1. **Important data lives on `k3s-master`'s NVMe.** `k3s-worker1` is a *disposable* node:
   tainted `homelab.yuandrk.net/disposable=true:NoSchedule`, it runs only DaemonSets and holds
   the backup repository, which is a second copy and never the only one.
2. **Nothing exists in one copy.** Every night restic backs `k3s-master` up twice: to
   `k3s-worker1` and to Backblaze B2.

| Copy | Where | What | Protects against |
|------|-------|------|------------------|
| 1 (live) | k3s-master NVMe, `/srv/data` | everything | — |
| 2 (local) | restic repo on k3s-worker1 | everything | master's disk dying, a bad delete (snapshots) |
| 3 (offsite) | restic repo in B2 bucket `homelab-backup-yuandrk` | everything except Immich `thumbs/` and `encoded-video/` | fire, theft, a power surge taking out the whole house |

## Where the data lives

| Data | Location on k3s-master | How the pod reaches it |
|------|------------------------|------------------------|
| Immich library: originals, uploads, Immich's own nightly DB dumps (`backups/`), thumbs, encoded video | `/srv/data/immich` | hostPath. Static PV `immich-library-local` in [apps/immich/base/pv.yaml](../apps/immich/base/pv.yaml) |
| ActualBudget (SQLite) | `/srv/data/actualbudget` | Not mounted: the app is [removed](decisions.md#removed-apps), its data is kept |
| Kite | `/var/lib/rancher/k3s/storage/pvc-*` | local-path PVCs |
| Database dumps taken by hand: before an upgrade that migrates a DB, or after an app is stopped (`pg_dump -Fc`, `mysqldump`) | `/srv/data/db-dumps/<app>/` (root, 0700) | Not mounted |
| Consistent copies of live state, rewritten before each backup run: ActualBudget's SQLite files, the k3s datastore and join token, Hermes' home, Syncthing's config and keys | `/srv/data/host-state/` (root, 0700) | Not mounted ([below](#consistent-copies)) |

The folder is also exported over NFS to k3s-worker3. Nothing mounts it since Immich moved to
k3s-master; it goes when that node is wiped. The export is host config outside git:

```
# /etc/exports.d/immich.exports on k3s-master
/srv/data/immich 10.10.0.5(rw,sync,no_subtree_check,no_root_squash)
```

`sync` is deliberate, since originals land here and an acknowledged write must be on disk.
`no_root_squash` is needed because Immich writes as root. Only k3s-worker3 is allowed.

## Not in the backup

- The live files of Immich's PostgreSQL and Fleet's MySQL, Prometheus' history, and the models
  Immich's machine learning downloads. They are on
  k3s-master, under a path restic does back up, so both units skip them with
  `--exclude '/var/lib/rancher/k3s/storage/*_NAME-*'` for `apps_data-immich-postgres`,
  `apps_data-fleet-mysql`, `monitoring_prometheus` and `apps_immich-machine-learning`
  (this one without the last `-`). Dumps cover the two databases: Immich writes
  its own at 02:00 UTC into the library's `backups/`, and the
  [fleet-mysql-dump CronJob](../apps/fleet/base/mysql-dump.yaml) writes
  `/srv/data/db-dumps/fleet/fleet-nightly.sql.gz` at 04:30 UTC.
- Hermes' code, runtimes, caches, logs and its own backups under `~/.hermes`, which a reinstall
  or restic's history replace. Its config, keys, memory and kanban are copied
  ([below](#consistent-copies)).
- Cluster objects: git is the source of truth, apart from what [off-git.md](off-git.md) lists.
  The datastore itself is copied, so a rebuilt master can keep the cluster and its join token.

## The backup

restic runs on the k3s-master **host** (systemd), not in k3s, because a restore must not depend
on the cluster being healthy. Both repositories use the same password and the same chunker parameters,
so `restic copy` between them deduplicates if it is ever needed.

### Local copy (k3s-worker1)

| Piece | Where |
|-------|-------|
| Repository | `sftp:restic-worker1:/srv/backup/restic` (k3s-worker1's SSD) |
| Settings | `/etc/restic/restic.env` |
| Password | `/etc/restic/password` (0600). **A copy lives in 1Password, vault `homelab`, item `restic homelab`. Without it the repository is unreadable.** |
| Nightly | `restic-backup.timer`, 05:30 UTC: `backup /srv/data /var/lib/rancher/k3s/storage`, then `forget --keep-daily 7 --keep-weekly 4 --keep-monthly 6 --prune` |
| Weekly check | `restic-check.timer`, Sunday 07:00 UTC: `check --read-data-subset=5%` |
| SSH to the repo | root's key `/root/.ssh/restic_worker1`, host alias `restic-worker1` in `/root/.ssh/config` (15 s keepalive, so a hung worker1 fails the run instead of hanging it) |

On k3s-worker1 the repository belongs to the system user `restic` (shell `nologin`, home
`/srv/backup`). Its key is pinned to SFTP in `/srv/backup/.ssh/authorized_keys` with
`restrict,command="internal-sftp"`, so sshd needs no config change and the key cannot open a
shell.

### Offsite copy (Backblaze B2)

| Piece | Where |
|-------|-------|
| Repository | `s3:https://s3.eu-central-003.backblazeb2.com/homelab-backup-yuandrk/restic`, through B2's S3 API, which restic recommends over its native B2 backend |
| Bucket | `homelab-backup-yuandrk`: private, no Object Lock. Lifecycle: a deleted file stays recoverable for 30 days (with the S3 API a delete only hides it) |
| Credentials | `/etc/restic/b2.env` (root, 0600). The application key `restic-homelab-no-delete` is limited to this one bucket and has no `deleteFiles` or `writeBucketLifecycleRules`: it can hide files, which is all restic's prune needs, but not erase them or shorten the 30 days. The web console cannot make such a key, only the API or CLI with the master key. 1Password: vault `homelab`, item `Backblaze B2 — restic homelab` (fields `keyID (B2_ACCOUNT_ID)` and `applicationKey`) |
| Password | the same `/etc/restic/password` (1Password item `restic homelab`) |
| Nightly | `restic-b2-backup.timer`, 06:15 UTC, after the local run. Same paths, minus Immich `thumbs/` and `encoded-video/`, which Immich regenerates. `--limit-upload 5120` (5 MiB/s, well under k3s-master's Wi-Fi uplink, so the Cloudflare tunnel stays usable). Retention: `--keep-daily 7 --keep-weekly 4 --keep-monthly 12` |
| Monthly check | `restic-b2-check.timer`, first Sunday 08:00 UTC: `check --read-data-subset=2%` |

The 30 days and the restricted key exist because root on k3s-master is not a boundary: anything
with sudo there can read this file and run `restic forget`. Whatever it deletes
can be brought back from the hidden versions within 30 days. The copy on k3s-worker1 has no such
protection, and neither has the Obsidian vault's own B2 backup
(`~/.config/systemd/user/vault-backup.*`, bucket `obsidian-backup-yuandrk`), whose key in
`~/.restic-env` anything running as `yuandrk` can read. Hermes no longer can reach any of them
([decisions.md](decisions.md#2026-12-22--hermes-runs-as-its-own-user)).

The B2 account must allow more than the free 10 GB: Backblaze → Caps & Alerts → a daily storage
cap above $0, which needs a payment method on the account. The cap is per account, so it covers
the Obsidian bucket too. If it ever falls back to the free tier, every upload to the account fails
with `storage cap exceeded`. A raised cap takes up to 10 minutes to apply.

### Consistent copies

A file-level copy of a SQLite database that is being written can be torn. So before each of the
two nightly runs, `restic-pre-backup` writes consistent copies under `/srv/data/host-state`,
which the runs already include. The live files are still backed up as they are; on a restore,
take the databases from `host-state`.

| Directory | What | How |
|-----------|------|-----|
| `actualbudget/` | every SQLite file under `/srv/data/actualbudget`, same relative paths | `sqlite3 .backup`, as the file's owner, then `PRAGMA quick_check` |
| `k3s-server/` | `db/state.db` and `token` from `/var/lib/rancher/k3s/server` | the same for `state.db`; `token` copied as is |
| `hermes/` | `/home/hermes/.hermes`, minus code and runtimes (`hermes-agent/`, `tools/`, `installs/`, `node/`, `venvs/`, `bin/`), `cache/`, `logs/`, and Hermes' own `backups/` and `state-snapshots/` | `rsync`, hard-linking what did not change since the last copy, then each SQLite file in it replaced by a `.backup` copy |
| `syncthing/` | `config.xml`, `cert.pem` and `key.pem` from `~/.local/state/syncthing`: its folders and its device identity | copied as is |

| Piece | Where |
|-------|-------|
| Script | `/usr/local/bin/restic-pre-backup` (root, 0755), from [runbooks/restic-pre-backup.sh](runbooks/restic-pre-backup.sh). Needs `sqlite3` and `rsync` |
| Hook | drop-in `pre-backup.conf` in `restic-backup.service.d/` and `restic-b2-backup.service.d/` |

```ini
# /etc/systemd/system/restic-{,b2-}backup.service.d/pre-backup.conf
[Service]
ExecStartPre=/usr/local/bin/restic-pre-backup
```

Each section is built in a scratch directory and swapped in only when complete, so a failure
keeps the previous night's copy. The hook has no leading `-` on purpose: a failure fails the run,
and healthchecks.io emails about it, at the cost of that night's snapshot.

`host-state/k3s-server/token` and `hermes/.env` hold credentials. They sit in a root-only
directory and in the encrypted repositories, like the rest.

### Monitoring

Each of the four units reports to its own check on healthchecks.io when it stops: the bare URL on
success, `/fail` with the last 40 lines of the run's log on failure. healthchecks.io emails when a
run fails, and also when none arrives on time: each check follows its timer's `OnCalendar`, with
three hours of grace for the backups and six for the checks
([monitoring.md](monitoring.md#alerts)).

| Piece | Where |
|-------|-------|
| Hook | drop-in `healthchecks.conf` in each `restic-*.service.d/`: `ExecStopPost=-/usr/local/bin/restic-healthchecks ${HC_…}` |
| Helper | `/usr/local/bin/restic-healthchecks` |
| Ping URLs | `/etc/restic/healthchecks.env` (root, 0600), copied from the 1Password item `healthchecks` ([secrets.md](secrets.md#vault-items-used-outside-the-cluster)) |

The drop-ins load the env file and run the helper with a leading `-`, so neither a missing file
nor a failed ping can fail a backup. A ping that never arrives still ends in an email, because
the check then misses its schedule.

### Day-to-day

```bash
ssh k3s-master systemctl list-timers 'restic-*'
ssh k3s-master sudo journalctl -u restic-backup -u restic-b2-backup --since yesterday
ssh k3s-master "sudo bash -c 'set -a; . /etc/restic/restic.env; restic snapshots'"   # local
ssh k3s-master "sudo bash -c 'set -a; . /etc/restic/b2.env; restic snapshots'"       # B2
ssh k3s-master sudo systemctl start restic-backup      # run the local one now
```

### Restore

Last tested 2026-12-22 from B2 into a scratch directory on k3s-master, about 20 seconds for
ActualBudget (live files and `host-state/`) and Immich's newest DB dump. The `host-state/` copies
and the dump were identical to the ones on disk (sha256), and the SQLite files passed
`integrity_check`. The dump then loaded without errors into a throwaway PostgreSQL 16 on
k3s-worker3 (`initdb` in a scratch directory, socket only, `shared_preload_libraries=vchord`, an
`immich` role created first), with the same row counts and schema as the live database.

```bash
# On k3s-master. Restore into a scratch dir first, then move into place.
sudo bash -c 'set -a; . /etc/restic/restic.env
  restic restore latest --target /tmp/restore --include /srv/data/actualbudget'
# restic keeps the full path: the files land in /tmp/restore/srv/data/actualbudget
```

Stop the app before moving data into place, and keep Flux from scaling it back up: for a plain
Deployment such as ActualBudget, `flux suspend kustomization apps` and scale it to 0; for Immich,
`flux suspend helmrelease immich -n apps` and scale `immich-server` to 0. Resume afterwards.

For ActualBudget, take its SQLite files from `/srv/data/host-state/actualbudget` in the same
snapshot and copy them over the restored live ones before starting the app. Copy them as the
directory's owner, and leave out the live files' `-wal` and `-shm`.

For Hermes, stop `hermes-gateway.service`, restore `/srv/data/host-state/hermes` into
`/home/hermes/.hermes`, owned by `hermes`, reinstall the code if `hermes-agent/` is gone, and start it again.

The k3s datastore is restored only when rebuilding k3s-master
([runbook](runbooks/rebuild-k3s-master.md#4-k3s-server)).

If k3s-master itself is gone, any machine with restic and the password from 1Password can read
the local repository. Its SFTP key lived on k3s-master, though, so reach `/srv/backup/restic`
through your own login to k3s-worker1 and sudo.

If the whole house is gone, any machine with restic and the two 1Password items can restore from
B2:

```bash
export AWS_ACCESS_KEY_ID=…  AWS_SECRET_ACCESS_KEY=…     # from "Backblaze B2 — restic homelab"
export RESTIC_REPOSITORY=s3:https://s3.eu-central-003.backblazeb2.com/homelab-backup-yuandrk/restic
restic snapshots                                         # asks for the "restic homelab" password
restic restore latest --target ./restore
```

A restore from B2 has no thumbnails or encoded videos. Immich rebuilds them once the library is
back: Administration → Jobs → Generate Thumbnails / Transcode Videos, "All".

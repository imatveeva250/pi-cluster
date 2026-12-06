# 0014: A weekly restore check for the backups

## Status

Accepted (2026-12-05)

## Context

Vaultwarden is backed up every night ([0008](0008-backups-restic-r2.md)). The nightly job proves that writing a backup works. It says nothing about reading one back. I tested the restore by hand three times in November, and each test only proved that the backup was good on that day.

After the restore drill I got feedback that deleting production data is not how a restore gets tested at work: the usual way is a non-destructive test, where the latest backup is restored somewhere else and checked. I had done that once by hand too. A check I have to remember is a check that stops happening.

## Decision

A second CronJob in the app's namespace, `vaultwarden-restore-check`, restores the newest snapshot every Sunday and checks that it is usable.

- **It checks the restored copy only, not the live data.** The pod mounts no PVC. It restores from R2 into an `emptyDir`, which is the real disaster case: the node is gone and the off-site copy is all there is. Without the PVC it also can't block a PVC deletion (completed backup pods did that during the drill) and can't damage live data through a mistake.
- **The checks, in order.** The newest snapshot is younger than 48 hours; it restores; `PRAGMA integrity_check` returns `ok`; the `users` table has at least one row (a valid but empty database would pass the integrity check); `rsa_key.pem` exists and isn't empty (without it every client is logged out). The first failure ends the job with a non-zero exit code.
- **The age check comes first** because an old snapshot restores perfectly. If backups stopped arriving, every later check would still pass.
- **Same image as the backup**, [`pvc-backup`](https://github.com/imatveeva250/pvc-backup), with a second script, `restore-check.sh` (added in 0.2.0). The CronJob sets `command`, which replaces the image's entrypoint. The restore is then done by the same restic version that wrote the backup. What to check comes from environment variables (`SQLITE_DBS`, `CHECK_SQL`, `EXPECT_FILES`), so the script isn't tied to Vaultwarden.
- **Sunday 05:15 Europe/Amsterdam.** After the 03:30 backup, so it tests that morning's snapshot; after the node's own updates at 04:30 ([0012](0012-unattended-upgrades.md)); before Renovate at 07:00 (on the node until [0015](0015-renovate-on-github-actions.md)). Weekly, because the daily backup alert already covers "did it run".
- **Its own healthchecks.io check.** With the backup's check, a failed restore would show up as a failed backup. The ping URL is one more key in the same SOPS Secret, `HC_RESTORE_PING_URL`. The CronJob loads the whole Secret with `envFrom` and sets `HC_PING_URL` from that key with `env`; an explicit `env` entry wins over `envFrom`, so the script needs no special case. As with the backup, `KubeJobFailed` covers a run that fails, and healthchecks.io covers a run that never starts.
- **Hardened like the backup pod**, but as UID 10001, the image's own user: it reads no app files, so it doesn't need the app's UID. The restore volume has a `sizeLimit`, so a restore that grows past it gets the pod evicted instead of filling the node's disk.

## Consequences

- Tested on 2026-12-05. A manual run restored that morning's snapshot and passed every check, and only the restore check on healthchecks.io received the pings. Then a run with the age limit set to 0 hours failed on purpose: healthchecks.io reported the check down within a minute, and `KubeJobFailed` arrived about 15 minutes later. A check that has never failed might not be able to.
- The script reads the snapshot's time only when it is in UTC (ending in `Z`), which is what the backup pods write. Any other format fails the check instead of guessing the age.
- It doesn't compare with the live database. A backup of the wrong thing, for example a database the app had emptied itself, is only caught in its worst form (no users). The manual side-by-side test stays in the [runbook](../runbooks/restore-a-pvc.md#non-destructive-restore-test) for a deeper look.
- The job uses the backup's R2 token, which can also write and delete. restic writes a lock file into the repository even when it only reads.
- A new app with a backup gets its own restore check CronJob, with its own values for the three variables and its own healthchecks.io check.
- Alternatives considered:
  - **Comparing the restored database with the live one.** It needs the PVC, and live data changes after 03:30, so an automated comparison would alert on normal use.
  - **Velero or k8up**, which can test restores too. Both run a controller all the time; see [0008](0008-backups-restic-r2.md).
  - **A read-only R2 token with `restic --no-lock`.** Better least privilege, but a second token to rotate and one more value in the copy kept outside. Not done for now.
  - **Running the check after every backup.** Restoring is the expensive half, and weekly is enough to notice a problem while seven daily snapshots still exist.

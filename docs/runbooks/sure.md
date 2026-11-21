# Sure personal finance

Sure runs on `hl-node-03`, with a native Tailscale Service named `sure`:
**https://sure.tailbc181.ts.net**. Approve node03 as a host for `svc:sure` and
restrict client access with Tailscale grants. There is no public ingress.
The web listener is `127.0.0.1:3040`; PostgreSQL 16 and Redis use loopback ports
5435 and 6381. Sure still requires its own login.

## First use

After deployment, create the initial administrator account through the web UI.
Then close self-service registration in Settings → Self-Hosting → Onboarding
and enable MFA; retain your password and MFA recovery codes securely.

Both web and worker use `mailrise.tailbc181.ts.net:25`, sending as
`sure@minastas.ninja`. SMTP uses no login or implicit TLS; Tailscale encrypts the
network path. Mailrise's wildcard routing forwards messages to the owner's
private notification destination, **not** each recipient's email inbox. The owner
approved that destination for financial notifications and password-reset links.
Keep its readership restricted: a reset link can grant account access. Do not
enable multi-user recovery through this route without reviewing that policy.

After deployment, verify node03 can reach Mailrise and request a password reset
for your account. Confirm the notification arrives and links to
`https://sure.tailbc181.ts.net`; SMTP acceptance alone does not prove delivery.

Connect SimpleFIN through Sure's bank-sync settings using a new one-time setup
token generated in SimpleFIN. Enter that token only in Sure, not in Nix or chat.
Review imported accounts, balances, holdings, and transfers against statements.
Institution connectivity does not guarantee holdings or cost-basis coverage.
The background worker performs scheduled syncs even when the browser is closed.
No external AI credentials are supplied. Product-usage monitoring is disabled.

## Deployment checks

Build `nixosConfigurations.hl-node-03.config.system.build.toplevel` and the
`checks.x86_64-linux.remaining-services` contract before signed publication.
Comin automatically activates published main revisions; publication is deployment.

After activation, check these units and their journals:

- `postgres-sure.service`
- `redis-sure.service`
- `podman-sure.service`
- `podman-sure-worker.service`
- `tailscale-service-sure.service`

The web entrypoint prepares/migrates the database. The worker waits for the web
health check before starting. Verify `/up` locally and HTTPS/login from an
authorized Tailscale client; local advertisement is not proof of approval.

## Secrets and recovery

`secrets/hosts/hl-node-03/sure.yaml` contains the SOPS-encrypted database password,
`SECRET_KEY_BASE`, and all three explicit Active Record encryption keys. Only the
administrator and node03 recipients can decrypt it. The runtime file is
`/run/secrets/sure-env`, root-only. Preserve this encrypted file and independently
escrow the administrator's age key: database backups without the original keys
cannot recover encrypted provider credentials. Never regenerate keys on upgrades.

State is stored in `/var/lib/sure` (container UID/GID 1000); PostgreSQL data is in
`/var/lib/postgres-sure`. `sure-db` makes hourly logical dumps; `sure-files` copies
uploads daily. Both use the fleet's encrypted Restic destination and run online.
They are not atomic with each other. Before an upgrade requiring a coordinated
recovery point, stop **both** web and worker, run both backup jobs, and retain
their snapshot IDs with the current image digest and encrypted secret file.

Run `fleet-restore sure-db --snapshot latest --rehearsal` and the equivalent
`sure-files` rehearsal after first deployment. The database rehearsal restores
into a disposable database; the files rehearsal only validates the payload.
Actual restores stop both application services and restart them after each job.
Do not treat two successive restores as an atomic recovery: isolate outbound
provider access during recovery, restore matching snapshots, and review the
database and attachments before reconnecting. Do not run a restored worker
alongside the original: duplicate bank syncs can consume or invalidate tokens.

Redis holds the durable job queue but is not backed up. On disaster recovery,
start with an empty queue, review interrupted imports/syncs under Sure's
background-job settings, and trigger fresh syncs as needed. Do not replay old
one-time-token connection jobs.

Sure is pinned to v0.7.6-hotfix.2 by image digest. Read release notes, take
backups, update both web and worker together, and test migrations before an
upgrade. Rolling back NixOS alone does not roll back a migrated database.

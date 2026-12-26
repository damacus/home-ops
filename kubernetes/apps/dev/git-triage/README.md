# Git Triage

Git Triage runs at `https://git-triage.ironstone.casa` behind the internal Traefik
Gateway. Basic Auth is explicitly disabled for this deployment. External DNS
manages the hostname.

The image is built and published by the Git Triage GitHub CI workflow after its
application and browser jobs pass on main. Use the digest recorded by that job;
never publish or deploy a workstation-built image. The GHCR package is public.

Flux deploys the CNPG database first, then the migration Job, and finally the
application and route. Each PostgreSQL instance requests 75 GiB on its own node
with `openebs-hostpath`. Check free space on both nodes before replacing an
instance. The storage class does not support in-place expansion.

Git Triage runs without continuous WAL uploads or scheduled database backups.
Both local instances still use PostgreSQL streaming replication. If both disks
fail, rebuild the database and reconnect the providers. GitHub and GitLab can
resupply available upstream data. Local decisions, rules, snoozes, credentials
and preferences can be lost.

Keep the existing ObjectStore and suspended ScheduledBackup. Existing objects
under `git-triage/` remain subject to retention. To resume protection, configure
the Barman Cloud WAL plugin with a fresh archive destination, verify uploads
and take a new base backup before resuming the schedule. Recovery cannot cross
the gap in the archive.

The pre-existing `dev` Secrets `git-triage-runtime-db`, `git-triage-runtime`, and
`git-triage-migration` contain the database login, application signing/encryption
keys, retained Basic Auth credentials and migration login. The application does
not read the retained Basic Auth credentials. Secret values are not committed.
CNPG also owns the generated `git-triage-app` and `git-triage-superuser` Secrets.
Migration credentials are never mounted into the application container.

GitHub OAuth uses the `github_client_id` and `github_client_secret` keys in the
runtime Secret, read through private files. The OAuth app callback is
`https://git-triage.ironstone.casa/auth/github/callback`. Keep token expiration
enabled; the application rotates the encrypted token pair before expiry. An
interrupted or failed refresh requires reconnecting through Settings rather than
replaying the refresh token. Existing PAT connections remain supported.

Keep `+Q 65536` in `ERL_FLAGS`: the container runtime's large file-descriptor
limit can otherwise make Erlang reserve more than 1.5 GB for the port table.

After the application and browser checks pass on main, CI publishes the ARM64
image as `build-<run number>.<attempt>`. Renovate groups the application and
migration image digests with the matching migration Job name and automatically
merges the update after the repository checks pass. Flux runs the migration
before rolling out the application.
Confirm all three Flux Kustomizations are Ready, `/health/ready` returns 200 over
HTTPS, product pages open without a Basic Auth prompt, and anonymous LiveView
connections and interactions work. Do not seed demo fixtures in production.

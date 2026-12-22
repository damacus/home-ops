# Cinc Boxes

The Vagrant registry and publishing portal are available at `https://boxes.ironstone.casa` on the internal Traefik gateway. Flux reconciles the scoped RustFS bucket bootstrap, CloudNativePG and the application in that order.

- `cinc-boxes` stores immutable box bytes, public Vagrant metadata and multipart staging in RustFS. The initial inventory is 338.04 GiB. Verify at least 400 GiB free on the RustFS data mount before seeding, including upload staging and promotion copies.
- `cnpg-cinc-boxes` stores Barman database backups. Back up the database and the artifact bucket together.
- 1Password provides `rustfs-cinc-boxes` and `rustfs-cnpg-cinc-boxes` with `username` and `password` properties. `cinc-boxes-bento-publisher` exposes its `password` SHA-256 digest to External Secrets, and its separate `publisher-token` field holds the raw Bento publisher token.
- Coordinate RustFS credential rotations with a rerun of the bucket bootstrap job. External Secrets refreshes credentials independently of the one-shot job. Verify the replacement identity against its bucket before rolling clients onto it.
- Run the upstream Cinc Boxes `scripts/configure-bucket.mjs` with bucket-admin credentials once to enable lifecycle cleanup for incomplete promotion uploads. The app expires abandoned staging sessions separately.
- Run the upstream `scripts/import-boxes.mjs` from a host that can read the box archive share. Pass a verified current-only plan beside its retained catalogue files, the archive directory, registry origin and `--publish`, with the raw token in `BOX_IMPORT_TOKEN`. Select the latest release of each retained name and import its verified variants together. The 22 December 2026 check matched all 297 current archives across 43 names against retained sizes and SHA-256 digests. The import plan includes 293 variants (326.53 GB). Hold four QEMU entries whose metadata declares Libvirt. These are Ubuntu 26.04 on AMD64 and ARM64, plus Fedora 43 and Fedora Latest on ARM64. Keep earlier fixtures out of the import plan. Verify the older and newer Ubuntu 24.04 releases by name in Vagrant before seeding the rest.

## Protected registry rollout

Register two confidential OAuth clients for the private registry. Set the GitHub callback to `https://boxes.ironstone.casa/auth/github/callback` and the GitLab.com redirect URI to `https://boxes.ironstone.casa/auth/gitlab/callback`. GitHub uses `read:user` and GitLab uses `read_user`. Store the four fields `github-client-id`, `github-client-secret`, `gitlab-client-id` and `gitlab-client-secret` in the `cinc-boxes-oauth` item in the `home-ops` vault.

Before upgrade, verify both apps and the four fields. Confirm the legacy publisher can still authenticate. Close both internal routes, drain uploads and suspend reconciliation for the application during maintenance. Scale the old deployment to zero and confirm background publication and expiry workers have stopped. Record a RustFS checkpoint and take a matching CNPG backup. Resume reconciliation with the pinned image after both backups complete. Keep both available for recovery. Recreate prevents old sign-in handlers from running alongside the linked identity schema. Verify all three replicas and both OAuth redirects through the service before reopening the internal routes.

Sign in with the bootstrap GitHub account first. Connect GitLab from **Account → Connected accounts** before attempting standalone GitLab sign-in. Verify the same registry ID and administrator access after signing in again through GitLab. Verify anonymous browsing, denied anonymous downloads, authenticated range requests and a named Vagrant update before replacing any legacy publisher credentials.

Keep traffic closed if migration or authorisation fails. Prefer a forward fix. If a rollback is necessary, restore a consistent database and object-store checkpoint with its matching image. The previous version does not enforce protected downloads or linked account ownership.

Before public launch, agree a service-wide bandwidth ceiling with the host, configure `BOX_EGRESS_BYTES_PER_SECOND` and verify aggregate throughput across all three replicas. The private deployment leaves this setting unset.

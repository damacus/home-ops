# Cinc Boxes

The Vagrant registry and publishing portal are available at `https://boxes.ironstone.casa` on the internal Traefik gateway. Flux reconciles the scoped RustFS bucket bootstrap, CloudNativePG and the application in that order.

- `cinc-boxes` stores immutable box bytes, public Vagrant metadata and multipart staging in RustFS. The initial inventory is 338.04 GiB. Verify at least 400 GiB free on the RustFS data mount before seeding, including upload staging and promotion copies.
- `cnpg-cinc-boxes` stores Barman database backups. Back up the database and the artifact bucket together.
- 1Password provides `rustfs-cinc-boxes` and `rustfs-cnpg-cinc-boxes` with `username` and `password` properties. `cinc-boxes-bento-publisher` exposes its `password` SHA-256 digest to External Secrets, and its separate `publisher-token` field holds the raw Bento publisher token.
- Coordinate RustFS credential rotations with a rerun of the bucket bootstrap job. External Secrets refreshes credentials independently of the one-shot job. Verify the replacement identity against its bucket before rolling clients onto it.
- Run the upstream Cinc Boxes `scripts/configure-bucket.mjs` with bucket-admin credentials once to enable lifecycle cleanup for incomplete promotion uploads. The app expires abandoned staging sessions separately.
- Run the upstream `scripts/import-boxes.mjs` from a host that can read the box archive share. Pass the retained launch manifest, archive directory, registry origin and `--publish`, with the raw token in `BOX_IMPORT_TOKEN`. Import all planned variants of each release together. Verify the older and newer Ubuntu 24.04 releases by name in Vagrant before seeding the rest.

# Rock 5B+ raw-image parity

Use an isolated home-ops checkout for the legacy and raw-image builds. The
legacy build uses the tracked Armbian overlay. The parity build gives Armbian
only its board settings and NVMe extension. Kitchen applies the Ironstone
cookbook to a private copy of that board image.

On the ARM64 Docker host, initialise the pinned submodule and build the
helper from a clean plugin checkout.

```sh
git submodule update --init -- provisioning/armbian-build/armbian-build-repo
docker build --platform linux/arm64 -t kitchen-raw-image:local "$PLUGIN/helper"
helper=$(docker image inspect kitchen-raw-image:local --format '{{.Id}}')
```

Compare a legacy artifact with a raw-image artifact built at the same Armbian
and K3s pins. Build the legacy artifact at the pre-parity revision so the two
canonical artifact sets have different release IDs. Set `CORE` and `PLUGIN`
to clean local checkouts and supply the explicit root partition number.

```sh
mise exec -- ruby provisioning/raw-image/parity.rb build \
  --kitchen-core "$CORE" --plugin "$PLUGIN" --helper-image "$helper" --root-partition 1

mise exec -- ruby provisioning/raw-image/parity.rb compare "$BASELINE" "$CANDIDATE"
```

The parity build runs `mise run provisioning:verify` on the exported image
and its sidecars. The retained `parity.json` records the revisions, source
and export hashes, helper ID and hashes of the areas before and after the
root partition. Failed Kitchen runs retain the private work image. Compare
runs the same read-only verifier on both artifacts and confirms their input
pins and K3s payload hashes match.

Flash only the exact candidate that passed verification, using a confirmed
disposable NVMe on a spare Rock 5B+. Verify networking, `pi` SSH with the
approved key, fresh machine ID and SSH host keys, and disabled and inactive
K3s. Repeat from a clean flash and confirm that the identity values differ.
Both boots are required before switching the production build entry point.

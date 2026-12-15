# Ironstone container image cache

The private endpoint `https://oci-cache.ironstone.casa` serves Docker Hub
images under `dockerhub/` and GHCR images under `ghcr/`. Zot populates images
on demand. The gateway accepts registry reads and Zot denies client uploads.

Zot uses a single replica and mounts `unas.ironstone.casa:/zot_cache` over
NFSv4.1. The dedicated share is on UNAS Storage Pool 2. UniFi Drive enforces
its 270 GB quota. The Kubernetes claim records 250 GiB for binding. Grant
read-write access to the cache share only from nodes allowed to run Zot.
Verify that UID/GID 65532 can write, lock, and rename a test file before adding
the `storage.ironstone.casa/zot-cache=true` label to that node. The volume
requires this label, so new nodes can join without needing a cache export.

Zot checks for unused manifests every six hours and retains images pulled or
pushed within 30 days. Sync downloads use temporary pod storage.

## Node rollout

The provisioning overlay supplies `registries.yaml` for new images. Keep the
original upstream hostnames in workload specifications and leave K3s default
registry endpoint fallback enabled. Test cache reads by tag and digest before
installing the overlay on existing nodes. Replace the node file atomically,
keep a copy of its previous contents, and restart K3s on one node at a time.
Wait for the node and cluster to return to Ready before continuing.

To roll back, restore the previous registry file on each changed node and use
the same serial restart. Forgejo publishing uses its own registry endpoint.

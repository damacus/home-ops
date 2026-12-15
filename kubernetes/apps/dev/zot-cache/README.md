# Ironstone container image cache

The private endpoint `https://oci-cache.ironstone.casa` serves Docker Hub
images under `dockerhub/` and GHCR images under `ghcr/`. Zot populates images
on demand. The gateway accepts registry reads and Zot denies client uploads.

The cache stores OCI data in a dedicated `zot-cache` RustFS bucket on UNAS
Pool 2. The bucket has a 250 GiB hard quota. Zot cleans up cache entries after
30 days of inactivity. A separate local OpenEBS volume stores its metadata.
The local download directory stages upstream content before it is saved to
RustFS.

Provision a login item named `rustfs-zot-cache` in the `home-ops` vault. Use a
dedicated RustFS access key as **username** and a strong generated key as
**password**. External Secrets supplies the bucket job and Zot independently.

## Node rollout

The provisioning overlay supplies `registries.yaml` for new images. Keep the
original upstream hostnames in workload specifications and leave K3s default
registry endpoint fallback enabled. Test cache reads by tag and digest before
installing the overlay on existing nodes. Replace the node file atomically,
keep a copy of its previous contents, and restart K3s on one node at a time.
Wait for the node and cluster to return to Ready before continuing.

To roll back, restore the previous registry file on each changed node and use
the same serial restart. Forgejo publishing uses its own registry endpoint.

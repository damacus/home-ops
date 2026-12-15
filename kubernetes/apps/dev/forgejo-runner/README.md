# Ironstone Forgejo Actions runner

The instance runner advertises `ironstone-arm64`. Workflows in any Forgejo
repository can opt in with `runs-on: ironstone-arm64`. The pinned Kubernetes
executor creates one disposable Job per workflow job. The runner processes one
job at a time.

The controller runs in `forgejo-runner` and can manage jobs in `forgejo-jobs`.
Only its plugin sidecar receives the Kubernetes API token. Job pods use a
separate service account with token mounts disabled. The job namespace admits
temporary volumes and disallows privilege escalation. Workflow service
containers must also satisfy those rules. Job egress permits public Git and OCI
traffic, cluster DNS and the Forgejo-only HTTPS proxy. Cilium denies node and
Kubernetes API access.

## Registration

Create an instance runner under **Site Administration → Actions →
Runners**, or use the Forgejo server CLI's offline registration with
`--secret-file` and no `--scope`. Create a `forgejo-runner-ironstone` login item
in the `home-ops` vault. Put the runner UUID in **username** and the runner token
in **password**. The runner declares its own labels when it connects. Recreate
the runner deployment when changing its registration.

## Publishing images

Use the normal `forgejo.ironstone.casa/<owner>/<image>` registry name. Job pods
resolve this name to the dedicated Forgejo-only HTTPS proxy at `10.96.0.240`.
This preserves the hostname in Forgejo's OCI token challenge without granting
workflows access to the shared application gateway.

For Dockerfile builds, select an ARM64 build container such as the maintained
Kaniko Alpine image and run the builder in the job. Supply repository-scoped
push credentials through a Forgejo Actions secret and place the generated
Docker config in the job's temporary workspace. Use a node-based job image
for workflows that need JavaScript actions. The runner exposes neither a
Docker daemon nor a cluster credential to the job. Existing workflows can
continue publishing directly to Forgejo using their current runners.

Zot handles public pull-through requests separately. The runner, its proxy,
and the Forgejo package registry can start and publish when Zot is unavailable.

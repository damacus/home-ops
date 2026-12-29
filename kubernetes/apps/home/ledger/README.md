# Usage Ledger

Private dashboard: https://ledger.ironstone.casa/

One non-root Rust scratch container writes SQLite on the 5 GiB Longhorn RWO claim. Recreate prevents competing writers. Longhorn default recurring snapshot/backup jobs cover the claim. The private Traefik gateway terminates HTTPS; NetworkPolicy restricts application ingress to Traefik.

The externally provisioned `home/ledger-collector` Secret contains a `token` key. It is mounted read-only and must exist before rollout. Credentials and SQLite data are never committed here. The image is published in the internal Forgejo registry.

The Mac LaunchAgent `io.damacus.usage-ledger.cluster-sync` uploads new and corrected typed observations every minute while the Mac is awake and connected. Its owner-private token and acknowledgement database live in `~/Library/Application Support/UsageLedgerRust/`. Failed uploads remain pending and retry on the next run. The original collector database stays local.

Before restoring a cluster backup, pause the uploader and reconcile its acknowledgement state with the restored database; do not reuse acknowledgements for records absent from the restore. A fresh acknowledgement state can replay an empty database. Do not overwrite the original collector database.

The PVC is excluded from Flux pruning: removing the app from Git preserves the ledger data. Default live jobs are `snapshot` at 00:00 daily (five retained) and `ghtlyin` backup at 01:00 daily (two retained), in group `default`; verify these live schedules before relying on coverage.

Dashboard reads intentionally use the trusted private network without a login gate. This is the selected access policy; ingestion still requires its dedicated bearer credential. There is no public Gateway route. Live checks confirmed the private HTTPS route works, unauthenticated ingestion returns 401, and a different home-namespace pod cannot reach the service directly.

## Check network policy drift

Ledger accepts Traefik traffic on TCP 8080 and initiates no outbound connections. The collector connects through Traefik. A suspended Flux Kustomization can retain an old Ready condition. Compare the last applied revision, deployed image and policy before changing reconciliation.

```sh
kubectl --context ironstone -n flux-system get kustomization.kustomize.toolkit.fluxcd.io ledger -o custom-columns=SUSPENDED:.spec.suspend,REVISION:.status.lastAppliedRevision
kubectl --context ironstone -n home get deployment ledger -o jsonpath='{.spec.template.spec.containers[*].image}'
kubectl --context ironstone -n home get networkpolicy ledger -o yaml
```

Compare the image, memory and temporary volume settings with `app/resources.yaml`. If a manual hotfix is running, establish that the pinned release includes it before authorising a resume. Reconciliation replaces the full Deployment as well as the policy. Check the latest backup and collector acknowledgement state first.

After an approved rollout, confirm the expected revision and image, both policy types and no egress rules. Check that no other matching policy grants outbound access. Verify dashboard access and a new collector acknowledgement without replaying observations. Check Hubble for unexpected outbound traffic or blocked uploads.

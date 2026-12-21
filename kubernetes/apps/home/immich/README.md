# Immich

Use [Photos](https://photos.ironstone.casa) on the LAN or through Teleport.
The mobile app uses the same URL. Each household member has a separate
library and chooses what to share. Keep Google Photos and iCloud Photos running.
Do not import historical media during rollout.

## Before merging

1. Follow the [Zitadel setup guide](../../../../site_docs/zitadel-setup.md).
   Register a confidential web app with authorisation code flow, client secret
   POST and scopes `openid email profile`. Allow the following exact redirects.
   - `https://photos.ironstone.casa/auth/login`
   - `https://photos.ironstone.casa/user-settings`
   - `https://photos.ironstone.casa/api/oauth/mobile-redirect`

   Immich relays the HTTPS callback to `app.immich:///oauth-callback`
   on the phone. Keep the mobile override enabled for this web client.
2. In the home-ops vault, store `client_id` and `client_secret` in
   `zitadel-immich-oidc`. Add a generated password as `immich_password` on
   `redis-auth`. Preserve the other fields. The Redis ACL omits Immich when
   that field is absent. Allow External Secrets and Reloader to refresh Redis.
3. Verify both CNPG replicas are healthy and the latest scheduled backup
   completed. The database image change rolls both replicas.
4. Check free space on the UNAS and SSD exports. NFS claim sizes describe
   intended usage and do not reserve NAS space. The library holds originals
   and profiles. Separate SSD claims hold thumbnails, transcoded video and
   the model cache. CNPG backups cover database state only.

## Claim the first administrator

After merge, check that the `immich` Database reports `status.applied`
and all four extensions. The first install leaves the server out of the Service endpoints until an
administrator exists. Forward the deployment on the operator's own Mac.

```sh
kubectl --context ironstone -n home get externalsecret immich
kubectl --context ironstone -n home get helmrelease immich
kubectl --context ironstone -n home port-forward deployment/immich-server 2283:2283
```

Open http://127.0.0.1:2283 and create the administrator with your verified
Zitadel email and a unique recovery password. Stop forwarding after setup.
Wait for the server to become Ready, sign in at the HTTPS address and link
Zitadel from account settings. Create each household account explicitly with
its verified email and link it. OIDC auto-registration is disabled.

Verify an uninvited account cannot sign in. Test browser and mobile login,
a photo and a video on both LAN and Teleport, playback and persistence across
a restart. Enable mobile backup for the selected albums only. Check slow
video uploads against the shared Traefik websecure request timeout.

## Operation

```sh
kubectl --context ironstone -n home get database immich -o yaml
kubectl --context ironstone -n home get pods,pvc -l app.kubernetes.io/instance=immich
kubectl --context ironstone -n home get pvc immich-library immich-thumbs immich-encoded-video
kubectl --context ironstone -n home logs deploy/immich-server --tail=100
kubectl --context ironstone -n home logs deploy/immich-machine-learning --tail=100
kubectl --context ironstone top nodes
```

Watch job backlog, Redis memory and rejected writes, CNPG storage, node
pressure and Frigate latency. Redis DB 4 separates the queue from other
applications. It shares memory and Pub/Sub with them. Pause uploads if
Redis approaches its no-eviction limit. Never flush the shared instance.

The [RKNN worker](https://docs.immich.app/features/ml-hardware-acceleration/)
is pinned to node-0b06df and cannot fail over automatically. Only the ML
container runs privileged to expose the device tree and NPU. This grants
broad host access even though it runs as the cache owner without a service
account token. The shared cache allows rolling updates.

Check `/sys/module/rknpu/version` for 0.9.8 or newer and confirm the worker
can read `/proc/device-tree/compatible` and open the NPU under `/dev/dri`.
Verify `Loaded RKNN model` in the worker logs during inference. If model
loading fails, revert the RKNN change in Git to restore the CPU image and
remove the privilege, device mount, supplemental groups and NPU selector.

For rollback, stop uploads and suspend the application release before
changing its image. Retain the database and media claims. Never switch the
database back to a PostgreSQL image lacking the installed vector extensions.

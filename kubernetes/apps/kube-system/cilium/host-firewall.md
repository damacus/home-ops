# Host firewall canary

Keep `host-firewall-canary.yaml` outside the Flux resource list. The sample targets only a node labelled `ironstone.casa/host-firewall=canary`. A merge alone does not activate the host firewall or label a node.

Home Assistant, ESPHome, Matter, node exporter, Cilium, kube-vip and the NFS and SMB CSI components share node networking. Cilium sees host identity, so an application label cannot isolate these listeners. This first IPv4 rule denies non-exempt external sources on the listed TCP ports. It leaves internal access, multicast discovery, storage mounts, VIP traffic and outbound connections unchanged. Source translation can hide the original caller.

## Before enabling a canary

1. Keep independent console access. Confirm the device list, node addresses and health checks. Review the [Cilium host firewall guide](https://docs.cilium.io/en/stable/security/host-firewall/). Plan the agent rollout separately.
2. With the host firewall enabled in a test environment, put the host endpoint in audit mode before selecting one worker. Remove the canary label before a planned agent restart. A restart clears audit mode and can immediately enforce the policy. Keep other nodes unlabelled.
3. Check DNS, API and SSH access, VIP failover, CSI mounts, node scraping, Traefik to Home Assistant and ESPHome, Matter discovery and voice calls. Check Hubble for would-be drops in audit mode. Verify actual drops and LAN access after enforcement in the test environment.
4. Remove the canary label and confirm that the host policy no longer selects the node before ending the experiment. Remove the sample policy and revert any separate agent configuration change through its original deployment path.

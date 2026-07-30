# Minimal reproduction

No product involved. You need one Linux host with Docker Engine 28/29 and a
Kubernetes distribution (K3s shown; anything with an iptables kube-proxy for
the "before" state works).

## Shape

1. **One Compose service that publishes no ports** (this is what triggers
   Docker's `raw` protection):

   ```yaml
   services:
     backend:
       image: nginx:alpine
       # no "ports:" — the address must stay unpublished
   ```

2. **A Kubernetes Service whose EndpointSlice points at that container's
   address** (the classic Compose-to-Kubernetes migration bridge): a
   `Service` without selector plus a manual `EndpointSlice` carrying the
   container IP and port.

3. **Baseline (works):** with an iptables kube-proxy and a CNI that does not
   pre-translate services, plus an allowlist in `DOCKER-USER` (pod CIDR ->
   backend IP, one port), a pod reaches the Service.

4. **Install a CNI that translates ClusterIPs in eBPF ahead of netfilter**
   (Cilium 1.19 in our case, including with `kubeProxyReplacement: false`).

5. **Observe:** the same pod now times out. The host and other Compose
   containers still reach the Service. Docker's `raw` DROP counter for the
   backend address advances by the retransmission count; the
   service-endpoint (`KUBE-SEP`) counter does not move.

## The discriminating measurement

Run [`diagnose-counters.sh`](diagnose-counters.sh) — it snapshots the two
counters that represent the two competing explanations, runs a single probe
from inside the pod, and reads them again. One attempt, two numbers:

- `raw` DROP advanced, `KUBE-SEP` flat  -> dropped by Docker's raw-table
  protection **before** conntrack/NAT/DOCKER-USER (this failure mode);
- `KUBE-SEP` advanced -> netfilter saw the ClusterIP; look elsewhere.

Three traps that cost us time (details in the article):

- probe with `bash`, not `sh` — `/dev/tcp` is a bash builtin;
- a terminating `ACCEPT` in a user chain ends hook traversal — a flat
  downstream counter does not mean "dropped here";
- do not read an exit code through a pipe.

Full analysis and fix properties: [https://verbano.tech/en/engineering/k3s-cilium-docker-compose-clusterip-timeouts/](https://verbano.tech/en/engineering/k3s-cilium-docker-compose-clusterip-timeouts/)

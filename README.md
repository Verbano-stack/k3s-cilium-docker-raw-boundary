# k3s-cilium-docker-raw-boundary

Reproduction lab for a field report:

**[Why pods cannot reach Docker Compose services after migrating K3s from Flannel to Cilium](https://verbano.tech/en/engineering/k3s-cilium-docker-compose-clusterip-timeouts/)**

## Abstract

On a single node where Kubernetes (K3s 1.36) and Docker Compose coexist,
migrating the CNI from Flannel to **Cilium 1.19.6** broke every pod-to-Compose
connection — while DNS, in-cluster Services, and host connectivity kept
working, and no tool reported a drop.

The mechanism is an undocumented-in-combination interaction of two documented
behaviours:

1. **Docker Engine 28/29** protects unpublished container addresses with
   `raw/PREROUTING` DROP rules — evaluated before connection tracking, NAT,
   and `DOCKER-USER`.
2. **Cilium** translates ClusterIPs for pod traffic in the eBPF datapath
   (even with `kubeProxyReplacement: false`), so packets reach netfilter
   already addressed to the backend container — exactly the shape Docker's
   rule exists to drop.

The result: an allowlist in `DOCKER-USER` that was correct for months is
silently never reached.

The full analysis — symptom table, counter-based diagnostic method, fix
properties, production status and deviations — is in the article above.
**This repository intentionally does not duplicate it**; it contains only what
you need to reproduce the failure and to diagnose it on your own estate.

## Contents

| path | what it is |
|---|---|
| [`repro/README.md`](repro/README.md) | minimal reproduction, step by step, no product involved |
| [`repro/diagnose-counters.sh`](repro/diagnose-counters.sh) | the general diagnostic: one probe, two counters, no interpretation |

## What this is not

Not a certification that Cilium works on Kubernetes 1.36 (it is outside the
published compatibility documentation we consulted), not a recommendation to
run this combination, and not a claim of priority. If this interaction is
documented elsewhere and we missed it, we would rather be corrected than
quoted.

## License

MIT — see [LICENSE](LICENSE).

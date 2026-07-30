#!/usr/bin/env bash
# diagnose-counters.sh — one probe, two counters, no interpretation.
#
# Discriminates "dropped by Docker's raw-table protection" from "netfilter saw
# the ClusterIP" for pod->ClusterIP->Compose-backend timeouts.
#
# Usage:
#   ./diagnose-counters.sh <namespace> <pod> <clusterip> <port> <backend-ip>
#
# Requires: root on the node (iptables), kubectl access to the pod, bash in
# the pod image.
set -eu

NS=${1:?namespace}; POD=${2:?pod}; CIP=${3:?clusterip}; PORT=${4:?port}; BACKEND=${5:?backend-ip}
IPT="iptables"

raw_drop_count() {
  $IPT -t raw -L PREROUTING -v -n -x | awk -v ip="$BACKEND" '$0 ~ ip && /DROP/ {s+=$1} END {print s+0}'
}
sep_count() {
  # sum packet counters on nat KUBE-SEP rules DNAT-ing to the backend
  $IPT -t nat -L -v -n -x | awk -v ip="$BACKEND" '/KUBE-SEP|DNAT/ && $0 ~ ip {s+=$1} END {print s+0}'
}

RAW_BEFORE=$(raw_drop_count); SEP_BEFORE=$(sep_count)
echo "before:  raw-DROP(${BACKEND})=${RAW_BEFORE}  KUBE-SEP(${BACKEND})=${SEP_BEFORE}"

# single probe from inside the pod; bash, not sh — /dev/tcp is a bash builtin
kubectl exec -n "$NS" "$POD" -- bash -c "timeout 6 bash -c 'echo > /dev/tcp/${CIP}/${PORT}'" \
  && echo "probe:   CONNECTED" || echo "probe:   TIMED OUT/refused (expected in the failure mode)"

RAW_AFTER=$(raw_drop_count); SEP_AFTER=$(sep_count)
echo "after:   raw-DROP(${BACKEND})=${RAW_AFTER}  KUBE-SEP(${BACKEND})=${SEP_AFTER}"
echo "delta:   raw-DROP=+$((RAW_AFTER-RAW_BEFORE))  KUBE-SEP=+$((SEP_AFTER-SEP_BEFORE))"

if [ "$((RAW_AFTER-RAW_BEFORE))" -gt 0 ] && [ "$((SEP_AFTER-SEP_BEFORE))" -eq 0 ]; then
  echo "verdict: packet dropped in raw/PREROUTING BEFORE conntrack/NAT/DOCKER-USER"
  echo "         (service translation happened before netfilter — see article)"
elif [ "$((SEP_AFTER-SEP_BEFORE))" -gt 0 ]; then
  echo "verdict: netfilter saw the ClusterIP — this is NOT the raw-boundary failure"
else
  echo "verdict: neither counter moved — wrong rule match or probe did not run; check inputs"
fi

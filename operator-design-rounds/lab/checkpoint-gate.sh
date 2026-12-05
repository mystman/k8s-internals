#!/usr/bin/env bash
# The stage-0 gate: prove by hand that the
# kubelet writes a checkpoint archive on this node, BEFORE any controller code
# exists. If this does not pass, no amount of operator code will help, and
# debugging the two together is much harder than debugging them apart.
#
# Runs ON THE NODE.  ./checkpoint-gate.sh [namespace] [pod] [container]
set -euo pipefail

NS=${1:-default}; POD=${2:-counter}; CTR=${3:-app}
CERT=/etc/kubernetes/pki/apiserver-kubelet-client.crt
KEY=/etc/kubernetes/pki/apiserver-kubelet-client.key
RETRY_SECONDS=${RETRY_SECONDS:-240}

# --- subject ----------------------------------------------------------------
# busybox 1.36 on purpose: the kubelet-checkpoint set found that a FROM-scratch
# workload image checkpoints fine but will not RESTORE, so both sets use a
# conventional base. The loop gives the process something in memory to dump.
if ! kubectl get pod "$POD" -n "$NS" >/dev/null 2>&1; then
  echo "== creating subject pod $NS/$POD =="
  kubectl run "$POD" -n "$NS" --image=docker.io/library/busybox:1.36 \
    --overrides='{"spec":{"containers":[{"name":"app","image":"docker.io/library/busybox:1.36","command":["sh","-c","i=0; while true; do i=$((i+1)); echo tick $i; sleep 1; done"]}]}}' \
    --restart=Never
  kubectl wait --for=condition=Ready "pod/$POD" -n "$NS" --timeout=120s
  sleep 5   # let the counter accumulate some state
fi

echo "== before =="
kubectl get pod "$POD" -n "$NS" \
  -o jsonpath='{.status.phase} restarts={.status.containerStatuses[0].restartCount}'; echo

# --- the call ---------------------------------------------------------------
# TRAP 7, inherited from the kubelet-checkpoint lab: the kubelet caches
# authorization decisions, so the first
# call after the node-checkpointer ClusterRole is applied returns 403 even though
# the grant is correct. This loop is that trap, encoded. It cost one set an hour.
echo "== POST /checkpoint/$NS/$POD/$CTR =="
deadline=$(( $(date +%s) + RETRY_SECONDS ))
attempt=0
while :; do
  attempt=$((attempt+1))
  start=$(date +%s%N)
  body=$(sudo curl -sk -X POST --cert "$CERT" --key "$KEY" \
    -o /tmp/ckpt-gate.json -w '%{http_code}' \
    "https://localhost:10250/checkpoint/$NS/$POD/$CTR")
  end=$(date +%s%N)
  echo "attempt $attempt: HTTP $body  ($(( (end-start)/1000000 )) ms)"
  cat /tmp/ckpt-gate.json; echo
  [ "$body" = "200" ] && break
  if [ "$body" = "403" ] && [ "$(date +%s)" -lt "$deadline" ]; then
    echo "   403 — expected on the first calls; the kubelet's authz cache has not"
    echo "   expired yet. Retrying in 15s (this is TRAP 7, not a broken grant)."
    sleep 15
    continue
  fi
  echo "GATE FAILED after $attempt attempt(s), last status $body" >&2
  exit 1
done

tar=$(jq -r '.items[0]' /tmp/ckpt-gate.json)
if [ -z "$tar" ] || [ "$tar" = "null" ]; then
  echo "GATE FAILED: HTTP 200 but no archive path in the body" >&2
  exit 1
fi

echo "== archive =="
sudo stat -c 'path=%n mode=%a owner=%U:%G bytes=%s' "$tar"
echo "== members =="
sudo tar tf "$tar" | grep -v '^checkpoint/'
echo "CRIU image files: $(sudo tar tf "$tar" | grep -c '^checkpoint/')"

echo "== after (checkpointing is non-destructive) =="
kubectl get pod "$POD" -n "$NS" \
  -o jsonpath='{.status.phase} restarts={.status.containerStatuses[0].restartCount}'; echo

echo
echo "GATE PASSED — archive path: $tar"

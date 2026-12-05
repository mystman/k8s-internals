#!/usr/bin/env bash
# Take one checkpoint and show what came out. Run on the node.
#   ./checkpoint-once.sh <namespace> <pod> <container>
set -euo pipefail
NS=${1:-default}; POD=${2:-counter}; CTR=${3:-app}
CERT=/etc/kubernetes/pki/apiserver-kubelet-client.crt
KEY=/etc/kubernetes/pki/apiserver-kubelet-client.key

echo "== before =="
kubectl get pod "$POD" -n "$NS" -o jsonpath='{.status.phase} restarts={.status.containerStatuses[0].restartCount}'; echo

echo "== POST /checkpoint/$NS/$POD/$CTR =="
start=$(date +%s%N)
out=$(sudo curl -sk -X POST --cert "$CERT" --key "$KEY" \
  "https://localhost:10250/checkpoint/$NS/$POD/$CTR" -w '\nHTTP %{http_code}')
end=$(date +%s%N)
echo "$out"
echo "wall time: $(( (end-start)/1000000 )) ms"

tar=$(echo "$out" | head -1 | jq -r '.items[0]' 2>/dev/null || true)
[ -z "${tar:-}" ] || [ "$tar" = "null" ] && { echo "no archive produced"; exit 1; }

echo "== archive =="
sudo stat -c 'path=%n mode=%a owner=%U:%G bytes=%s' "$tar"
echo "== members =="
sudo tar tf "$tar" | grep -v '^checkpoint/' 
echo "CRIU image files: $(sudo tar tf "$tar" | grep -c '^checkpoint/')"
echo "== after (non-destructive check) =="
kubectl get pod "$POD" -n "$NS" -o jsonpath='{.status.phase} restarts={.status.containerStatuses[0].restartCount}'; echo

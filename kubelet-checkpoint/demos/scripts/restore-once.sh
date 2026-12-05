#!/usr/bin/env bash
# Wrap a checkpoint archive as an OCI image and start a pod from it.
#   ./restore-once.sh <archive.tar> [container-name] [new-pod-name]
# Requires buildah, and CRI-O with signature_policy cleared (see chapter 03 §04).
set -euo pipefail
TAR=${1:?usage: restore-once.sh <archive.tar> [container-name] [new-pod-name]}
CTR=${2:-app}; NEW=${3:-restored}
IMG="localhost/restore-$(date +%s):latest"

c=$(sudo buildah from scratch)
sudo buildah add "$c" "$TAR" / >/dev/null
sudo buildah config --annotation=io.kubernetes.cri-o.annotations.checkpoint.name="$CTR" "$c" >/dev/null
sudo buildah commit --quiet "$c" "$IMG" >/dev/null
sudo buildah rm "$c" >/dev/null
echo "built $IMG"

kubectl delete pod "$NEW" --force --grace-period=0 >/dev/null 2>&1 || true
cat <<EOF | kubectl apply -f -
apiVersion: v1
kind: Pod
metadata: {name: $NEW}
spec:
  containers: [{name: $CTR, image: $IMG, imagePullPolicy: Never}]
EOF

for i in $(seq 1 30); do
  p=$(kubectl get pod "$NEW" -o jsonpath='{.status.phase}' 2>/dev/null || true)
  [ "$p" = "Running" ] && break
  sleep 3
done
echo "status: $(kubectl get pod "$NEW" -o jsonpath='{.status.phase}')"
echo "== boot banners in the restored log (1 = resumed, 2 = restarted) =="
kubectl logs "$NEW" 2>/dev/null | grep -c '^BOOT' || true
echo "== last line =="
kubectl logs "$NEW" 2>/dev/null | tail -1 || kubectl describe pod "$NEW" | sed -n '/Events:/,$p' | tail -5

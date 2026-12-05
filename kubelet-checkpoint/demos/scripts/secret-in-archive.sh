#!/usr/bin/env bash
# Put a synthetic canary into a pod through a Kubernetes Secret, checkpoint it,
# and try to recover the canary from the archive. Run on the node.
set -euo pipefail
CERT=/etc/kubernetes/pki/apiserver-kubelet-client.crt
KEY=/etc/kubernetes/pki/apiserver-kubelet-client.key
IMG=${IMG:-localhost/subject:v2}
SECRET="CANARY-$(head -c8 /dev/urandom | od -An -tx1 | tr -d ' \n')-synthetic"

kubectl delete pod secretpod --force --grace-period=0 >/dev/null 2>&1 || true
kubectl delete secret canary >/dev/null 2>&1 || true
sudo rm -f /var/lib/kubelet/checkpoints/*secretpod* 2>/dev/null || true
sleep 3
kubectl create secret generic canary --from-literal=value="$SECRET" >/dev/null
cat <<EOF | kubectl apply -f - >/dev/null
apiVersion: v1
kind: Pod
metadata: {name: secretpod}
spec:
  containers:
  - name: app
    image: $IMG
    imagePullPolicy: Never
    args: ["run"]
    env: [{name: SECRET_VALUE, valueFrom: {secretKeyRef: {name: canary, key: value}}}]
EOF
kubectl wait --for=condition=Ready pod/secretpod --timeout=120s >/dev/null
sleep 8

echo "== where an operator would look =="
echo "occurrences in pod logs : $(kubectl logs secretpod | grep -c "$SECRET" || true)"
echo "occurrences in pod spec : $(kubectl get pod secretpod -o json | grep -c "$SECRET" || true)"

out=$(sudo curl -sk -X POST --cert "$CERT" --key "$KEY" \
  "https://localhost:10250/checkpoint/default/secretpod/app")
tar=$(echo "$out" | jq -r .items[0])
sudo stat -c 'archive mode=%a owner=%U:%G bytes=%s' "$tar"

sudo rm -rf /tmp/xt && sudo mkdir -p /tmp/xt && sudo tar xf "$tar" -C /tmp/xt
echo "== archive members containing the canary =="
sudo grep -rl "$SECRET" /tmp/xt 2>/dev/null | sed 's|/tmp/xt/||'
echo "== recovered from the memory pages =="
sudo strings /tmp/xt/checkpoint/pages-1.img 2>/dev/null | grep -o 'CANARY-[a-z0-9-]*' | head -1
sudo rm -rf /tmp/xt

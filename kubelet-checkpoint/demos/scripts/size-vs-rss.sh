#!/usr/bin/env bash
# How does the checkpoint archive scale with resident memory, and how long does
# the checkpoint take? Run on the node.
set -uo pipefail
CERT=/etc/kubernetes/pki/apiserver-kubelet-client.crt
KEY=/etc/kubernetes/pki/apiserver-kubelet-client.key
printf '%8s %12s %14s %8s %10s\n' alloc rss_kB archive_B ratio ms
for mb in 0 16 64 256; do
  kubectl delete pod sizer --force --grace-period=0 >/dev/null 2>&1
  sudo rm -f /var/lib/kubelet/checkpoints/*sizer* >/dev/null 2>&1
  sleep 2
  cat <<EOF | kubectl apply -f - >/dev/null
apiVersion: v1
kind: Pod
metadata: {name: sizer}
spec:
  containers: [{name: app, image: localhost/subject:v2, imagePullPolicy: Never, args: ["run","-alloc","$mb"]}]
EOF
  kubectl wait --for=condition=Ready pod/sizer --timeout=120s >/dev/null 2>&1
  sleep 6
  cid=$(sudo crictl ps -o json | jq -r '.containers[]|select(.labels."io.kubernetes.pod.name"=="sizer")|.id')
  pid=$(sudo crictl inspect "$cid" 2>/dev/null | jq -r .info.pid)
  rss=$(sudo awk '/^VmRSS/{print $2}' /proc/"$pid"/status 2>/dev/null)
  s=$(date +%s%N)
  out=$(sudo curl -sk -X POST --cert "$CERT" --key "$KEY" "https://localhost:10250/checkpoint/default/sizer/app")
  e=$(date +%s%N); ms=$(( (e-s)/1000000 ))
  if tar=$(echo "$out" | jq -r .items[0] 2>/dev/null) && [ -n "$tar" ] && [ "$tar" != "null" ]; then
    b=$(sudo stat -c %s "$tar")
    printf '%7sM %12s %14s %8s %10s\n' "$mb" "$rss" "$b" "$(echo "scale=2; $b/($rss*1024)" | bc)" "$ms"
  else
    printf '%7sM %12s %14s %8s %10s\n' "$mb" "$rss" FAILED - "$ms"
  fi
done
kubectl delete pod sizer --force --grace-period=0 >/dev/null 2>&1

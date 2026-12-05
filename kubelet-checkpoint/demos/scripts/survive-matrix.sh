#!/usr/bin/env bash
# Runs the checkpoint/restore round trip once per kind of runtime state and
# reports, for each, whether the checkpoint succeeded and what came back.
# Run on the node, as a user who can sudo. See demos/README.md.
set -uo pipefail
KUBELET_CERT=/etc/kubernetes/pki/apiserver-kubelet-client.crt
KUBELET_KEY=/etc/kubernetes/pki/apiserver-kubelet-client.key
IMG=${IMG:-localhost/subject:v2}

ck() { # POST the kubelet checkpoint endpoint
  sudo curl -sk -X POST --cert "$KUBELET_CERT" --key "$KUBELET_KEY" \
    "https://localhost:10250/checkpoint/default/$1/app"
}

run_variant() {
  local name="$1"; shift
  local args="$*"
  kubectl delete pod subject restored --force --grace-period=0 >/dev/null 2>&1
  sudo rm -f /var/lib/kubelet/checkpoints/*subject* >/dev/null 2>&1
  sleep 2

  local argjson='["run"'
  for a in $args; do argjson="$argjson,\"$a\""; done
  argjson="$argjson]"

  cat <<EOF | kubectl apply -f - >/dev/null
apiVersion: v1
kind: Pod
metadata: {name: subject}
spec:
  containers:
  - {name: app, image: $IMG, imagePullPolicy: Never, args: $argjson, env: [{name: PEER, value: "peer:9000"}]}
EOF
  kubectl wait --for=condition=Ready pod/subject --timeout=120s >/dev/null 2>&1
  sleep 10
  local before; before=$(kubectl logs subject 2>/dev/null | tail -1)

  local cid pid rss
  cid=$(sudo crictl ps -o json | jq -r '.containers[]|select(.labels."io.kubernetes.pod.name"=="subject")|.id')
  pid=$(sudo crictl inspect "$cid" 2>/dev/null | jq -r .info.pid)
  rss=$(sudo awk '/^VmRSS/{print $2}' /proc/"$pid"/status 2>/dev/null)

  local s e out ms
  s=$(date +%s%N); out=$(ck subject); e=$(date +%s%N); ms=$(( (e-s)/1000000 ))

  if ! echo "$out" | jq -e .items >/dev/null 2>&1; then
    local reason
    reason=$(echo "$out" | tr ',' '\n' | grep -oE "Error \(criu/[^)]*\): [^\"]*" | head -1)
    printf '%-14s | CHECKPOINT REFUSED after %sms | rss=%skB\n      reason: %s\n' "$name" "$ms" "$rss" "${reason:-unknown}"
    echo "    before: $before"
    return
  fi

  local tar bytes
  tar=$(echo "$out" | jq -r .items[0]); bytes=$(sudo stat -c %s "$tar")
  local phase; phase=$(kubectl get pod subject -o jsonpath='{.status.phase}/r{.status.containerStatuses[0].restartCount}')

  # package the archive as an OCI image and start it as a new pod
  local c
  c=$(sudo buildah from scratch)
  sudo buildah add "$c" "$tar" / >/dev/null
  sudo buildah config --annotation=io.kubernetes.cri-o.annotations.checkpoint.name=app "$c" >/dev/null
  sudo buildah commit --quiet "$c" "localhost/restore-$name:latest" >/dev/null 2>&1
  sudo buildah rm "$c" >/dev/null

  cat <<EOF | kubectl apply -f - >/dev/null
apiVersion: v1
kind: Pod
metadata: {name: restored}
spec:
  containers: [{name: app, image: localhost/restore-$name:latest, imagePullPolicy: Never}]
EOF
  local rs=""
  for i in $(seq 1 30); do
    rs=$(kubectl get pod restored -o jsonpath='{.status.phase}' 2>/dev/null)
    [ "$rs" = "Running" ] && break
    [ "$rs" = "Failed" ] && break
    sleep 3
  done
  sleep 8
  local boots after atick btick resumed
  boots=$(kubectl logs restored 2>/dev/null | grep -c "^BOOT")
  after=$(kubectl logs restored 2>/dev/null | tail -1)
  btick=$(echo "$before" | grep -oE "tick=[0-9]+" | cut -d= -f2)
  atick=$(echo "$after"  | grep -oE "tick=[0-9]+" | cut -d= -f2)
  # CRI-O restores the original container log too, so the archive's log is
  # replayed first. Exactly one BOOT line means the process never restarted.
  if [ "$boots" = "1" ] && [ -n "$btick" ] && [ -n "$atick" ] && [ "$atick" -gt "$btick" ]; then
    resumed="RESUMED (tick $btick -> $atick, 1 BOOT)"
  elif [ "$boots" -ge 2 ] 2>/dev/null; then
    resumed="RESTARTED ($boots BOOT lines)"
  else
    resumed="unclear (boots=$boots tick $btick->$atick)"
  fi
  printf '%-14s | ok %5sms | %8s B | rss=%7s kB | ratio=%5s | %s\n' \
    "$name" "$ms" "$bytes" "$rss" "$(echo "scale=2; $bytes/($rss*1024)" | bc 2>/dev/null)" "$resumed"
  echo "    before : $before"
  echo "    after  : ${after:-<no log>}"
}

echo "=== checkpoint / restore matrix ==="
printf 'variant            | result\n'
run_variant memory
run_variant memory-file  -file
run_variant memory-child -child
run_variant memory-tcp   -tcp

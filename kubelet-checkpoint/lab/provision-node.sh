#!/usr/bin/env bash
# Provisions a single-node Kubernetes cluster that can serve the kubelet
# checkpoint API: CRI-O with CRIU support, runc as the default OCI runtime,
# and CRIU built from source.
#
# Tested on: Ubuntu 24.04.5 LTS, aarch64, kernel 6.8.0-139-generic, 4 vCPU / 6 GiB.
# Run as a user with passwordless sudo. Expect ~15 minutes.
set -euo pipefail

K8S_MINOR=${K8S_MINOR:-v1.36}
CRIO_VERSION=${CRIO_VERSION:-v1.36.5}
CRIU_VERSION=${CRIU_VERSION:-v4.2.1}
ARCH=$(dpkg --print-architecture)   # arm64 | amd64

echo "== 1. kernel prerequisites =="
sudo modprobe br_netfilter
echo br_netfilter | sudo tee /etc/modules-load.d/k8s.conf >/dev/null
printf 'net.bridge.bridge-nf-call-iptables=1\nnet.ipv4.ip_forward=1\n' \
  | sudo tee /etc/sysctl.d/99-k8s.conf >/dev/null
sudo sysctl --system >/dev/null
sudo swapoff -a

echo "== 2. CRI-O $CRIO_VERSION (static bundle) =="
# NOTE: the pkgs.k8s.io addons repo for cri-o returned 403 at time of writing;
# the static bundle is the reliable source.
cd /tmp
curl -sL -O "https://storage.googleapis.com/cri-o/artifacts/cri-o.${ARCH}.${CRIO_VERSION}.tar.gz"
curl -sL -O "https://storage.googleapis.com/cri-o/artifacts/cri-o.${ARCH}.${CRIO_VERSION}.tar.gz.sha256sum"
sha256sum -c "cri-o.${ARCH}.${CRIO_VERSION}.tar.gz.sha256sum"
tar xzf "cri-o.${ARCH}.${CRIO_VERSION}.tar.gz"
# the bundled install script uses `source`, so it must run under bash, not sh
( cd cri-o && sudo bash ./install )

echo "== 3. Kubernetes tools $K8S_MINOR =="
sudo mkdir -p /etc/apt/keyrings
curl -fsSL "https://pkgs.k8s.io/core:/stable:/$K8S_MINOR/deb/Release.key" \
  | sudo gpg --dearmor --yes -o /etc/apt/keyrings/k8s.gpg
echo "deb [signed-by=/etc/apt/keyrings/k8s.gpg] https://pkgs.k8s.io/core:/stable:/$K8S_MINOR/deb/ /" \
  | sudo tee /etc/apt/sources.list.d/k8s.list >/dev/null
sudo apt-get update -qq
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq kubelet kubeadm kubectl jq socat conntrack ethtool

echo "== 4. CRIU $CRIU_VERSION (from source) =="
# criu has no binary package on Ubuntu 24.04 arm64: apt-cache policy criu -> Candidate: (none)
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq \
  build-essential libprotobuf-dev libprotobuf-c-dev protobuf-c-compiler protobuf-compiler \
  python3-protobuf libnl-3-dev libnet-dev libcap-dev pkg-config libbsd-dev libnftables-dev \
  libgnutls28-dev libdrm-dev python3-yaml git uuid-dev libaio-dev
cd /tmp && rm -rf criu
git clone -q --depth 1 --branch "$CRIU_VERSION" https://github.com/checkpoint-restore/criu.git
cd criu && make -j"$(nproc)" >/tmp/criu-build.log 2>&1
# `make install` fails generating man pages without asciidoc; install the binary directly
sudo install -m 0755 criu/criu /usr/local/sbin/criu
sudo ln -sf /usr/local/sbin/criu /usr/local/bin/criu
sudo /usr/local/sbin/criu check

echo "== 5. CRI-O configuration =="
sudo mkdir -p /etc/crio/crio.conf.d
sudo tee /etc/crio/crio.conf.d/10-criu.conf >/dev/null <<EOF
[crio.runtime]
# default false — CRIU is ignored without this
enable_criu_support = true
# the bundled crun is built without checkpoint support; runc has it
default_runtime = "runc"

[crio.image]
# CRI-O refuses container restore when a namespaced signature policy resolves
signature_policy = ""
EOF
sudo systemctl daemon-reload
sudo systemctl enable --now crio
sleep 5
sudo systemctl is-active crio

echo "== 6. cluster =="
sudo kubeadm init --cri-socket unix:///var/run/crio/crio.sock --pod-network-cidr=10.244.0.0/16
mkdir -p "$HOME/.kube" && sudo cp /etc/kubernetes/admin.conf "$HOME/.kube/config"
sudo chown "$(id -u):$(id -g)" "$HOME/.kube/config"
kubectl apply -f https://github.com/flannel-io/flannel/releases/latest/download/kube-flannel.yml
kubectl taint nodes --all node-role.kubernetes.io/control-plane- || true

echo "== 7. RBAC for the checkpoint subresource =="
kubectl apply -f - <<'EOF'
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata: {name: node-checkpointer}
rules:
- apiGroups: [""]
  resources: ["nodes/checkpoint"]
  verbs: ["create"]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata: {name: node-checkpointer}
roleRef: {apiGroup: rbac.authorization.k8s.io, kind: ClusterRole, name: node-checkpointer}
subjects:
- {apiGroup: rbac.authorization.k8s.io, kind: User, name: kube-apiserver-kubelet-client}
EOF

cat <<'EOF'

== done ==
The kubelet caches authorization decisions, so the first checkpoint call after
applying the RBAC above may still return 403. Wait ~30s and retry.

Verify:
  kubectl get nodes
  sudo crio config | grep -E 'enable_criu_support|default_runtime'
  sudo /usr/local/sbin/criu check
EOF

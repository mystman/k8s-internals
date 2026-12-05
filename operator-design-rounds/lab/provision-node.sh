#!/usr/bin/env bash
# Provisions the single-node Kubernetes cluster this set's operator runs against:
# CRI-O with CRIU support, runc as the default OCI runtime, CRIU built from source.
#
# Runs INSIDE the guest. Use lab/create-node-vm.sh to produce the guest first.
#
# Descended from kubelet-checkpoint/lab/provision-node.sh — copied, not shared.
# The two sets must each stand alone, so changes here do not propagate there and
# the published lab keeps matching its own script.
#
# Tested on: Ubuntu 24.04 LTS, aarch64, 4 vCPU / 6 GiB. Passwordless sudo.
# Expect ~15 minutes, most of it the CRIU build.
set -euo pipefail

K8S_MINOR=${K8S_MINOR:-v1.37}
CRIO_VERSION=${CRIO_VERSION:-v1.37.0}
CRIU_VERSION=${CRIU_VERSION:-v4.2.1}
ARCH=$(dpkg --print-architecture)   # arm64 | amd64

# ---------------------------------------------------------------------------
# THE SEVEN TRAPS, ALREADY PAID FOR — PLUS AN EIGHTH THIS SET FOUND
#
# Every one of these cost the kubelet-checkpoint set real time. They are listed
# here as a block so this script can be read before it is run, and repeated at
# the step that trips over each one. Do not rediscover them.
#
#   1. The CRI-O bundle's ./install uses `source`, so it must run under bash,
#      not sh.                                                      -> step 2
#   2. CRIU has no Ubuntu arm64 package. It builds from source, and needs
#      uuid-dev and libaio-dev beyond its documented dependency list. -> step 4
#   3. enable_criu_support defaults to FALSE. CRIU is simply ignored
#      without it, with no error anywhere.                          -> step 5
#   4. default_runtime must be runc. The bundled crun is built without
#      checkpoint support and answers `unknown command checkpoint`.  -> step 5
#   5. signature_policy must not leave a namespaced policy in the way, or
#      container RESTORE is refused. AMENDED at CRI-O 1.37.0, where the
#      old fix (signature_policy = "") breaks every image PULL instead.
#                                                                    -> step 5
#   6. Nothing grants `create` on the nodes/checkpoint subresource by
#      default — not even cluster-admin covers the kubelet's caller.  -> step 7
#   7. The kubelet CACHES AUTHORIZATION DECISIONS. The first checkpoint
#      call after the ClusterRole is applied still returns 403. That is
#      not a broken grant. Wait ~30s and retry.                       -> step 8
#
#   8. NEW, found on 2026-09-19 building this node, not inherited: the 1.37.0
#      bundle installs its permissive policy.json to /etc/crio/ rather than to
#      the containers/image system paths, so signature_policy = "" resolves to
#      nothing and kubeadm's preflight fails on every image.          -> step 5
#
# VERSION NOTE (2026-09-19). CRI-O v1.37.0 was published 2026-09-15 and both
# arch tarballs plus the .sha256sum return HTTP 200. It is young and has not
# had the shakedown 1.36.5 has. If runtime behaviour differs from what the
# kubelet-checkpoint set measured on CRI-O 1.36.5, SUSPECT THE CRI-O BUMP
# BEFORE SUSPECTING THE OPERATOR: re-run with CRIO_VERSION=v1.36.5 (also
# verified 200 on 2026-09-19) and record why in research-note.md.
# ---------------------------------------------------------------------------

echo "== 1. kernel prerequisites =="
sudo modprobe br_netfilter
echo br_netfilter | sudo tee /etc/modules-load.d/k8s.conf >/dev/null
printf 'net.bridge.bridge-nf-call-iptables=1\nnet.ipv4.ip_forward=1\n' \
  | sudo tee /etc/sysctl.d/99-k8s.conf >/dev/null
sudo sysctl --system >/dev/null
sudo swapoff -a

echo "== 2. CRI-O $CRIO_VERSION (static bundle) =="
# The pkgs.k8s.io addons repo for cri-o returned 403 when the kubelet-checkpoint
# lab was built; the static bundle is the reliable source and is what both sets
# use. The .sha256sum is fetched and checked rather than trusted.
cd /tmp
curl -sL -O "https://storage.googleapis.com/cri-o/artifacts/cri-o.${ARCH}.${CRIO_VERSION}.tar.gz"
curl -sL -O "https://storage.googleapis.com/cri-o/artifacts/cri-o.${ARCH}.${CRIO_VERSION}.tar.gz.sha256sum"
sha256sum -c "cri-o.${ARCH}.${CRIO_VERSION}.tar.gz.sha256sum"
tar xzf "cri-o.${ARCH}.${CRIO_VERSION}.tar.gz"
# TRAP 1: the bundled install script uses `source`, so it must run under bash.
# Running it with sh fails with a syntax error that looks like a corrupt download.
( cd cri-o && sudo bash ./install )

echo "== 3. Kubernetes tools $K8S_MINOR =="
# v1.37 rather than the published lab's v1.36: chapter 06 wants
# StorageVersionMigrator, which reached GA at 1.37.
# Verified 2026-09-19: core:/stable:/v1.37/deb/Release resolves, Origin
# obs://build.opensuse.org/isv:kubernetes:core:stable:v1.37/deb.
sudo mkdir -p /etc/apt/keyrings
curl -fsSL "https://pkgs.k8s.io/core:/stable:/$K8S_MINOR/deb/Release.key" \
  | sudo gpg --dearmor --yes -o /etc/apt/keyrings/k8s.gpg
echo "deb [signed-by=/etc/apt/keyrings/k8s.gpg] https://pkgs.k8s.io/core:/stable:/$K8S_MINOR/deb/ /" \
  | sudo tee /etc/apt/sources.list.d/k8s.list >/dev/null
sudo apt-get update -qq
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq kubelet kubeadm kubectl jq socat conntrack ethtool

echo "== 4. CRIU $CRIU_VERSION (from source) =="
# TRAP 2: criu has no binary package on Ubuntu 24.04 arm64 —
# `apt-cache policy criu` -> Candidate: (none). It builds from source, and
# uuid-dev and libaio-dev are NOT in CRIU's documented dependency list but the
# build fails without them. Both are in the list below.
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq \
  build-essential libprotobuf-dev libprotobuf-c-dev protobuf-c-compiler protobuf-compiler \
  python3-protobuf libnl-3-dev libnet-dev libcap-dev pkg-config libbsd-dev libnftables-dev \
  libgnutls28-dev libdrm-dev python3-yaml git uuid-dev libaio-dev
cd /tmp && rm -rf criu
git clone -q --depth 1 --branch "$CRIU_VERSION" https://github.com/checkpoint-restore/criu.git
cd criu && make -j"$(nproc)" >/tmp/criu-build.log 2>&1
# `make install` fails generating man pages without asciidoc, and the man pages
# are not wanted. Install the one binary directly.
sudo install -m 0755 criu/criu /usr/local/sbin/criu
sudo ln -sf /usr/local/sbin/criu /usr/local/bin/criu
sudo /usr/local/sbin/criu check

echo "== 5. CRI-O configuration =="
sudo mkdir -p /etc/crio/crio.conf.d
sudo tee /etc/crio/crio.conf.d/10-criu.conf >/dev/null <<EOF
[crio.runtime]
# TRAP 3, now belt and braces. It defaulted to FALSE through 1.36 — CRIU would
# be installed, \`criu check\` would say "Looks good", and checkpoint requests
# would still fail because CRI-O never called it. Verified on 1.37.0:
# \`crio config --default\` now prints \`enable_criu_support = true\`. Setting it
# explicitly costs nothing and keeps the script correct on both.
enable_criu_support = true

# TRAP 4: the bundle ships crun as default_runtime, and that crun is built
# without checkpoint support: it answers \`unknown command checkpoint\`. runc
# ships in the same bundle and has it.
default_runtime = "runc"

[crio.image]
# TRAP 5, AMENDED AT 1.37.0 — READ THIS BEFORE "SIMPLIFYING" IT BACK.
#
# The original form of this line was `signature_policy = ""`, which is what the
# kubelet-checkpoint lab uses on CRI-O 1.36.5. On the v1.37.0 static bundle that
# setting BREAKS EVERY IMAGE PULL, kubeadm's preflight included:
#
#   [ERROR ImagePull]: failed to pull image registry.k8s.io/kube-apiserver:v1.37.0:
#   config file not found: no policy.json file found; searched paths:
#   ["/root/.config/containers/policy.json" "/etc/containers/policy.json"
#    "/usr/share/containers/policy.json"]
#
# Empty does not mean "no signature checking". It means "fall back to the
# containers/image system paths", and the 1.37.0 bundle installs its permissive
# policy to /etc/crio/policy.json instead (its install script, line 63), leaving
# all three system paths empty. The fallback resolves to nothing and the pull is
# refused.
#
# Naming the bundle's own file keeps trap 5's actual intent — no signature policy
# stands between this node and a pull or a restore — and says so out loud.
signature_policy = "/etc/crio/policy.json"
EOF

# The same permissive policy at the containers/image system path, for the tools
# that do not read crio.conf: the demos wrap checkpoint archives with buildah,
# and buildah fails with the identical error if this file is missing.
sudo mkdir -p /etc/containers
sudo cp /etc/crio/policy.json /etc/containers/policy.json
sudo systemctl daemon-reload
sudo systemctl enable --now crio
sleep 5
sudo systemctl is-active crio

echo "== 6. cluster =="
sudo kubeadm init --cri-socket unix:///var/run/crio/crio.sock --pod-network-cidr=10.244.0.0/16
mkdir -p "$HOME/.kube" && sudo cp /etc/kubernetes/admin.conf "$HOME/.kube/config"
sudo chown "$(id -u):$(id -g)" "$HOME/.kube/config"
kubectl apply -f https://github.com/flannel-io/flannel/releases/latest/download/kube-flannel.yml
# single node: without this every workload stays Pending
kubectl taint nodes --all node-role.kubernetes.io/control-plane- || true

echo "== 7. RBAC for the checkpoint subresource =="
# TRAP 6: nothing grants `create` on nodes/checkpoint by default. The caller is
# the apiserver's kubelet client identity, kube-apiserver-kubelet-client — a
# user established by a client certificate, not a ServiceAccount, so it is
# bound by name here.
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
== 8. TRAP 7: the kubelet caches authorization decisions. The first checkpoint
      call after the ClusterRole above still returns 403. Wait ~30s and retry.
      checkpoint-gate.sh does the waiting for you.

Verify:
  kubectl get nodes
  sudo crio config | grep -E 'enable_criu_support|default_runtime'
  sudo /usr/local/sbin/criu check
  ./checkpoint-gate.sh          # the stage-0 gate: must print an archive path
EOF

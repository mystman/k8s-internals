#!/usr/bin/env bash
# The kind tier of this set's lab.
#
# Three tiers exist and they are not interchangeable:
#   envtest       apiserver + etcd, no kubelet  -> ch. 01, 02, 03, 05, 08
#   kind (this)   full cluster, containerd      -> ch. 04, 06, 07
#   the QEMU node CRI-O + CRIU, real kubelet    -> anything that checkpoints
#
#   ./kind-cluster.sh            # create
#   ./kind-cluster.sh --delete
set -euo pipefail

CLUSTER=${CLUSTER:-operator-rounds}

# Pinned by digest, not by tag. A tag is a moving target and this set's
# measurements have to survive a node-image rebuild.
NODE_IMAGE=${NODE_IMAGE:-kindest/node:v1.37.0@sha256:a1ed56cfb0e7b93589bdf97c8cd566405a265939e3620fc4f5de89adff580ae5}

# TRAP: there is no Docker on this machine, and kind does not
# infer podman. Without this, `kind get clusters` fails with
#   template: ps:1:13: ... error calling index: cannot index slice/array with
#   type string
# while the cluster container is running perfectly — a toolchain error that
# reads like a broken cluster. Export it in the shell profile too, not just here.
export KIND_EXPERIMENTAL_PROVIDER=podman

# TRAP: that template error is also what kind v0.27.0
# produced against this podman regardless of the variable. v0.33.0 is the floor.
need=0.33.0
have=$(kind version | awk '{print $2}' | tr -d v)
[ "$(printf '%s\n%s\n' "$need" "$have" | sort -V | head -1)" = "$need" ] \
  || { echo "kind $have is too old; need >= v$need (v0.27.0 tops out ~v1.32)" >&2; exit 1; }

# TRAP: the podman machine ships with 2 GiB. Chapter 03's
# object-count measurements will not fit. 8 GiB is the floor for this set.
mem=$(podman machine inspect podman-machine-default --format '{{.Resources.Memory}}' 2>/dev/null || echo 0)
[ "${mem:-0}" -ge 8192 ] || echo "WARNING: podman machine has ${mem} MiB; chapter 03 wants >= 8192"

if [ "${1:-}" = "--delete" ]; then
  kind delete cluster --name "$CLUSTER"
  exit 0
fi

kind create cluster --name "$CLUSTER" --image "$NODE_IMAGE"

kubectl --context "kind-$CLUSTER" get nodes -o wide
kubectl --context "kind-$CLUSTER" version

cat <<EOF

== kind cluster '$CLUSTER' ready ==
  context     kind-$CLUSTER
  node image  $NODE_IMAGE

envtest, for the chapters that do not need this:
  export KUBEBUILDER_ASSETS="\$(setup-envtest use 1.37.0 -p path)"
EOF

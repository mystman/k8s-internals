# Lab — operator design rounds

Three tiers. They are not interchangeable, and picking the wrong one is the most
expensive mistake available here.

| tier | what it is | script | used by |
|---|---|---|---|
| **envtest** | `kube-apiserver` + `etcd` on the Mac, no kubelet | none — `setup-envtest` | ch. 01, 02, 03, 05, 08 |
| **kind** | full cluster, containerd, on podman | `kind-cluster.sh` | ch. 04, 06, 07 |
| **the node** | QEMU guest: CRI-O + CRIU, real kubelet | `create-node-vm.sh` → `provision-node.sh` | anything that takes a checkpoint |

```sh
export KUBEBUILDER_ASSETS="$(setup-envtest use 1.37.0 -p path)"   # tier 1
./kind-cluster.sh                                                  # tier 2
./create-node-vm.sh                                                # tier 3, host side
scp -i ~/k8s-operator-lab/lab_key -P 2322 provision-node.sh checkpoint-gate.sh lab@127.0.0.1:
~/k8s-operator-lab/ssh-node 'CRIO_VERSION=v1.37.0 K8S_MINOR=v1.37 bash ./provision-node.sh'
~/k8s-operator-lab/ssh-node './checkpoint-gate.sh'                 # the stage-0 gate
./create-node-vm.sh --stop && ./snapshot-disk.sh                   # snapshot needs the VM down
./create-node-vm.sh --boot                                         # bring it back
```

## The port split, and why it exists

This set's node is **not** the `kubelet-checkpoint` set's node. That one is a published
artefact whose whole value is that it still matches its own `provision-node.sh`; an
operator installed into it would invalidate a published set to save fifteen minutes.

```
  published (DO NOT TOUCH)          this set
  ~/k8s-checkpoint-lab              ~/k8s-operator-lab
  ssh       localhost:2222          ssh       localhost:2322
  apiserver localhost:16443         apiserver localhost:16543
  k8s v1.36.4 / CRI-O 1.36.5        k8s v1.37  / CRI-O v1.37.0
  ssh-lab                           ssh-node
```

The port change is the load-bearing part. `ssh -p 2222 lab@localhost` is muscle memory,
and muscle memory is what mutates the wrong VM. `create-node-vm.sh` and
`snapshot-disk.sh` both refuse outright if pointed at the published directory or ports.

## Scripts

| script | runs on | does |
|---|---|---|
| `create-node-vm.sh` | Mac | downloads the pinned cloud image, builds disk + cloud-init seed + ssh key, boots QEMU on 2322/16543. `--boot` / `--stop` for later |
| `provision-node.sh` | the node | CRI-O + CRIU + kubeadm + the `nodes/checkpoint` RBAC. Carries the eight traps as comments |
| `checkpoint-gate.sh` | the node | the stage-0 gate: creates a subject pod, POSTs to the kubelet, retries through the authz-cache 403, prints the archive path |
| `snapshot-disk.sh` | Mac | `qemu-img` internal snapshot of this set's disk, with `--restore` |
| `kind-cluster.sh` | Mac | the kind tier, node image pinned by digest |

`provision-node.sh` is descended from `kubelet-checkpoint/lab/provision-node.sh` by copy, not
by reference. The two must each stand alone.

## Traps

Eight CRI-O/CRIU traps are documented in `provision-node.sh`'s header block and repeated
at the step that trips over each. Seven were paid for once by the `kubelet-checkpoint`
set; do not rediscover them.

The eighth is this set's own, found on 2026-09-19. It is an amendment to trap 5 rather
than a new step: on the CRI-O v1.37.0 static bundle, `signature_policy = ""` — the fix
that keeps container *restore* working at 1.36 — stops `kubeadm init` at preflight
because every image pull is refused. Empty does not mean "no signature checking"; it
means "fall back to the containers/image system paths", and the 1.37.0 bundle installs
its permissive policy to `/etc/crio/policy.json`, which is not one of them. Naming that
file explicitly keeps trap 5's intent and lets the pull succeed.

Three more live in `kind-cluster.sh`: kind needs `KIND_EXPERIMENTAL_PROVIDER=podman`
set explicitly on a Docker-less machine, kind must be ≥ v0.33.0 to serve a v1.37 node
image, and the podman machine needs ≥ 8 GiB for chapter 03.

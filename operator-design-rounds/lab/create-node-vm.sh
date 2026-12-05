#!/usr/bin/env bash
# Creates the FRESH QEMU node this set uses, on the host (macOS, Apple silicon).
#
# This is the half that provision-node.sh cannot do: provision-node.sh runs *inside* an
# already-booted Ubuntu guest. This script is what produces that guest.
#
#   ./create-node-vm.sh           # download, build disk + seed, boot, wait for ssh
#   ./create-node-vm.sh --boot    # just boot an already-created VM
#   ./create-node-vm.sh --stop    # graceful guest shutdown, then wait for qemu to exit
#
# Tested on: macOS 27.0 (Darwin 27.0.0), Apple silicon, QEMU 11.1.1, 2026-09-19.
set -euo pipefail

# ---------------------------------------------------------------------------
# WHY THIS SET GETS ITS OWN VM, ON ITS OWN PORTS
#
# The `kubelet-checkpoint` set ships a reproducible lab: ~/k8s-checkpoint-lab,
# ssh on 2222, apiserver on 16443. That VM is a published artefact — its value
# is that it still matches kubelet-checkpoint/lab/provision-node.sh. Installing
# an operator into it would invalidate a published set to save fifteen minutes.
#
# So: different directory, different ports, different ssh key. The port change
# is the load-bearing part, because `ssh -p 2222 lab@localhost` is muscle memory
# and muscle memory is what mutates the wrong VM.
#
#   published (DO NOT TOUCH)      this set
#   ~/k8s-checkpoint-lab          ~/k8s-operator-lab
#   ssh       localhost:2222      ssh       localhost:2322
#   apiserver localhost:16443     apiserver localhost:16543
#   k8s v1.36.4 / CRI-O 1.36.5    k8s v1.37  / CRI-O v1.37.0
# ---------------------------------------------------------------------------

LAB_DIR=${LAB_DIR:-$HOME/k8s-operator-lab}
SSH_PORT=${SSH_PORT:-2322}
API_PORT=${API_PORT:-16543}
VM_CPUS=${VM_CPUS:-4}
VM_MEM=${VM_MEM:-6144}          # MiB — matches the proven kubelet-checkpoint node
DISK_SIZE=${DISK_SIZE:-40G}
HOSTNAME_=${HOSTNAME_:-opnode}

# Pinned deliberately. `noble/current` moves whenever Canonical rebuilds, which
# would make this script produce a different node next month. Verified
# 2026-09-19: serial 20260911, sha256 below, HTTP 200.
IMG_URL=${IMG_URL:-https://cloud-images.ubuntu.com/noble/20260911/noble-server-cloudimg-arm64.img}
IMG_SHA=${IMG_SHA:-7b682958a67ff5de068e36de6af8b75fa645d296af5a70d6500527f6a33781db}

# Refuse to run anywhere near the published lab. Cheap guard, expensive mistake.
case "$LAB_DIR" in
  *k8s-checkpoint-lab*)
    echo "REFUSING: \$LAB_DIR points at the published kubelet-checkpoint VM." >&2
    exit 1 ;;
esac
if [ "$SSH_PORT" = "2222" ] || [ "$API_PORT" = "16443" ]; then
  echo "REFUSING: those are the published VM's ports." >&2
  exit 1
fi

boot_vm() {
  cd "$LAB_DIR"
  # -nographic with serial to a file: the VM detaches and the boot log is
  # greppable afterwards. `-monitor none` keeps stdin free.
  # nohup + disown: the VM must outlive the shell that launched it. Without
  # this a SIGHUP to the parent takes the node down mid-provision.
  nohup qemu-system-aarch64 \
    -machine virt,accel=hvf -cpu host -smp "$VM_CPUS" -m "$VM_MEM" \
    -drive if=pflash,format=raw,readonly=on,file=edk2-aarch64-code.fd \
    -drive if=pflash,format=raw,file=efivars.fd \
    -drive if=virtio,format=qcow2,file=disk.qcow2 \
    -drive if=virtio,format=raw,file=seed.iso \
    -device virtio-net-pci,netdev=n0 \
    -netdev "user,id=n0,hostfwd=tcp::${SSH_PORT}-:22,hostfwd=tcp::${API_PORT}-:6443" \
    -nographic -serial file:serial.log -monitor none \
    >vm.out 2>&1 &
  QEMU_PID=$!
  disown "$QEMU_PID" 2>/dev/null || true
  echo "$QEMU_PID" > qemu.pid
  echo "qemu pid $QEMU_PID — serial log: $LAB_DIR/serial.log"
}

stop_vm() {
  # A graceful guest shutdown, then wait for QEMU itself to exit. These are two
  # separate events: the guest can be down (ssh dead, "Job .../stop running" in
  # serial.log) while qemu-system-aarch64 is still holding disk.qcow2 open, and
  # qemu-img refuses to touch an image a live process holds. Checking for the
  # guest and calling it stopped is how you corrupt the qcow2.
  cd "$LAB_DIR"
  [ -f qemu.pid ] || { echo "no qemu.pid in $LAB_DIR"; return 0; }
  pid=$(cat qemu.pid)
  kill -0 "$pid" 2>/dev/null || { echo "qemu $pid is not running"; return 0; }
  ./ssh-node 'sudo shutdown -h now' 2>/dev/null || true
  echo -n "waiting for qemu $pid to exit"
  for _ in $(seq 1 60); do
    kill -0 "$pid" 2>/dev/null || { echo " — stopped"; return 0; }
    echo -n "."; sleep 3
  done
  echo; echo "still alive after 3 min; sending SIGTERM"
  kill "$pid" 2>/dev/null || true
}

case "${1:-}" in
  --boot) boot_vm; exit 0 ;;
  --stop) stop_vm; exit 0 ;;
esac

# --- 0. refuse to clobber an existing VM ------------------------------------
if [ -f "$LAB_DIR/disk.qcow2" ]; then
  echo "REFUSING: $LAB_DIR/disk.qcow2 already exists. Use --boot, or move it aside." >&2
  exit 1
fi
if nc -z -G1 localhost "$SSH_PORT" 2>/dev/null; then
  echo "REFUSING: something is already listening on $SSH_PORT." >&2
  exit 1
fi

mkdir -p "$LAB_DIR/seed"
cd "$LAB_DIR"

# --- 1. base image ----------------------------------------------------------
echo "== 1. Ubuntu 24.04 cloud image =="
if [ ! -f noble-arm64.img ]; then
  # The published lab already holds a copy. Reading it is safe — the guard above
  # is about writing. Falling back to the download keeps this script standalone.
  if [ -f "$HOME/k8s-checkpoint-lab/noble-arm64.img" ]; then
    echo "   reusing the cached base image (read-only copy)"
    cp "$HOME/k8s-checkpoint-lab/noble-arm64.img" noble-arm64.img
  else
    curl -fL -o noble-arm64.img "$IMG_URL"
    got=$(shasum -a 256 noble-arm64.img | cut -d' ' -f1)
    [ "$got" = "$IMG_SHA" ] || { echo "sha256 mismatch: $got" >&2; exit 1; }
  fi
fi

# --- 2. disk ----------------------------------------------------------------
echo "== 2. disk.qcow2 ($DISK_SIZE) =="
# A copy, not a backing-file overlay: a qcow2 with a backing file pointing into
# ~/k8s-checkpoint-lab would couple this VM's integrity to the published one.
cp noble-arm64.img disk.qcow2
qemu-img resize disk.qcow2 "$DISK_SIZE"

# --- 3. firmware ------------------------------------------------------------
echo "== 3. EDK2 firmware =="
FW_DIR=${FW_DIR:-/opt/homebrew/share/qemu}
cp "$FW_DIR/edk2-aarch64-code.fd" edk2-aarch64-code.fd
# efivars must be writable and its own copy per VM — this is where the boot
# entry is stored. Sharing it between VMs is a good way to boot the wrong disk.
cp "$FW_DIR/edk2-arm-vars.fd" efivars.fd

# --- 4. ssh key -------------------------------------------------------------
echo "== 4. ssh key =="
[ -f lab_key ] || ssh-keygen -t ed25519 -N '' -C 'k8s-operator-lab' -f lab_key

# --- 5. cloud-init seed -----------------------------------------------------
echo "== 5. cloud-init seed =="
cat > seed/meta-data <<EOF
instance-id: k8s-operator-lab
local-hostname: $HOSTNAME_
EOF
cat > seed/user-data <<EOF
#cloud-config
hostname: $HOSTNAME_
users:
  - name: lab
    sudo: ALL=(ALL) NOPASSWD:ALL
    shell: /bin/bash
    ssh_authorized_keys:
      - $(cat lab_key.pub)
ssh_pwauth: false
package_update: true
packages:
  # NOTE: no 'criu' here, unlike the kubelet-checkpoint seed. Ubuntu 24.04 has
  # no criu package on arm64 (apt-cache policy criu -> Candidate: (none)), so
  # listing it only makes cloud-init log a failure. provision-node.sh builds it.
  - jq
  - curl
  - socat
  - conntrack
  - ethtool
runcmd:
  - [ modprobe, br_netfilter ]
  - [ sh, -c, "echo br_netfilter > /etc/modules-load.d/k8s.conf" ]
  - [ sh, -c, "printf 'net.bridge.bridge-nf-call-iptables=1\nnet.ipv4.ip_forward=1\n' > /etc/sysctl.d/99-k8s.conf" ]
  - [ sysctl, --system ]
  - [ swapoff, -a ]
  - [ touch, /var/lib/cloud/instance/CLOUDINIT_DONE ]
EOF
# macOS has no xorriso/genisoimage. hdiutil makehybrid does the job; the volume
# name MUST be CIDATA or cloud-init's NoCloud datasource will not find the seed.
rm -f seed.iso
hdiutil makehybrid -o seed.iso -iso -joliet -default-volume-name CIDATA seed/ >/dev/null

# --- 6. ssh wrapper ---------------------------------------------------------
cat > ssh-node <<EOF
#!/usr/bin/env bash
# ssh into THIS set's node (port $SSH_PORT). The published lab is on 2222.
exec ssh -i "\$(dirname "\$0")/lab_key" -o StrictHostKeyChecking=no \\
  -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR \\
  -p $SSH_PORT lab@127.0.0.1 "\$@"
EOF
chmod +x ssh-node

# --- 7. boot ----------------------------------------------------------------
echo "== 6. boot =="
boot_vm

echo "== 7. waiting for ssh on $SSH_PORT (up to 5 min) =="
for i in $(seq 1 60); do
  if ./ssh-node true 2>/dev/null; then echo "   ssh is up"; break; fi
  sleep 5
done
./ssh-node 'cloud-init status --wait' || true

cat <<EOF

== created ==
  dir        $LAB_DIR
  ssh        $LAB_DIR/ssh-node        (port $SSH_PORT)
  apiserver  https://127.0.0.1:$API_PORT

Next:
  scp -i $LAB_DIR/lab_key -P $SSH_PORT provision-node.sh lab@127.0.0.1:
  $LAB_DIR/ssh-node 'CRIO_VERSION=v1.37.0 K8S_MINOR=v1.37 bash ./provision-node.sh'
EOF

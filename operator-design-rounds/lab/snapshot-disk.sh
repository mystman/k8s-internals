#!/usr/bin/env bash
# Snapshots THIS set's node disk, so the lab can be rewound to a known-good
# state without a 15-minute reprovision.
#
#   ./snapshot-disk.sh                    # take the default stage-0 snapshot
#   ./snapshot-disk.sh my-tag             # take a named one
#   ./snapshot-disk.sh --list
#   ./snapshot-disk.sh --restore <tag>
#
# Take the first one BEFORE the operator goes anywhere near the node
# (the stage-0 gate).
set -euo pipefail

LAB_DIR=${LAB_DIR:-$HOME/k8s-operator-lab}
DISK="$LAB_DIR/disk.qcow2"

# The published kubelet-checkpoint VM must stay byte-identical (stage-0 exit
# criterion). qemu-img snapshot WRITES to the image, so guard hard.
case "$LAB_DIR" in
  *k8s-checkpoint-lab*)
    echo "REFUSING: that is the published kubelet-checkpoint VM." >&2; exit 1 ;;
esac
[ -f "$DISK" ] || { echo "no disk at $DISK" >&2; exit 1; }

# qemu-img refuses to touch an image a running VM holds open, and doing it
# anyway would corrupt the qcow2. Shut the guest down first.
if pgrep -f "file=$DISK" >/dev/null 2>&1 || pgrep -f 'qemu-system-aarch64.*disk.qcow2' >/dev/null 2>&1; then
  echo "The VM is running. Shut it down first:"
  echo "  $LAB_DIR/ssh-node 'sudo shutdown -h now' || true"
  echo "then re-run this. Boot again with: $(dirname "$0")/create-node-vm.sh --boot"
  exit 1
fi

case "${1:-}" in
  --list)
    qemu-img snapshot -l "$DISK"; exit 0 ;;
  --restore)
    tag=${2:?need a snapshot tag}
    qemu-img snapshot -a "$tag" "$DISK"
    echo "restored to '$tag' — boot with create-node-vm.sh --boot"; exit 0 ;;
esac

TAG=${1:-stage-0-clean}
# Internal qcow2 snapshot rather than a file copy: it costs kilobytes instead of
# duplicating 4+ GiB, and `-a` rolls back in place.
qemu-img snapshot -c "$TAG" "$DISK"
echo "== snapshots on $DISK =="
qemu-img snapshot -l "$DISK"
cat <<EOF

Rewind later with:
  $(basename "$0") --restore $TAG
EOF

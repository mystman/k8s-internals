# Stage 0 exit criterion: a Checkpoint CR makes the kubelet write an archive,
# with the CONTROLLER as the caller, and the path lands in status.
# Run on the operator lab node, 2026-09-19.
#
# Build and side-load the controller image (on the Mac):
#   podman build -t localhost/kube-checkpointer:v0.1 .
#   podman save --format oci-archive -o /tmp/kube-checkpointer-v0.1.tar \
#     localhost/kube-checkpointer:v0.1
#   scp -P 2322 /tmp/kube-checkpointer-v0.1.tar lab@127.0.0.1:/tmp/
#   make build-installer IMG=localhost/kube-checkpointer:v0.1
#   scp -P 2322 dist/install.yaml lab@127.0.0.1:/tmp/
#
# On the node:
#   sudo apt-get install -y skopeo          # see the conffile trap in the txt header
#   sudo skopeo copy oci-archive:/tmp/kube-checkpointer-v0.1.tar \
#     containers-storage:localhost/kube-checkpointer:v0.1
#   kubectl label node opnode checkpoint.mystman.com/checkpointer=true
#   kubectl apply -f /tmp/install.yaml
#   kubectl -n kube-checkpointer-system rollout status \
#     deploy/kube-checkpointer-controller-manager
#
# Then this transcript:
~/k8s-operator-lab/ssh-node 'bash /tmp/roundtrip.sh'
#
# which applies:
#   apiVersion: checkpoint.mystman.com/v1alpha1
#   kind: Checkpoint
#   metadata: {name: roundtrip, namespace: default}
#   spec: {podName: counter, containerName: app, namespace: default}

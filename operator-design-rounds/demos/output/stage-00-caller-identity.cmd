# Proves the stage-0 exit criterion's "with the controller as the caller" clause:
# the kubelet authenticated the operator's service account, not the node's
# apiserver-kubelet-client certificate that sitting 0.2's by-hand gate used.
#
# Negative control. Drop nodes/checkpoint from the operator's ClusterRole, wait out
# the kubelet's 5m authorized-decision cache, then ask for a checkpoint: the kubelet's
# 403 body names the identity it rejected. Run on the node, 2026-09-19.
~/k8s-operator-lab/ssh-node 'bash /tmp/negctl2.sh'
#
#   kubectl get clusterrole kube-checkpointer-manager-role -o json \
#     | jq '.rules |= map(select((.resources // []) | index("nodes/checkpoint") | not))' \
#     | kubectl apply -f -
#   sleep 330
#   kubectl apply -f - <<< '<a Checkpoint named denied, same pod and container>'
#   kubectl -n kube-checkpointer-system logs deploy/kube-checkpointer-controller-manager
#
# Then restore and watch the SAME object converge with no edit to it:
~/k8s-operator-lab/ssh-node 'bash /tmp/restore.sh'
#
#   kubectl apply -f /tmp/install.yaml

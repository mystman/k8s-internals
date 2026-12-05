# The stage-0 gate (§5.1 task 0.B): prove BY HAND that the kubelet on this node
# writes a checkpoint archive, before any controller code exists. If this does
# not pass, no amount of operator code will help.
#
# The caller here is the node's own apiserver-kubelet-client certificate, NOT the
# operator. The controller-as-caller receipt is the separate
# stage-00-caller-identity pair.
#
# Script: lab/checkpoint-gate.sh. Runs ON THE NODE.
# First run 2026-09-19 21:42Z; this transcript is the 2026-09-20 re-run.

scp -i ~/k8s-operator-lab/lab_key -P 2322 lab/checkpoint-gate.sh lab@127.0.0.1:
~/k8s-operator-lab/ssh-node './checkpoint-gate.sh'

# the baseline rows quoted in the header, read off the running node:
~/k8s-operator-lab/ssh-node 'kubectl get nodes -o wide'
~/k8s-operator-lab/ssh-node 'crio --version; criu --version'
~/k8s-operator-lab/ssh-node 'sudo curl -sk \
  --cert /etc/kubernetes/pki/apiserver-kubelet-client.crt \
  --key  /etc/kubernetes/pki/apiserver-kubelet-client.key \
  https://localhost:10250/metrics | grep ContainerCheckpoint'

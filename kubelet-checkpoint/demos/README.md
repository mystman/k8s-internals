# Demos — The Kubelet Checkpoint API

Everything here runs **on a Linux node** with a cluster that can serve the
checkpoint endpoint. If you do not have one, `../lab/provision-node.sh` builds it.

Requirements on the node: `kubectl` with admin kubeconfig, `jq`, `buildah`,
passwordless `sudo`, and the RBAC from the provisioning script.

## Demo map

| Script | Shows | Chapter |
|---|---|---|
| `scripts/checkpoint-once.sh` | One checkpoint: timing, archive mode/size, members, non-destructive check | 01 |
| `scripts/restore-once.sh` | Wrap an archive as an OCI image and start a pod from it; counts boot banners | 03 |
| `scripts/survive-matrix.sh` | **The headline table** — memory / file / child / TCP, checkpoint and restore | 04 |
| `scripts/size-vs-rss.sh` | Archive size and checkpoint time versus resident memory | 03 |
| `scripts/secret-in-archive.sh` | Recover a Kubernetes Secret from the archive with `strings` | 05 |
| `subject/` | The Go test subject: one flag per kind of runtime state | 04, 05 |

## Building the subject image

The subject is a static Go binary. Cross-compile on any machine, copy to the node,
and wrap it in an image **on a conventional base** (see the traps below):

```sh
CGO_ENABLED=0 GOOS=linux GOARCH=arm64 go build -ldflags="-s -w" -o subject ./subject
scp subject <node>:/tmp/subject

# on the node
c=$(sudo buildah from docker.io/library/busybox:1.36)
sudo buildah copy $c /tmp/subject /subject
sudo buildah config --entrypoint '["/subject"]' --cmd "" $c
sudo buildah commit --quiet $c localhost/subject:v2
sudo buildah rm $c
```

Subject flags: `-file` (hold an open fd), `-child` (fork a child), `-tcp` (hold an
established connection to `$PEER`), `-secret <s>` / `$SECRET_VALUE` (hold a string in
memory), `-alloc <MiB>` (ballast). `subject serve` runs the TCP peer.

## What varies on your run

**Durable — expect these to reproduce:**

- The 403 on the first call, and its exact wording.
- The archive member list; `0600 root:root`; `KeepRunning` behaviour (pod stays Running, 0 restarts).
- Memory, open fd and child process all surviving a restore; the child keeping its PID.
- An established TCP connection **refusing the checkpoint**, at `criu/sk-inet.c:200`.
- A Secret recoverable from `checkpoint/pages-1.img` and `spec.dump`.
- Archive size approaching 1× RSS as anonymous memory grows.

**Run-specific:** every byte count, every millisecond, PIDs, ports, tick values, and
the number of CRIU image files (it depends on the workload's namespaces and threads).

## Traps hit while building these

1. **`Signal(nil)` is not a liveness probe.** The first subject reported `child=DEAD`
   for a healthy child. Use `syscall.Signal(0)`.

2. **A `FROM scratch` workload image checkpointed fine but would not restore.** CRIU
   reported `mnt: No mapping for 1445:(null) mountpoint` and the container then started
   fresh. The same experiment on a busybox base restored correctly. Root cause not
   established; all measurements therefore use a conventional base image. If you build
   the subject on scratch you will reproduce the failure, not the finding.

3. **CRI-O restores the container log too.** A restored pod's log *begins with the
   original boot banner*, so it looks like a restart. The first version of
   `survive-matrix.sh` concluded "process restarted" for every variant because of this.
   The reliable test is **exactly one boot banner** plus a counter that never resets.

4. **`buildah add` on a tar extracts it.** That is what the restore recipe wants — the
   image must contain the *contents* of the archive at `/`, not the tar itself. Using
   `copy` instead produces an image CRI-O will not recognise as a checkpoint.

5. **The kubelet caches authorization decisions.** After applying the ClusterRole, the
   next call can still return 403. Wait and retry before doubting the RBAC.

6. **`crictl ps --name app` is ambiguous** when several pods have a container called
   `app`. Select on `.labels."io.kubernetes.pod.name"` instead.

7. **The archive is `0600 root:root`.** A glob in a non-root shell silently matches
   nothing; run the whole pipeline under `sudo sh -c '...'`.

No script here is designed to fail. `survive-matrix.sh`'s TCP variant **reports** a
refusal — that is the finding, not a broken script.

## Verifying the source quotes yourself

```sh
# runtime support
curl -s https://raw.githubusercontent.com/containerd/containerd/main/internal/cri/server/container_checkpoint.go
curl -s https://raw.githubusercontent.com/cri-o/cri-o/main/server/container_checkpoint.go

# the three-field CRI request, on the release you run
curl -s https://raw.githubusercontent.com/kubernetes/kubernetes/release-1.36/staging/src/k8s.io/cri-api/pkg/apis/runtime/v1/api.proto | grep -A 8 'message CheckpointContainerRequest'

# the feature gate, which is authoritative for status
curl -s https://raw.githubusercontent.com/kubernetes/kubernetes/master/pkg/features/kube_features.go | grep -A 4 'ContainerCheckpoint: {'

# no restore endpoint
curl -s https://raw.githubusercontent.com/kubernetes/kubernetes/master/pkg/kubelet/server/server.go | grep -ic restore
```

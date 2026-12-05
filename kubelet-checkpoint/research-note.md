# Research note — the kubelet checkpoint API

**Compiled:** 2026-09-13
**Method:** a working single-node lab built first (see §0), then primary sources —
raw files from `kubernetes/kubernetes`, `kubernetes/enhancements`, `cri-o/cri-o`,
`containerd/containerd`, the CRIU wiki, and two kubernetes.io posts. Every runtime
claim below was either executed on the lab (rung 1) or read from the pinned source
tree (rung 2).

---

## 0. The lab (established before any claim was written)

| Component | Version | How obtained |
|---|---|---|
| Host | Apple silicon, macOS 26.6.2, 32 GiB | — |
| Guest | Ubuntu 24.04.5 LTS, **aarch64** | QEMU + cloud image, 4 vCPU / 6 GiB |
| Kernel | **6.8.0-139-generic** | distro |
| Kubernetes | **v1.36.4** | `pkgs.k8s.io` core:/stable:/v1.36 |
| CRI-O | **1.36.5** | static bundle, `storage.googleapis.com/cri-o/artifacts` |
| CRIU | **4.2.1** | **built from source** — see §6.1 |
| runc | 1.5.1 | shipped in the CRI-O bundle |
| crun | 1.29.1 | shipped in the CRI-O bundle (default runtime) |
| cgroups | v2 (`cgroup2fs`) | distro default |

`criu check` → `Looks good.` `criu check --all` warns:
`Dirty tracking is OFF. Memory snapshot will not work.` (relevant to §7).

---

## 1. The feature gate: beta since 1.30, still beta at 1.37

`pkg/features/kube_features.go` on master:

```go
// owner: @adrianreber
// kep: https://kep.k8s.io/2008
// Enables container Checkpoint support in the kubelet
ContainerCheckpoint featuregate.Feature = "ContainerCheckpoint"
...
ContainerCheckpoint: {
    {Version: version.MustParse("1.25"), Default: false, PreRelease: featuregate.Alpha},
    {Version: version.MustParse("1.30"), Default: true,  PreRelease: featuregate.Beta},
},
```

There is **no GA entry**. Confirmed live on the lab (rung 1):

```
kubernetes_feature_enabled{name="ContainerCheckpoint",stage="BETA"} 1
```

> **Correction.** `keps/sig-node/2008-.../kep.yaml` records
> `stage: beta`, `latest-milestone: "v1.30"`, and `milestone.stable: "v1.33"`,
> with `last-updated: 2024-02-08`. Stable at 1.33 **did not happen** — the gate is
> still Beta at 1.36 and on master. The KEP document is stale relative to the code;
> trust the gate registry, not the KEP's milestone field.

**Practical consequence:** on ≥1.30 no `--feature-gates` flag is needed. Write-ups
that tell you to enable `ContainerCheckpoint` are describing 1.25–1.29.

---

## 2. The kubelet endpoint

`pkg/kubelet/server/server.go`:

- `checkpointPath = "/checkpoint/"` (line 117)
- the route is registered only when the gate is on: *"Only enable checkpoint API if
  the feature is enabled"* (line ~692), `ws.Path(checkpointPath)`, `To(s.checkpoint)`
- handler `func (s *Server) checkpoint(...)` at line ~1278
- error text template at line ~1342: `"checkpointing of %v/%v/%v failed (%v)"`

Route shape: `POST /checkpoint/{namespace}/{pod}/{container}` on the kubelet's
authenticated port (10250).

**Measured (rung 1).** With the apiserver's kubelet client cert but no extra RBAC:

```
Forbidden (user=kube-apiserver-kubelet-client, verb=create,
           resource=nodes, subresource(s)=[checkpoint])
HTTP 403
```

So the kubelet delegates authorization to the API server, and the caller needs
`create` on the `nodes/checkpoint` subresource. After binding a ClusterRole granting
exactly that, and waiting out the kubelet's authorization cache, the same call
returns 200. **The authz cache matters** — the grant is not effective immediately.

Success response (rung 1):

```json
{"items":["/var/lib/kubelet/checkpoints/checkpoint-counter_default-app-2026-09-13T17:38:36Z.tar"]}
```

---

## 3. What the kubelet hands to the runtime

`staging/src/k8s.io/cri-api/.../v1/api.proto`, release-1.36:

```proto
message CheckpointContainerRequest {
    string container_id = 1;   // ID of the container to be checkpointed.
    string location     = 2;   // Location of the checkpoint archive used for export
    int64  timeout      = 3;   // Timeout in seconds; 0 = CRI default
}
```

That is the entire contract: an ID, a path, a timeout. No options for what to
capture, no page-server, no pre-dump.

---

## 4. Only one runtime implements it

**containerd does not.** `internal/cri/server/container_checkpoint.go` on `main` is a
34-line file whose body is:

```go
func (c *criService) CheckpointContainer(ctx context.Context, r *runtime.CheckpointContainerRequest) (res *runtime.CheckpointContainerResponse, err error) {
	// The next line is just needed to make the linter happy.
	containerCheckpointTimer.WithValues("no-runtime").UpdateSince(time.Now())
	return nil, status.Errorf(codes.Unimplemented, "method CheckpointContainer not implemented")
}
```

**Consequence:** `kind`, and any containerd-based cluster, cannot serve this feature
at all. A secondary source encountered during research claimed container-level
checkpoint "is already available" in containerd; that is wrong for the CRI path.

**CRI-O does.** `server/container_checkpoint.go` implements it, gated on
`s.config.CheckpointContainerEnabled()`, else `"checkpoint/restore support not available"`.

---

## 5. The checkpoint is non-destructive — by hardcoding

`cri-o/server/container_checkpoint.go`:

```go
opts := &lib.ContainerCheckpointOptions{
    TargetFile: req.GetLocation(),
    // For the forensic container checkpointing use case we
    // keep the container running after checkpointing it.
    KeepRunning: true,
}
```

`KeepRunning` is **not** derived from the request — the CRI message has no such
field (§3). Via the kubelet API you cannot ask for a destructive checkpoint.

**Measured (rung 1).** After a successful checkpoint the pod was `Running`,
`restartCount=0`, `startedAt` unchanged, and its in-container counter kept advancing.

---

## 6. Enabling it is not automatic

### 6.1 CRIU is not packaged for Ubuntu 24.04 arm64
`apt-cache policy criu` → `Candidate: (none)`; `apt-cache search criu` returns only
`golang-github-checkpoint-restore-go-criu-dev`. CRIU 4.2.1 was **built from source**
(deps beyond the documented list: `uuid-dev`, `libaio-dev`; `make install` fails on
man pages without `asciidoc` — install the binary directly).

### 6.2 CRI-O ships CRIU support **off**
`crio --help`:
`--enable-criu-support  Enable CRIU integration, requires that the criu binary is
available in $PATH. (default: false)`

### 6.3 The default runtime cannot do it
CRI-O's bundle defaults to **crun**, and the bundled crun 1.29.1 answers
`crun checkpoint --help` with **`unknown command checkpoint`**. The bundled runc 1.5.1
answers `runc checkpoint - checkpoint a running container`.

Error seen with crun as default (rung 1):

```
checkpointing of default/counter/app failed (rpc error: code = Unknown desc =
failed to checkpoint container ...: configured runtime does not support checkpoint/restore)
HTTP 500
```

Raised at `cri-o/internal/oci/runtime_oci.go:1934`, inside:

```go
func (r *runtimeOCI) checkpointRestoreSupported(runtimePath string) error {
	if err := criu.CheckForCriu(criu.PodCriuVersion); err != nil { ... }
	if !crutils.CRRuntimeSupportsCheckpointRestore(runtimePath) {
		return errors.New("configured runtime does not support checkpoint/restore")
	}
	return nil
}
```

Fix: `default_runtime = "runc"` in a `crio.conf.d` drop-in.

---

## 7. Restore: not a kubelet verb, on any version checked

- `pkg/kubelet/server/server.go` on **master** contains **no** occurrence of `restore`.
  There is no restore endpoint.
- cri-api **release-1.36** (the version under test) declares exactly one relevant RPC:
  `CheckpointContainer`. No `CheckpointPod`, no `RestorePod`.
- cri-api **master** adds `CheckpointPod` and `RestorePod` — pod-level work
  (KEP-5823), *not yet in a release under test here*. Its own proto comment describes
  the freeze/resume contract and says restored containers "must be in the CREATED
  state and must not have executed the restored process".

So on 1.36: checkpoint is an API; **restore is not**. The documented restore path is
userland — wrap the archive into an OCI image and reference it from a pod spec —
which is a container-runtime capability, not a Kubernetes verb.

---

## 8. What CRIU itself refuses

From the CRIU wiki, *What cannot be checkpointed* (retrieved 2026-09-13):

Requires a special option: **external resources**, **file locks** (`--file-locks`),
invisible files. Cannot be dumped at all: **devices** (character/block, except
virtual ones like null/zero and TUN), **open files from a lazily unmounted
filesystem**, **tasks with a debugger attached** (ptrace is single-holder, so
gdb/strace block a dump), tasks of another user when CRIU runs non-root,
**sockets other than TCP, UDP, UNIX, packet and netlink**, packetized (`O_DIRECT`)
pipes, cork-ed UDP sockets, files passed over unix sockets, SysVIPC memory segments
without an IPC namespace.

Note the page's own framing: *"there is no 'What cannot be restored' article, and
never will be. If something was dumped, it should be restored."*

---

## 9. The Working Group

"Announcing the Checkpoint/Restore Working Group", kubernetes.io, **2026-01-21**,
by Radostin Stoyanov, Viktória Spišaková, Adrian Reber, Peter Hunt. Stated purpose:
facilitate integration of checkpoint/restore into Kubernetes by connecting the
Kubernetes community and the CRIU ecosystem. Six use cases listed, including
interactive-workload resource optimisation, faster startup, periodic
fault-tolerance checkpoints, interruption-aware scheduling, **pod migration across
nodes**, and forensic checkpointing.

---

## 10. Open questions at time of writing

- Archive size vs RSS, and checkpoint/restore wall-clock times — measured per chapter.
- Whether a restored container resumes the process or starts it fresh on this stack.
- Whether an established TCP connection survives without `--tcp-established`.
- `CheckpointPod`/`RestorePod` behaviour — cannot be tested; not in 1.36.
- Whether dirty-tracking being OFF on this kernel blocks anything in the
  container path (it blocks pre-dump/iterative transfer, which upstream does not use).

---

## 11. Corrections and additions from execution (2026-09-13)

§§1–9 were written against source and docs, then checked on the lab. What changed:

### 11.1 The TCP result is stronger than "does not survive"
An established TCP connection does not degrade the checkpoint — it **prevents** it:

```
Error (criu/sk-inet.c:200): inet: Connected TCP socket, consider using --tcp-established option.
Error (criu/cr-dump.c:1975): Dumping FAILED.       HTTP 500, no archive written
```

Combined with §3 and §5 (three-field CRI request, three-field CRI-O options), the
suggested option is unreachable. This is the set's headline finding.

### 11.2 Everything else tested did survive, completely
Two independent runs of the matrix agreed:

| state | checkpoint | restore |
|---|---|---|
| in-memory counter | ok ~90 ms | resumed (tick 11 → 21, one boot banner) |
| open file descriptor | ok | still writable, same fd number |
| child process | ok | alive, **same PID** |
| established TCP | **refused** | never reached |

### 11.3 Restore works, and needed one undocumented change
CRI-O refuses restore while a namespaced signature policy resolves
(`server/container_restore.go:91`), and the static bundle installs one. With
`signature_policy = ""` a restored pod resumed a busybox counter from **1158** to
**1182**. Note this means checkpoint images bypass signature verification.

### 11.4 Archive size approaches 1× RSS
| alloc | RSS | archive | ratio | checkpoint ms |
|---|---|---|---|---|
| 0 MiB | 2,908 kB | 956 kB | 0.32 | 97 |
| 16 MiB | 19,528 kB | 17.9 MB | 0.89 | 119 |
| 64 MiB | 68,776 kB | 68.4 MB | 0.97 | 180 |
| 256 MiB | 265,552 kB | 269.9 MB | 0.99 | 554 |

The low ratio for a small process is shared file-backed pages being referenced rather
than copied; anonymous memory is copied in full.

### 11.5 A memory-only secret is trivially recoverable
A value supplied via `secretKeyRef` appeared 0 times in pod logs and 0 times in the pod
spec, and twice in the archive — `checkpoint/pages-1.img` and `spec.dump` — recovered
with `strings | grep`. Archive is `0600 root:root`.

Re-run 2026-09-15 to capture the literal output for the chapter page (the earlier page
carried an illustrative value that the script cannot generate — corrected):

```
occurrences in pod logs : 0
occurrences in pod spec : 0
archive mode=600 owner=root:root bytes=969216
== archive members containing the canary ==
spec.dump
checkpoint/pages-1.img
== recovered from the memory pages ==
CANARY-24ba3812cfcf82b8-synthetic
```

The canary is generated from `/dev/urandom` per run, so the value and the archive size
both differ run to run; the two member names and the 0/0 counts do not.

### 11.6 Environment obstacles worth recording
- **CRIU is not packaged for Ubuntu 24.04 arm64** (`Candidate: (none)`); built from
  source, needing `uuid-dev` and `libaio-dev` beyond the documented list.
- **CRI-O's `--enable-criu-support` defaults to false.**
- **The bundled crun 1.29.1 answers `unknown command checkpoint`**; runc 1.5.1 supports
  it. CRI-O defaults to crun, so a stock install fails.
- **The pkgs.k8s.io CRI-O addons repo returned 403**; the static bundle worked.
- **The kubelet caches authorization**, so the first call after granting RBAC still 403s.

### 11.7 A measurement artefact that produced a wrong answer
CRI-O restores the container log along with the process, so a restored pod's log begins
with the original boot banner. An early matrix run therefore reported "restarted" for
every variant. The reliable signal is exactly **one** boot banner plus a monotonic
counter that never resets.

### 11.8 One unexplained failure
A workload image built `FROM scratch` checkpointed successfully but **failed to
restore**, with `mnt: No mapping for 1445:(null) mountpoint`, after which the container
started fresh. The same experiment on a busybox base restored correctly. Not
root-caused; all measurements use a conventional base image.

### 11.9 Confirmed unchanged
§1 (gate beta since 1.30, KEP stale), §2 (endpoint and 403 on `nodes/checkpoint`),
§4 (containerd `Unimplemented`), §5 (`KeepRunning` hardcoded, container stays Running
with 0 restarts), §7 (no restore verb in the kubelet server on any branch checked).

## Sources
1. `kubernetes/kubernetes@master` — `pkg/features/kube_features.go`, `pkg/kubelet/server/server.go`
2. `kubernetes/kubernetes@release-1.36` and `@master` — `staging/src/k8s.io/cri-api/.../v1/api.proto`
3. `kubernetes/enhancements@master` — `keps/sig-node/2008-forensic-container-checkpointing/{README.md,kep.yaml}`
4. `containerd/containerd@main` — `internal/cri/server/container_checkpoint.go`
5. `cri-o/cri-o@main` — `server/container_checkpoint.go`, `internal/oci/runtime_oci.go`
6. CRIU wiki — `criu.org/What_cannot_be_checkpointed`
7. kubernetes.io blog — 2022-12-05 forensic checkpointing alpha; 2023-03-10 forensic container analysis
8. kubernetes.io blog — 2026-01-21 "Announcing the Checkpoint/Restore Working Group"
9. The lab itself (§0) — all rung-1 measurements

All URLs retrieved 2026-09-13.

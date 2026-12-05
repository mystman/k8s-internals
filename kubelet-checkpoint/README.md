# The Kubelet Checkpoint API

Seven chapters on Kubernetes container checkpointing, where every runtime claim was
executed on a purpose-built cluster rather than recalled.

**Read the chapters:** <https://mystman.github.io/k8s-internals/kubelet-checkpoint/>

**The one idea:** a checkpoint captures *runtime* state — process memory, file
descriptors, child processes — where a backup captures *declared* state. Upstream
Kubernetes can create one through the kubelet and has **no restore verb**; the way back
is a userland path through an OCI image.

Chapter 00 is a no-code orientation; chapters 01–05 are measured; chapter 06 is
documentary — it tracks a moving target and carries a dated evidence trail instead of
measurements.

**Baseline:** Ubuntu 24.04.5 LTS aarch64 · kernel 6.8.0-139-generic · Kubernetes
**v1.36.4** · CRI-O **1.36.5** · CRIU **4.2.1** · runc 1.5.1 · crun 1.29.1 · cgroups v2
· built 2026-09-13

## Chapters

| # | Page | Headline finding |
|---|---|---|
| 00 | [Three Layers of State](00-orientation/index.html) | Orientation — declared vs volume vs runtime state, no code |
| 01 | [One POST, One Tar](01-the-api-call/index.html) | No gate needed since 1.30; first call 403s on `nodes/checkpoint`; archive is 28 members, `0600 root:root`, container never stops |
| 02 | [Only One Runtime](02-the-runtime-path/index.html) | **containerd returns `Unimplemented` in 34 lines** — kind and most clusters cannot serve this at all |
| 03 | [The Missing Verb](03-the-missing-verb/index.html) | Zero occurrences of `restore` in the kubelet server; restore works via OCI image; archive ≈ **1× RSS** |
| 04 | [What Comes Back](04-what-comes-back/index.html) | **Memory, open fd and child process all survive** (same PID); an established TCP connection **blocks the checkpoint entirely** |
| 05 | [The Archive Is Memory](05-the-archive-is-memory/index.html) | A Secret absent from logs and pod spec is recoverable from the archive with `strings` |
| 06 | [Where It Is Going](06-where-it-is-going/index.html) | KEP-2008 targeted stable at 1.33 and is still Beta at 1.36; the effort moved to pod-level work |

Those `.html` links open the pages if you have the repository checked out locally. On
GitHub they will show you markup — use the site link above instead.

## Reproducing the lab

The checkpoint path needs a Linux node with a CRI runtime implementing
`CheckpointContainer` and CRIU present. **containerd cannot serve it** (chapter 02), so
the runtime must be CRI-O.

```sh
# on a fresh Ubuntu 24.04 node with passwordless sudo, ~15 minutes
./lab/provision-node.sh
```

That script does what this set actually had to do, including the parts that are not
obvious:

- installs **CRI-O from the static bundle** — the `pkgs.k8s.io` addons repo for CRI-O
  returned HTTP 403 at time of writing;
- runs the bundle's installer under **bash** (it uses `source`, which fails under `sh`);
- **builds CRIU from source** — Ubuntu 24.04 arm64 has no `criu` package at all
  (`apt-cache policy criu` → `Candidate: (none)`), and the build needs `uuid-dev` and
  `libaio-dev` beyond the documented dependency list;
- sets `enable_criu_support = true` (**default false**);
- sets `default_runtime = "runc"` — the bundled **crun is built without checkpoint
  support** and answers `unknown command checkpoint`;
- clears `signature_policy` — CRI-O refuses container *restore* while a namespaced
  signature policy resolves;
- grants `create` on the `nodes/checkpoint` subresource, which nothing grants by default.

**Expect a delay after granting RBAC.** The kubelet caches authorization decisions, so
the call immediately after the ClusterRole is created still returns 403. That is not a
mistake in the grant.

The host side used here was QEMU with HVF on Apple silicon (4 vCPU, 6 GiB) booting an
Ubuntu cloud image; any Linux box or VM works.

## Running the demos

```sh
# on the node
bash demos/scripts/checkpoint-once.sh default counter app      # ch. 01
bash demos/scripts/survive-matrix.sh                           # ch. 04 — the headline table
bash demos/scripts/size-vs-rss.sh                              # ch. 03
bash demos/scripts/secret-in-archive.sh                        # ch. 05
bash demos/scripts/restore-once.sh <archive.tar> app restored  # ch. 03
```

The subject under test (`demos/subject/main.go`) is a single Go program holding four
kinds of runtime state behind four flags — an open descriptor, a child process, an
established TCP connection, and a string that exists only in memory — printing a counter
once a second so a round trip can be judged from the container log.

`demos/README.md` maps each script to its chapter, separates durable claims from
run-specific numbers, and lists the seven traps hit while building them.

## Corrections this set made to its own source material

[`research-note.md`](research-note.md) was written from source reading, then checked
against a running cluster. Four things needed correcting or sharpening:

1. **containerd does not implement the CRI checkpoint call.** A secondary source claimed
   container-level support "is already available". The file on `main` is a 34-line stub
   returning `Unimplemented`.
2. **The KEP's own milestone block is wrong about status.** It records stable at v1.33;
   the gate registry still has no GA entry at 1.36. Read the gate, not the KEP.
3. **An established TCP connection does not degrade the checkpoint — it prevents it.**
   The expectation going in was "some state will not come back". The measured behaviour
   is a hard refusal, with no archive written.
4. **Restore into a new pod resumes the process**, including child PIDs — but CRI-O
   replays the original container log, which made an early run of the survival matrix
   report "restarted" for every variant. The test had to be made stricter.

## Colour semantics (consistent across every diagram)

- **green** in dark mode, **blue** in light mode: runtime state (memory, descriptors, sockets, processes)
- **gold** or **ochre**: declared state (API objects, specs, configuration)
- **rust** or **red**: the archive on disk, and state that does not survive
- **azure** or **black**: structure

Evidence is labelled by rung: **rung 1** executed on the lab, **rung 2** read from the
source tree, **rung 3** official documentation, **rung 4** explicitly unverified.

## Related

- [`../controller-runtime-events`](../controller-runtime-events) — the other topic in
  this repository, on controller-runtime's informer/workqueue machinery. Same
  conventions, same stylesheet.

# Sources — Chapter 06 (mode B)

This chapter contains **no measurements**. Every claim is a file or a published post.
All retrieved **2026-09-13**.

| Claim on the page | Source | Verbatim |
|---|---|---|
| KEP-2008 is stage beta, latest milestone v1.30, targeted stable v1.33, last updated 2024-02-08 | `kubernetes/enhancements@master` · `keps/sig-node/2008-forensic-container-checkpointing/kep.yaml` | `stage: beta` / `latest-milestone: "v1.30"` / `stable: "v1.33"` / `last-updated: 2024-02-08` |
| `ContainerCheckpoint` has no GA entry | `kubernetes/kubernetes@master` · `pkg/features/kube_features.go` | two entries only: `1.25` Alpha default false, `1.30` Beta default true |
| containerd does not implement `CheckpointContainer` | `containerd/containerd@main` · `internal/cri/server/container_checkpoint.go` | `return nil, status.Errorf(codes.Unimplemented, "method CheckpointContainer not implemented")` — 34-line file |
| CRI-O does implement it | `cri-o/cri-o@main` · `server/container_checkpoint.go` | gated on `s.config.CheckpointContainerEnabled()` |
| WG announced 2026-01-21, four named authors, six use cases | kubernetes.io blog, *Announcing the Checkpoint/Restore Working Group* | authors Radostin Stoyanov, Viktória Spišaková, Adrian Reber, Peter Hunt |
| KEP-5823 created 2026-01-21, stage alpha, alpha target v1.37 | `kubernetes/enhancements@master` · `keps/sig-node/5823-pod-level-checkpoint-restore/kep.yaml` | `title: Pod-level Checkpoint/Restore` / `creation-date: 2026-01-21` / `stage: alpha` / `alpha: "v1.37"` |
| `CheckpointPod` / `RestorePod` exist on master but not release-1.36 | `cri-api` `api.proto` on both branches | `grep -c "rpc RestorePod("` → `1` on master, `0` on release-1.36 |
| The pod-level freeze/resume contract | same proto, comment on `CheckpointPod` | "must pause every selected container before capturing any of them … This produces one consistent pod-wide cut while ensuring the runtime never returns a frozen pod." |
| Restored containers must not have executed | same proto, comment on `RestorePod` | "every returned container must be in the CREATED state and must not have executed the restored process" |
| Pre-dump / iterative migration is a CRIU feature | criu.org/Iterative_migration | — |
| Page server is a CRIU feature | criu.org/Page_server | — |
| TCP connection repair is a CRIU feature | criu.org/TCP_connection | — |
| Dirty tracking off on the lab kernel | lab, `criu check --all` | `Warn (criu/cr-check.c:824): Dirty tracking is OFF. Memory snapshot will not work.` |

## What I could not verify

- **KEP-5823's behaviour.** Not in any release; nothing was executed. Its proto comments
  describe intent.
- **containerd's roadmap.** The current file content is verifiable; plans are not. No
  claim is made about whether or when the stub will be replaced.
- **Any vendor's live-migration product.** None examined. §05 lists CRIU mechanisms from
  CRIU's own documentation and shows they are unreachable through the CRI request; it
  does not describe how any product uses them.
- **Whether dirty tracking is off on other kernels.** The warning is from this lab's
  kernel (6.8.0-139-generic, aarch64) only.
- **Working group activity since the announcement.** Only the announcement post was read.

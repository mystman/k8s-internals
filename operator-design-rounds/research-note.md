# Research note — operator design rounds

**Started:** 2026-09-19 (stage 0, sitting 0.2) · **Completed:** 2026-09-20 (sitting 0.4)
**Status:** stage 0 complete. §0 covers all three lab tiers. §1 is the claims body, every
locator re-opened in this toolchain on 2026-09-20. §2 carries the eight open questions
inherited from the planning brief. §5 is the running corrections log, which every
chapter appends to.

**Method, in one paragraph.** Every row and every claim in this file was executed or read
on this machine, on the date printed beside it. Versions are pinned and recorded rather
than described, because the value of the two existing sets is that a reader can reproduce
the number. Claims carry an evidence rung — **1** ran it · **2** read the source · **3**
official docs · **4** could not verify — and rung 4 is used rather than avoided. Where
something is expected but not yet run, it says so.

---

## 0. Baseline

### 0.1 Host and laptop toolchain — verified 2026-09-19, re-checked 2026-09-20

| Component | Version | How obtained |
|---|---|---|
| Host | macOS 27.0 (Darwin 27.0.0), Apple M2 Pro, 32 GiB | `sw_vers`, `sysctl hw.memsize` |
| Go | go1.27.1 darwin/arm64 | `go version` |
| kubectl | v1.37.0 (kustomize v5.8.1) | `kubectl version --client` |
| kubebuilder | v4.16.0 | `kubebuilder version` |
| kind | v0.33.0 | `kind version` |
| podman | 6.1.2, machine `podman-machine-default` applehv, 6 CPU / 8 GiB / 100 GiB | `podman machine list` |
| QEMU | 11.1.1 | `qemu-system-aarch64 --version` |
| setup-envtest | v0.25.1 | `setup-envtest version` |
| envtest assets | 1.37.0-darwin-arm64 (etcd, kube-apiserver, kubectl) | `setup-envtest use 1.37.0 -p path` |
| controller-runtime | **v0.25.0** | `kube-checkpointer/go.mod`, scaffolded by kubebuilder v4.16.0 |
| `k8s.io/*` libraries | v0.37.0 (`api`, `apimachinery`, `apiserver`, `apiextensions-apiserver`, `client-go`, `component-base`) | same `go.mod` |
| operator module | `github.com/mystman/kube-checkpointer`, `go 1.26.0` | its own repository, not this one |

**One correction to an earlier draft of this table.** It recorded controller-runtime as
**v0.25.1**, "pinned for this set; not yet in a `go.mod`". There is a `go.mod` now, and
kubebuilder v4.16.0 scaffolded it against **v0.25.0** — one patch behind the release the
brief found on 2026-09-16. This matters for §1 because every controller-runtime locator
below has to be read in the version the operator actually compiles against.

Checked, so the question does not come back: the five files §1.1 cites are
**byte-identical between v0.25.0 and v0.25.1**, except `priorityqueue.go`, which diverges
only below line 539 in a lock-hygiene fix (`cloneItems`). Every line number in §1.1 is
therefore correct for both. *(rung 1 — `diff` across both module-cache trees.)*

Latest upstream releases, re-checked 2026-09-20 via the GitHub releases API: Kubernetes
**v1.37.0** (2026-08-26), controller-runtime **v0.25.1** (2026-09-14), kubebuilder
**v4.16.0** (2026-09-10), Operator SDK **v1.42.3** (2026-06-26), operator-controller
**v1.11.0** (2026-07-23), kind **v0.33.0** (2026-08-26). Nothing moved in the four days
since the brief. *(rung 1.)*

### 0.2 The kind tier — created 2026-09-19, confirmed running 2026-09-20

| | |
|---|---|
| cluster | `operator-rounds`, context `kind-operator-rounds` |
| node image | `kindest/node:v1.37.0@sha256:a1ed56cfb0e7b93589bdf97c8cd566405a265939e3620fc4f5de89adff580ae5` |
| server | v1.37.0 |
| node OS | Debian GNU/Linux 13 (trixie) |
| runtime | containerd |
| provider | podman (`KIND_EXPERIMENTAL_PROVIDER=podman`) |

Built by `lab/kind-cluster.sh`. Pinned by digest, not by tag, deliberately. The digest in
the script and the digest podman reports for the running container match exactly, which
is the only check that makes the pin worth anything. *(rung 1.)*

A second kind cluster, `apimachinery` at v1.32.2, exists on this machine and is stopped.
It belongs to earlier work. It is the thing that makes a real cluster look absent when
`kind get clusters` output is truncated.

### 0.3 The CRI-O + CRIU node — built 2026-09-19, gate re-run 2026-09-20

A fresh VM, separate from the `kubelet-checkpoint` set's published one. Built by
`lab/create-node-vm.sh` then `lab/provision-node.sh`. Every row below was read off the
running node, not from the script.

| Component | Version | How obtained |
|---|---|---|
| Host | macOS 27.0, Apple M2 Pro, QEMU 11.1.1 `-machine virt,accel=hvf` | 4 vCPU / 6 GiB / 40 GiB |
| Guest | Ubuntu **24.04.5 LTS** aarch64, cloud image serial **20260911** | `sha256 7b68…81db`, HTTP 200 on 2026-09-19 |
| Kernel | **6.8.0-139-generic** | distro |
| Kubernetes | **v1.37.0** | `pkgs.k8s.io` core:/stable:/v1.37, `kubeadm init` |
| CRI-O | **1.37.0**, GitCommit `c2aaa4071694be6d6a70a581d8e10c6e2e5ea05a` | static bundle, `storage.googleapis.com/cri-o/artifacts`; node reports `cri-o://1.37.0` |
| CRIU | **4.2.1** | **built from source** — no arm64 package exists |
| runc | 1.5.1 | shipped in the CRI-O bundle, `/usr/libexec/crio/runc`; the default runtime here |
| crun | 1.29.1 | shipped in the same bundle; **not** used — no checkpoint support |
| cgroups | v2 (`cgroup2fs`) | distro default |
| CNI | flannel (latest release at build time) | `kube-flannel.yml` |
| `ContainerCheckpoint` | `stage="BETA"`, enabled | kubelet `/metrics`: `kubernetes_feature_enabled{name="ContainerCheckpoint",stage="BETA"} 1` |
| node name | `opnode`, single node, control-plane | `kubectl get nodes -o wide` |
| ssh / apiserver | `localhost:2322` / `localhost:16543` | **not 2222 / 16443** — those are the published VM |

`criu check` → `Looks good.`
`criu check --all` → `Warn (criu/cr-check.c:1179): CRIU built without CONFIG_COMPAT -
can't C/R compatible tasks` / `Looks good but some kernel features are missing`.

**The stage-0 gate passed, twice.** A manual
`POST /checkpoint/default/counter/app` with the node's `apiserver-kubelet-client`
credentials returned HTTP 200 — 107 ms on 2026-09-19, 99 ms on the 2026-09-20 re-run:

```
{"items":["/var/lib/kubelet/checkpoints/checkpoint-counter_default-app-2026-09-20T00:08:22Z.tar"]}
```

Mode `600`, `root:root`, 21 CRIU image files, seven non-CRIU members, and the pod stayed
`Running` with 0 restarts. Evidence: `demos/output/stage-00-checkpoint-gate.txt`, command
in the sibling `.cmd`. *(rung 1.)*

**One number in there is not durable.** The archive was 246,784 bytes on 2026-09-19 and
369,664 bytes on 2026-09-20, same pod and same container — the busybox counter had simply
been running longer when the second dump was taken. The member list and the image-file
count did not move. No chapter in this set should quote an archive size as a constant.

**The expected 403 did not appear, on either run.** Trap 7 predicts a 403 on the first
call because the kubelet caches authorization decisions. Both runs returned 200 on
attempt 1, because the RBAC had been in place for minutes or hours rather than seconds.
The 403 is an artefact of calling immediately after the grant, not an invariant of the
first call. `lab/checkpoint-gate.sh` keeps its retry loop anyway: it costs nothing when
the trap does not fire, and an hour when it does.

**CRI-O v1.37.0 was four days old on 2026-09-19.** If runtime behaviour differs from what
the `kubelet-checkpoint` set measured on CRI-O 1.36.5, suspect the CRI-O bump before
suspecting the operator, and re-run with `CRIO_VERSION=v1.36.5` (also HTTP 200 on the
same date).

**The published VM was not touched.** `~/k8s-checkpoint-lab/disk.qcow2` still carries its
2026-09-16 mtime, which predates this stage. *(rung 1 — `ls -la`.)*

### 0.4 The controller as caller — measured 2026-09-19

The gate above authenticated with the node's certificate. The stage-0 exit criterion asks
for something stricter: the archive must be written **with the controller as the caller**.

The controller runs as uid 65532 with a read-only root filesystem and no host mounts, so
the only credential in its container is the projected service account token. The receipt
is a negative control — drop `nodes/checkpoint` from its ClusterRole, wait out the
kubelet's authorized-decision cache, and read the identity in the refusal:

```
kubelet returned 403 Forbidden: Forbidden (user=system:serviceaccount:kube-checkpointer-system:kube-checkpointer-controller-manager, verb=create, resource=nodes, subresource(s)=[checkpoint])
```

Restore the grant and the same object converges with no edit to it. Evidence:
`demos/output/stage-00-caller-identity.txt` and `demos/output/stage-00-roundtrip.txt`.
*(rung 1.)*

The reconcile line the exit criterion asks to be quoted:

```
2026-09-19T23:31:47Z	INFO	checkpoint taken	{"controller": "checkpoint", "controllerGroup": "checkpoint.mystman.com", "controllerKind": "Checkpoint", "Checkpoint": {"name":"roundtrip","namespace":"default"}, "namespace": "default", "name": "roundtrip", "reconcileID": "8cf0c732-bc0e-4a5a-bc79-8d8321cddf3f", "pod": "default/counter", "container": "app", "node": "opnode", "archivePath": "/var/lib/kubelet/checkpoints/checkpoint-counter_default-app-2026-09-19T23:31:47Z.tar"}
```

**Two measured kubelet TTLs worth carrying forward**, because they set the waiting time
for every RBAC experiment in this set: `cacheAuthorizedTTL` **5m0s**,
`cacheUnauthorizedTTL` **30s**. Trap 7 is the second of those. The first is its mirror,
and the more dangerous one: for up to five minutes after a grant is *removed*, calls keep
succeeding. An earlier attempt at the negative control created the `Checkpoint`
immediately after the RBAC edit, got an archive, and looked like the grant did not
matter. *(rung 1 — kubelet `/configz`.)*

### 0.5 The envtest `/metrics` question — answered 2026-09-19, reproduced 2026-09-20

**The question, set by the execution plan's §5.1, task 0.C:** does envtest's API server expose `/metrics` with
the `apiserver_cache_list_*` counters to the test client? It decides how much of chapter
03 needs a cluster, and the plan is emphatic that it gets answered at stage 0 rather than
at stage 3.

**The answer is two answers, and the second one is the interesting one.**

**1. `/metrics` is reachable from the test client, with no extra configuration.** A
`rest.Config` straight out of `envtest.Environment.Start()` scrapes ~2.3 MB over 278
metric families. There is no authorization wrinkle. The concern going in — that envtest's
authentication path differs from a normal cluster's — does not bite. *(rung 1.)*

**2. `apiserver_cache_list_*` is not there — and it is not there on a real cluster
either.** Zero matching lines on envtest, and zero on the kind v1.37.0 cluster in §0.2.
It is **hidden at 1.37, not missing from envtest**:

- `k8s.io/apiserver@v0.37.0` `pkg/storage/cacher/metrics/metrics.go:79,89,99` — the three
  `cache_list_*` counter names, each carrying `StabilityLevel: compbasemetrics.ALPHA`
  (`:81,:91,:101`) **and** `DeprecatedVersion: "1.37.0"` (`:82,:92,:102`). *(rung 2.)*
- `k8s.io/component-base@v0.37.0` `metrics/registry.go:74` —
  `deprecationPeriodMinorVersions` returns **0** for ALPHA. So `shouldHide` at
  `registry.go:47` computes `hiddenMinor = 37 + 0 = 37` (`:48`), which is neither less
  than (`:57`) nor greater than (`:59`) the current minor, and falls through to the
  default, which returns true. **An ALPHA metric is hidden in the same minor release it is
  deprecated in.** There is no grace window; a BETA or STABLE metric would have had one.
  *(rung 2.)*
- Proof it is hidden rather than deleted: starting envtest with
  `--show-hidden-metrics-for-version=1.36` brings all three back, with
  `(Deprecated since 1.37.0)` prefixed to every `# HELP` line, carrying the values the old
  family would have carried — `apiserver_cache_list_total{…resource="configmaps"} 3` for
  three `RV=0` lists. *(rung 1.)*

**The replacement is `apiserver_storage_list_*`**, at `k8s.io/apiserver@v0.37.0`
`pkg/storage/metrics/metrics.go:35` (`_total`), `:43` (`_fetched_objects_total`), `:51`
(`_evaluated_objects_total`), `:59` (`_returned_objects_total`). The old watch-cache-only
families are folded into one family carrying a `storage` label:

```
# HELP apiserver_storage_list_total [ALPHA] Number of LIST requests served from storage
apiserver_storage_list_total{group="",index="",resource="configmaps",storage="watchcache"} 3
apiserver_storage_list_total{group="",index="",resource="apiServerIPInfo",storage="etcd"} 1
```

Labels are `{group, resource, storage, index}`, with `storage` ∈ `{etcd, watchcache}`.
Note `index` — on the kind cluster it carries values such as `f:spec.nodeName`, naming a
field-index-served list, which is directly what chapter 03 wants to see.
`RecordListCacheMetrics` (`cacher/metrics/metrics.go:313`) still increments the old
counters and also calls `RecordStorageListMetrics` with `StorageBackendWatchCache`, so
the two families agree and the hidden one can be used to cross-check the visible one.

**What this decides. Chapter 03 runs entirely on the laptop, on envtest.** The
measurement it needs is served; only the metric name changed, and the change is a
property of Kubernetes 1.37 rather than of envtest, so moving to a cluster would buy
nothing. Chapter 03 should:

- measure with `apiserver_storage_list_total{storage="watchcache"}` and the matching
  `_fetched_objects_total` / `_returned_objects_total`;
- quote the `# HELP` line beside every value — the habit was already the plan, and the
  thing it guarded against has now happened once;
- keep the wire-bytes corroboration, which depends on no metric at all;
- LIST with `resourceVersion="0"`, or the request goes to etcd and every watch-cache
  counter stays flat, which looks exactly like a missing metric.

Evidence: `demos/output/stage-00-envtest-metrics.txt`, command in the sibling `.cmd`,
probe source in `demos/scripts/envtest-metrics-probe/`.

---

## 1. Claims, with locators

**How these were established.** Each locator below was re-opened on **2026-09-20** in the
toolchain §0.1 pins, not copied from the planning brief. Go source was read in the local
module cache (`$(go env GOMODCACHE)`) at the exact versions the operator compiles
against, so the line numbers refer to code that is on this disk. Documentation was
fetched from the upstream repository on 2026-09-20 and cited by file and line in that
repository rather than by rendered-page heading, because headings move and line numbers
can at least be checked. Feature-gate state was read twice — once from source, once from
`kubernetes_feature_enabled` on the live kind v1.37.0 server — because a gate's declared
default and a cluster's effective state are different facts.

Locator drift is a named trap for this kind of note. §1.10 records what moved.

### 1.1 controller-runtime v0.25.0 — the cache, the manager, the queue

All paths relative to `$(go env GOMODCACHE)/sigs.k8s.io/controller-runtime@v0.25.0/`.
*(rung 2 throughout.)*

- **`pkg/cache/cache.go:205–291` — `type ByObject struct`.** Six fields, and they are the
  entire vocabulary of cache scoping: `Namespaces map[string]Config`, `Label
  labels.Selector`, `Field fields.Selector`, `Transform toolscache.TransformFunc`,
  `UnsafeDisableDeepCopy *bool`, `EnableWatchBookmarks *bool` ("Defaults to true"), and
  `SyncPeriod *time.Duration` ("Defaults to 10 hours if unset. there will a 10 percent
  jitter between the SyncPeriod of all controllers"). Chapter 03 is built on this struct.
  The doc comment also states the defaulting precedence — `ByObject`, then
  `DefaultNamespaces[namespace]`, then `Default*` — and that `Namespaces` "must be unset
  for cluster-scoped objects".

- **`pkg/manager/internal.go:54–57` — the four leader-election numbers.**
  `defaultLeaseDuration = 15 * time.Second`, `defaultRenewDeadline = 10 * time.Second`,
  `defaultRetryPeriod = 2 * time.Second`, `defaultGracefulShutdownPeriod = 30 *
  time.Second`. These four *are* the RTO answer chapter 07 has to defend.

- **`pkg/controller/controller.go` — the defaults nobody sets.** The doc comments are at
  `:48–68` (`MaxConcurrentReconciles`, "Defaults to 1"), `:70–72` (`CacheSyncTimeout`,
  "Defaults to 2 minutes if not set"), `:74–77` (`RecoverPanic`, defaults true),
  `:79–81` (`NeedLeaderElection`, "Defaults to true"), `:110–115` (`UsePriorityQueue` —
  **"Note: This flag is enabled by default."**), `:117–131` (`EnableWarmup`, "Defaults to
  false", "currently in beta", starts sources before leadership is won so "caches will be
  prepopulated before the controller transitions to be leader"), and `:133–135`
  (`ReconciliationTimeout`, "By default, there is no timeout").

  Worth preferring over the comments: the same file *applies* those defaults at `:263–264`
  (`MaxConcurrentReconciles = 1`), `:267–268` (`CacheSyncTimeout = 2 * time.Minute`), and
  `:272`/`:281` (`ptr.Deref(options.UsePriorityQueue, true)`). A doc comment is a claim
  about the code; those three lines are the code. Cite the code.

- **`pkg/handler/eventhandler.go:178` — `const LowPriority = -100`.** It is assigned in
  four places, and which four is the design-relevant part. `TypedFuncs.Create` assigns it
  at `:137` when `e.IsInInitialList`; `TypedFuncs.Update` assigns it at `:164` when
  `ObjectOld.GetResourceVersion() == ObjectNew.GetResourceVersion()`, which is what a
  resync looks like. `addToQueueCreate` (`:227`) and `addToQueueUpdate` (`:243`) repeat
  the same two conditions for the `reconcile.Request` path. So: everything from the
  initial list-watch, and everything from a resync, is enqueued behind live changes.

- **`pkg/controller/priorityqueue/priorityqueue.go:44–54` — what the queue guarantees.**
  The queue "internally de-duplicates all items that are added to it. It will use the max
  of the passed priorities and the min of possible durations." And, added in the same
  comment: "When an item that is already enqueued at a lower priority is re-enqueued with
  a higher priority, it will be placed at the end among items of the new priority, in
  order to preserve FIFO semantics within each priority level."

- **`designs/use-selectors-at-cache.md`** — the design document behind `ByObject`. Present
  in the module at this version, alongside `designs/priorityqueue.md` and
  `designs/warmreplicas.md`, which are the design documents behind the two previous
  bullets.

### 1.2 client-go v0.37.0 — the default rate limiter

`$(go env GOMODCACHE)/k8s.io/client-go@v0.37.0/util/workqueue/default_rate_limiters.go:48–56`
— `DefaultTypedControllerRateLimiter` is `NewTypedMaxOfRateLimiter(` a per-item
exponential limiter at `5*time.Millisecond` base and `1000*time.Second` ceiling, `,` a
`TypedBucketRateLimiter` wrapping `rate.NewLimiter(rate.Limit(10), 100)` `)`. Per-item
exponential with a 1000 s (16m40s) ceiling; overall token bucket at 10 qps, burst 100.
The inline comment on the bucket says it plainly: "10 qps, 100 bucket size. This is only
for retry speed and its only the overall factor (not per item)". *(rung 2.)*

### 1.3 Feature gates at 1.37 — source and live server

Constants and versioned specs read in two places. The **constants** for the
apiserver-owned gates live in `k8s.io/apiserver@v0.37.0/pkg/features/kube_features.go`;
the **versioned specs** that set their defaults live in `kubernetes/kubernetes`
`release-1.37` `pkg/features/kube_features.go`, where they are referenced as
`genericfeatures.*`. The brief located them only in the second file, which is half the
story and the half that does not say what the gate means.

| Gate | Trajectory, from the versioned spec | Live on kind v1.37.0 | Why it matters here |
|---|---|---|---|
| `MutatingAdmissionPolicy` | alpha 1.32 → beta 1.34 → **GA 1.36** (k/k `:2428`) | `stage=""` **1** | CEL mutation without a webhook. Chapter 05's comparison. |
| `DeclarativeValidation` | beta 1.33 → **GA + LockToDefault 1.36** (`:2385`, comment "remove in 1.39") | `stage=""` **1** | built-in types only — see §2.4 |
| `DeclarativeValidationBeta` | **beta-true 1.36** (`:2390`) | `stage="BETA"` **1** | *not in the brief's table.* The escape hatch that turns newly-enforced declarative rules back off. |
| `DeclarativeValidationTakeover` | beta 1.33 → Deprecated 1.36 → Deprecated + LockToDefault 1.37 (`:2394`) | `stage="DEPRECATED"` **0** | a dead switch, and now locked dead |
| `StorageVersionMigrator` | alpha 1.30 → beta 1.35 → **GA 1.37** (`:2205`) | `stage=""` **1** | chapter 06's headline mechanism. Brand new. |
| `WatchList` | alpha 1.27 → beta-true 1.32 → **beta-false 1.33** → beta-true 1.34 (`:2495`) | `stage="BETA"` **1** | note the reversal; the code comment gives the reason — "switch this back to false because the json and proto streaming encoders appear to work better" |
| `SizeBasedListCostEstimate` | beta 1.34, default true (`:2454`) | `stage="BETA"` **1** | APF costs LISTs by object size |
| `ListFromCacheSnapshot` | alpha 1.33 → beta 1.34 (`:2418`) | `stage="BETA"` **1** | paginated LIST from watch cache |
| `ShardedListAndWatch` | alpha 1.36, default false (`:2450`) | `stage="ALPHA"` **0** | KEP-5866, confirmed in the constant's own comment at apiserver `:220`: "shard selector parameter on List/Watch requests… based on hash ranges of metadata fields (e.g. UID)" |

*(rung 2 for the trajectories; rung 1 for the live column —
`kubectl get --raw /metrics | grep kubernetes_feature_enabled`.)* An empty `stage` label
is how a GA gate reports itself.

**The CRD-owned gates are a separate registry**, in
`k8s.io/apiextensions-apiserver@v0.37.0/pkg/features/kube_features.go`. The brief says
the only gate there is `CRDObservedGenerationTracking`. **At v0.37.0 there are three:**

| Gate | Declared | Versioned spec | Live on kind v1.37.0 |
|---|---|---|---|
| `CRDObservedGenerationTracking` | `:40` | beta-false 1.35 → **beta-true 1.36** | `stage="BETA"` **1** |
| `CRDValidationRatcheting` | `:46` | alpha 1.28 → beta 1.30 → **GA + LockToDefault 1.33** | `stage=""` **1** |
| `CustomResourceFieldSelectors` | `:52` | alpha 1.30 → beta 1.31 → **GA + LockToDefault 1.32** | `stage=""` **1** |

That third row also corrects the brief's claim that `CustomResourceFieldSelectors` "no
longer appears in any gate registry". It does — locked to its default at 1.32, which is
what a GA gate looks like in the three releases before it is deleted. The CRD docs' "this
feature gate is enabled by default since Kubernetes v1.31" refers to the beta step, which
is a different statement. *(rung 2 + rung 1.)*

`ValidatingAdmissionPolicy` is **stable since v1.30** —
`kubernetes/website` `content/en/docs/reference/access-authn-authz/validating-admission-policy.md:12`,
`{{< feature-state state="stable" for_k8s_version="v1.30" >}}`. *(rung 3.)*

### 1.4 API conventions — the spec/status contract

`kubernetes/community` `contributors/devel/sig-architecture/api-conventions.md`, retrieved
2026-09-20. *(rung 3 throughout.)*

- **`:322`** — "The PUT and POST verbs on objects MUST ignore the `status` values, to
  avoid accidentally overwriting the `status` in read-modify-write scenarios."
- **`:312`** — level-based, stated as a rule: "the system's behavior is *level-based*
  rather than *edge-based*". Restated at **`:486`**: "The system is level-based rather
  than edge-triggered".
- **`:440–465`** — the full `metav1.Condition` field list: `Type`, `Status`,
  `ObservedGeneration`, `LastTransitionTime`, `Reason`, `Message`. Five of the six carry
  `+required`; only `ObservedGeneration` is `+optional`. **`:470`** adds, outside the
  code block, "Use of the `Reason` field is required." The array markers
  `+listType=map` / `+listMapKey=type` / `+patchStrategy=merge` / `+patchMergeKey=type`
  are at **`:429–433`**.
- **`:393`** — polarity, which kills the common interview answer "just look at Ready":
  "Without further knowledge of the conditions, it is not possible to compute a generic
  summary of the conditions on a resource."
- **`:404–405`** — naming: a condition type "should describe the current observed state
  of the resource, rather than describing the current state transitions. This typically
  means that the name should be an adjective ("Ready", "OutOfDisk")".
- **`:379`** — "Controllers should apply their conditions to a resource the first time
  they visit the resource, even if the `status` is Unknown."

### 1.5 CRD reference docs

`kubernetes/website`
`content/en/docs/tasks/extend-kubernetes/custom-resources/custom-resource-definitions.md`,
retrieved 2026-09-20. *(rung 3.)*

- **`:1765–1777`, status subresource semantics**, verbatim: "`PUT` requests to the
  `/status` subresource take a custom resource object and ignore changes to anything
  except the status stanza." / "`PUT` requests to the `/status` subresource only validate
  the status stanza of the custom resource." / "`PUT`/`POST`/`PATCH` requests to the
  custom resource ignore changes to the status stanza." / "The `.metadata.generation`
  value is incremented for all changes, except for changes to `.metadata` or `.status`."
  That last line is the whole of chapter 02's mechanism.
- **`:565–568`, finalizers:** "The first delete request on an object with finalizers sets
  a value for the `metadata.deletionTimestamp` field but does not delete it. Once this
  value is set, entries in the `finalizers` list can only be removed. While any finalizers
  remain it is also impossible to force the deletion of an object."
- **`:1268`, "Resource use by validation functions"** — the CEL cost budget, with a worked
  rejected rule at **`:1310`** and the `maxItems` / `maxLength` fix beneath it. The error
  string printed there does not match what a server emits; see §2.1.
- **`:1685–1692`, "Selectable fields for custom resources"** — `spec.versions[*].selectableFields`,
  with the gate note discussed in §1.3.

### 1.6 CRD versioning docs

Same repository, `.../custom-resource-definition-versioning.md`, retrieved 2026-09-20.
*(rung 3, except where marked.)*

- **`:1027–1029`** — "If the storage version changes, existing objects are never converted
  automatically. However, newly-created or updated objects are written at the new storage
  version. It is possible for an object to have been written at a version that is no
  longer served."
- **`:1073`** — the API server "records each version which has ever been marked as the
  storage version in the status field `storedVersions`".
- **`:1077` §"Upgrade existing objects to a new stored version"** gives two routes: a
  `StorageVersionMigration` (**`:1097`**, `apiVersion: storagemigration.k8s.io/v1`), or
  list-and-rewrite followed by patching `status.storedVersions` by hand (**`:1123`**).
  Both are directly measurable.
- **`:360`** — the constraint that makes this a design problem rather than a chore: an
  older version "cannot be dropped from a CustomResourceDefinition manifest until existing
  stored data has been migrated… and the old version is removed from the
  `status.storedVersions`".
- **The served group-version is `storagemigration.k8s.io/v1`** on the kind v1.37.0
  cluster: `kubectl api-resources --api-group=storagemigration.k8s.io` returns
  `storageversionmigrations` / `StorageVersionMigration`, cluster-scoped. This closes the
  brief's §2.4.7 doubt. *(rung 1.)*

### 1.7 Kubebuilder — the book, and envtest's stated limits

`kubernetes-sigs/kubebuilder` `docs/book/src/`, retrieved 2026-09-20. *(rung 3.)*

`reference/envtest.md`, verbatim — these four sentences are chapter 08's subject:

> "…setting up and starting an instance of etcd and the Kubernetes API server, without
> kubelet, controller-manager or other components." (`:4`)
>
> "Unless you are using an existing cluster, keep in mind that no built-in controllers run
> in the test context… One common example is garbage collection; because no controllers
> monitor built-in resources, Kubernetes does not delete objects, even if you set up an
> `OwnerReference`." (`:187`)
>
> "EnvTest does not support namespace deletion. Deleting a namespace seems to succeed, but
> Kubernetes just puts the namespace in a Terminating state, and never actually reclaims
> it. Trying to recreate the namespace fails. This causes your reconciler to continue
> reconciling any objects left behind, unless you delete them." (`:205`)

`reference/good-practices.md` — argued rather than measured, and labelled as such
wherever this set quotes it: reconciliation must be idempotent (`:9`); one controller per
Kind, for error isolation and to avoid cross-CR synchronisation (`:38–44`); adopt status
conditions (`:48`); and Kubernetes logging conventions, which **differ from Go's own**
(`:72–100`) — capitalised, no full stop, name the object type.

### 1.8 Operator SDK — the capability model

`sdk.operatorframework.io/docs/overview/operator-capabilities/`, source at
`operator-framework/operator-sdk` `website/content/en/docs/overview/operator-capabilities.md`.
Five levels: **1** Basic Install (`:28`) · **2** Seamless Upgrades (`:71`) · **3** Full
Lifecycle (`:103`) · **4** Deep Insights (`:145`) · **5** Auto Pilot (`:190`). *(rung 3.)*

**Its last commit was almost two years ago.** The most recent commit touching that
file is dated **2024-10-30**, message `fixing doc links so ci passes (#6850)` — a link
repair, so the prose itself is older still. Carried into §2.6 as an open question rather
than used as a current framing. *(rung 1 — GitHub commits API, 2026-09-20.)*

### 1.9 Interview-format sources — the weakest material in the set

There is no primary source for "what an interviewer wants". Every claim in this area is
**rung 3 at best and often rung 4**, and the pages must say so rather than borrowing the
confidence of the sections above.

What the 2026 guides converge on: 45–60 minutes; requirements → estimation → API →
high-level design → deep dive → evaluation; process weighted above architecture; and two
recent additions to the senior bar — explicit cost reasoning, and volunteering failure
modes unprompted. Operator-specific design prompts are thin in the published material;
what exists is closer to "name five controllers you would install" than to a design
round. **That is a gap in the literature, not a finding of this set.** *(rung 4.)*

### 1.10 Locator drift found on re-reading

Six of the brief's locators had moved or were imprecise. None of the underlying claims
was wrong; the pointers were.

| Brief said | Actually, 2026-09-20 | Consequence |
|---|---|---|
| `pkg/cache/cache.go:205–266` for `ByObject` | `:205–291` | the brief's range stops inside the struct, before `SyncPeriod` — the field chapter 03 most needs |
| `staging/src/k8s.io/client-go/util/workqueue/default_rate_limiters.go` | no `staging/src/` prefix in the published module | the path only resolves in a `kubernetes/kubernetes` checkout, not in the module cache a reader has |
| `types.go` markers at `~358` and `~387` | `:359` and `:388` | one line each; the brief hedged with `~`, correctly |
| apiextensions gates: "the only gate in that file" | three gates | see §1.3 |
| `CustomResourceFieldSelectors` "no longer appears in any gate registry" | present, GA + LockToDefault at 1.32 | see §1.3 |
| api-conventions condition schema "lines 437–476" | Go block `:440–465`, the `Reason` sentence at `:470` | the brief's range spans a code block and prose as though they were one |

Two gates the brief's table omits and which this set will meet: `DeclarativeValidationBeta`
(beta-true 1.36) and `ManifestBasedAdmissionControlConfig` (alpha 1.36 → **beta-true
1.37**, k/k `:2423`), the second of which changes how admission configuration is supplied
and is chapter 05's problem.

---

## 2. Open questions — the flag list

Eight items the planning brief marked stale, contradicted or suspicious. **None may be
published as a correction until it has been re-verified on this lab**; the point of the
list is that a plausible-sounding correction is still a guess. Each carries what was
re-checked on 2026-09-20 and what is still open. Chapters close them; §5 records the
closures.

### 2.1 The CRD docs quote a CEL error the server does not emit — **open**

Docs, `custom-resource-definitions.md:1310`, unchanged on 2026-09-20:

```
CEL rule exceeded budget by more than 100x (try simplifying the rule, or adding maxItems,
maxProperties, and maxLength where arrays, maps, and strings are used)
```

A live v1.32.2 server emitted different wording — "estimated rule cost exceeds budget by
factor of more than 100x… where arrays, maps, and strings are **declared**" — plus a
second error about the rule contributing to the schema total, plus a third about the
total itself. One documented error, three emitted.

**Re-verified:** the docs string is still there, word for word. **Still open:** what a
**1.37** server emits. The 2026-09-16 measurement was taken on 1.32.2 and this set runs
on 1.37.0. **Closes at chapter 01**, which needs the exact string anyway.

### 2.2 `CRDObservedGenerationTracking` is about the CRD object, not your CRs — **half closed**

**Re-verified at rung 2, on this disk.** In
`k8s.io/apiextensions-apiserver@v0.37.0/pkg/apis/apiextensions/v1/types.go` the
`+featureGate=CRDObservedGenerationTracking` marker sits at `:359`, on
`CustomResourceDefinitionCondition.ObservedGeneration`, and at `:388`, on
`CustomResourceDefinitionStatus.ObservedGeneration`. Both structs are the
CustomResourceDefinition's own status. Neither is anywhere near a custom resource's
schema. The gate is live on the kind cluster (`stage="BETA"` 1).

It is an easy thing for a write-up to read as "the API server now maintains
`observedGeneration` for your CRs", which would be wrong and would change chapter 02's
design advice outright.

**Still open, and it is the half that matters:** whether anything populates
`status.observedGeneration` on a *custom resource* with a status subresource, with no
controller running. Source reading strongly suggests not; only an experiment settles it.
**Closes at chapter 02**, on envtest, in about ten lines.

### 2.3 That gate's KEP link points at a different feature — **closed, rung 2/3**

The gate comment at
`k8s.io/apiextensions-apiserver@v0.37.0/pkg/features/kube_features.go:37` reads
`// kep: https://kep.k8s.io/4192`. Three checks on 2026-09-20:

- the only KEP-4192 directory in `kubernetes/enhancements/keps/sig-api-machinery/` is
  `4192-svm-in-tree` — storage version migration;
- `https://kep.k8s.io/4192` redirects to `kubernetes/enhancements` issue **4192**, titled
  **"Move Storage Version Migrator in-tree"**, opened 2023-09-07, still open;
- no KEP directory for CRD observed-generation tracking carries that number.

So the comment on a CRD-status feature links a storage-version-migration KEP. **Worth one
paragraph and the locator above, and nothing more** — it is a stray comment, not a
behaviour. Note the coincidence worth not over-reading: KEP-4192's actual subject is
`StorageVersionMigrator`, which is chapter 06's mechanism, so the number will appear twice
in this set meaning two different things.

### 2.4 "1.36 Declarative Validation GA lets you delete your validating webhook" — **open, and probably wrong**

**Re-verified at rung 3.** KEP-5073 (`5073-declarative-validation-with-validation-gen`),
retrieved 2026-09-20, lists among its **Non-Goals**: "It is not a goal of this KEP
directly to publish validation rules to OpenAPI" and "It is not a goal of this KEP to
expose unenforced validation markers in CR schemas in CR openapi." CRDs appear only under
what the work *makes possible to explore* later — "CRDs that embed native types (such as
PodTemplate), which gain validation of the native type automatically" (`:272`). The scope
is built-in API types.

**Still open, deliberately:** at least one 2026 article is reported to claim the
opposite, and **that article has not been read** — not by the brief, and not here. Nobody
gets named in a correction on the strength of a summary. Either read it before chapter 05
or state the KEP scope without reference to anyone.

What genuinely changed for operator authors at 1.36 is different and bigger:
`MutatingAdmissionPolicy` went GA (§1.3), joining `ValidatingAdmissionPolicy` (stable
1.30). That is the real "you may not need that webhook" story, and unlike this one it is
measurable. Chapter 05 measures it.

### 2.5 Most operator write-ups describe a queue that no longer exists — **closed at rung 2, unmeasured**

**Re-verified.** At controller-runtime v0.25.0, `UsePriorityQueue` defaults to true —
`ptr.Deref(options.UsePriorityQueue, true)` at `controller.go:272` and `:281`, with the
doc comment at `:110–115` saying so in words. Initial-list and resync events are enqueued
at `LowPriority = -100` (`handler/eventhandler.go:178`, assigned at `:137`, `:164`,
`:227`, `:243`). Any description of controller-runtime's queue that does not mention
priority is describing v0.19 or earlier.

This is the same species of error the previous two sets caught — `DeltaFIFO` → `RealFIFO`,
containerd's checkpoint stub — and earns the same treatment.

**Still open:** the observable consequence. Source says live changes jump the queue ahead
of resync; nothing here has watched it happen. **Closes at chapter 07**, which measures
reconcile ordering with the flag true and false.

### 2.6 The Operator SDK capability model may be a legacy artefact — **open**

**Re-verified at rung 1:** the last commit touching
`website/content/en/docs/overview/operator-capabilities.md` is **2024-10-30**, and it was
a link repair. The page predates OLM v1 / `operator-controller` reaching general
availability (v1.11.0, released 2026-07-23).

**Still open:** whether the five-level model is still the ecosystem's framing under OLM
v1, or a legacy artefact of the CSV format. `operator-controller`'s documentation does not
sit at the path a first guess reaches for, so this needs a real look rather than one
fetch. **Chapter 09 is where this lives, and chapter 09 is optional** — if the set stops
at 08, this question stays open in writing rather than being quietly dropped.

### 2.7 `storagemigration.k8s.io` group version — **closed, rung 1**

The docs example uses `v1`; the API was `v1alpha1` through 1.33. On the kind v1.37.0
cluster, `kubectl api-resources --api-group=storagemigration.k8s.io` returns exactly one
resource, `storageversionmigrations`, at **`storagemigration.k8s.io/v1`**, cluster-scoped,
kind `StorageVersionMigration`. `kubectl api-versions` lists `storagemigration.k8s.io/v1`
and no alpha alongside it. Chapter 06 can write `v1` into a manifest.

### 2.8 kind v0.27.0 cannot list clusters against podman — **closed, and already in the script**

A toolchain trap rather than a Kubernetes fact. `kind get clusters` fails with
`template: ps:1:13: … error calling index: cannot index slice/array with type string`
while the cluster container runs perfectly. The installed kind is now **v0.33.0** and the
trap does not reproduce. It survives as two comments in `lab/kind-cluster.sh` — the
`KIND_EXPERIMENTAL_PROVIDER=podman` export and the version floor — because the failure
mode reads like a broken cluster and costs an evening to diagnose from scratch.

**A near neighbour of this trap bit stage 0 anyway**, in a different shape: a truncated
`kind get clusters | head -3` showed two provider notices and one stale cluster name, and
the real cluster was on line four. Same symptom, different cause.

---

## 3. Sources

Numbered so chapters can cite `[n]` rather than repeating a URL. Every retrieval date is
the date the file behind the link was actually opened for this note.

**Go source, read in the local module cache at the pinned version** — not on the web, so
the line numbers refer to code on this disk. Reproduce with `go env GOMODCACHE`.

1. `sigs.k8s.io/controller-runtime@v0.25.0` — `pkg/cache/cache.go`,
   `pkg/manager/internal.go`, `pkg/controller/controller.go`,
   `pkg/handler/eventhandler.go`, `pkg/controller/priorityqueue/priorityqueue.go`,
   `designs/use-selectors-at-cache.md`. Read 2026-09-20.
2. `k8s.io/client-go@v0.37.0` — `util/workqueue/default_rate_limiters.go`. Read 2026-09-20.
3. `k8s.io/apiserver@v0.37.0` — `pkg/features/kube_features.go`,
   `pkg/storage/cacher/metrics/metrics.go`, `pkg/storage/metrics/metrics.go`.
   Read 2026-09-19, re-read 2026-09-20.
4. `k8s.io/component-base@v0.37.0` — `metrics/registry.go`. Read 2026-09-19, re-read 2026-09-20.
5. `k8s.io/apiextensions-apiserver@v0.37.0` — `pkg/features/kube_features.go`,
   `pkg/apis/apiextensions/v1/types.go`. Read 2026-09-20.

**Upstream repositories, fetched 2026-09-20.**

6. `kubernetes/kubernetes`, branch `release-1.37`, `pkg/features/kube_features.go` —
   <https://raw.githubusercontent.com/kubernetes/kubernetes/release-1.37/pkg/features/kube_features.go>
7. `kubernetes/community`, `contributors/devel/sig-architecture/api-conventions.md` —
   the spec/status contract, level-based behaviour, the condition schema.
8. `kubernetes/website`,
   `content/en/docs/tasks/extend-kubernetes/custom-resources/custom-resource-definitions.md`.
9. `kubernetes/website`,
   `content/en/docs/tasks/extend-kubernetes/custom-resources/custom-resource-definition-versioning.md`.
10. `kubernetes/website`,
    `content/en/docs/reference/access-authn-authz/validating-admission-policy.md`.
11. `kubernetes-sigs/kubebuilder`, `docs/book/src/reference/envtest.md`.
12. `kubernetes-sigs/kubebuilder`, `docs/book/src/reference/good-practices.md`.
13. `kubernetes/enhancements`,
    `keps/sig-api-machinery/5073-declarative-validation-with-validation-gen/README.md`.
14. `kubernetes/enhancements`, `keps/sig-api-machinery/` directory listing, and issue 4192
    (<https://kep.k8s.io/4192>) — both for §2.3.
15. `operator-framework/operator-sdk`,
    `website/content/en/docs/overview/operator-capabilities.md`, plus its commit history
    for the 2024-10-30 modification date. Rendered at
    <https://sdk.operatorframework.io/docs/overview/operator-capabilities/>.
16. GitHub releases API, `/repos/{owner}/{repo}/releases/latest`, for the six version rows
    in §0.1.

**This lab, measured.**

17. `demos/output/stage-00-checkpoint-gate.txt` — the by-hand kubelet gate, 2026-09-20.
18. `demos/output/stage-00-roundtrip.txt` — the end-to-end round trip, 2026-09-19.
19. `demos/output/stage-00-caller-identity.txt` — the negative control proving the
    controller's service account is the caller, 2026-09-19.
20. `demos/output/stage-00-envtest-metrics.txt` — the envtest `/metrics` answer, 2026-09-20.

**Not a source, listed so it is not mistaken for one.**

21. The 2026 interview-format guides behind §1.9. They are secondary by nature, they
    disagree in their acronyms, and no operator-specific design round appears in any of
    them. Cited as rung 3/4 or not cited.

---

## 4. Terms

One line each, in the order chapter 00 introduces them. This is the seed chapter 00 grows
from; having it settled at stage 0 is what lets chapters 01–08 assume a vocabulary
instead of re-explaining one.

| Term | One line |
|---|---|
| **CRD** | The CustomResourceDefinition: a schema you give the API server so it will serve a new kind of object. It is itself an object. |
| **CR** | A custom resource: one instance of the kind a CRD defines. `Checkpoint/roundtrip` is a CR. |
| **GVK** | Group, Version, Kind — the three-part name that identifies a type, e.g. `checkpoint.mystman.com/v1alpha1, Kind=Checkpoint`. Resources are the lowercase plural the URL uses. |
| **spec** | What the user declared they want. The API server refuses to let a controller's status write touch it. |
| **status** | What the controller observed to be true. Served by a separate `/status` subresource so spec and status writes cannot clobber one another. |
| **reconcile** | One function call given only an object's name, responsible for making the world match that object's spec. It may be called at any time, for any reason, including no reason. |
| **level-triggered** | The controller reacts to the current state, not to the event that announced it. A missed event costs nothing; a dropped state does. The convention states it as a rule [7:312]. |
| **cache** | The controller's local copy of the objects it watches, kept current by a watch. Reads go here, not to the API server. |
| **informer** | The machinery that fills the cache and calls handlers when it changes. One per watched type, shared between controllers. |
| **workqueue** | Where changed object names wait to be reconciled. De-duplicating, rate-limited, and since controller-runtime v0.25 prioritised by default. |
| **ownerRef** | A field on an object naming its owner, so garbage collection deletes it when the owner goes. It does nothing on its own — a controller must be running to act on it. |
| **finalizer** | A string in `metadata.finalizers` that blocks deletion until a controller removes it. The object gets a `deletionTimestamp` and then waits, and `--force` will not move it [8:565]. |
| **admission** | The part of a write request between authorisation and persistence, where a webhook or a policy can reject the object or change it. Every millisecond here is on the user's write path. |
| **conversion** | Serving the same stored object at more than one version. Someone has to translate, either the API server from your declarations or a webhook you run. |
| **storage version** | The one version actually written to etcd. Changing it converts nothing already stored [9:1027]. |
| **leader election** | A lease held by one replica so the others stay idle. What makes "two replicas for HA" not mean "two controllers fighting". |
| **capability level** | Operator SDK's five-rung ladder from Basic Install to Auto Pilot [15]. A framing, not a standard, and an ageing one — see §2.6. |
| **evidence rung** | This corpus's own device: 1 ran it · 2 read the source · 3 official docs · 4 could not verify. Rung 4 is a result. |

---

## 5. Corrections and additions from execution

**The convention.** This section starts empty and grows. Every RECONCILE step where a
measurement disagreed with something written above appends an entry here, dated, naming
which belief was wrong and where it came from. Nothing above is silently edited — a note
that quietly agrees with its own measurements is worth nothing.

**Three entries already, all from stage 0.** That is not a failure of the note; it is the
note doing its job four days after the brief was written.

**1. `apiserver_cache_list_*` does not exist at 1.37 (2026-09-19, stage 0).**
The plan for this set flagged these as `[ALPHA]` metrics whose names might drift, and said
to quote the `# HELP` line so the claim would survive a rename. The rename had already
happened: they are deprecated at 1.37.0 and, because ALPHA metrics get a zero-release
deprecation window, hidden in that same release. The replacement is
`apiserver_storage_list_*` with a `storage` label. The mitigation was correct; the premise
that the metric would still be served was not. See §0.5.

**2. `signature_policy = ""` breaks every image pull on the CRI-O v1.37.0 static bundle
(2026-09-19, stage 0).**
The `kubelet-checkpoint` lab carries it as trap 5 — "`signature_policy` must be cleared, or
container *restore* is refused" — which is what that lab does on CRI-O 1.36.5. On the
v1.37.0 bundle the same line stops `kubeadm init` at preflight:

```
[ERROR ImagePull]: failed to pull image registry.k8s.io/kube-apiserver:v1.37.0:
config file not found: no policy.json file found; searched paths:
["/root/.config/containers/policy.json" "/etc/containers/policy.json"
 "/usr/share/containers/policy.json"]
```

Empty does not mean "no signature checking". It means "fall back to the containers/image
system paths", and the 1.37.0 bundle installs its permissive policy to
`/etc/crio/policy.json` (its `install` script, line 63) — none of the three system paths
are populated, so the fallback resolves to nothing and the pull is refused. The fix that
keeps the trap's intent is to name the bundle's own file,
`signature_policy = "/etc/crio/policy.json"`, and to copy it to
`/etc/containers/policy.json` as well for buildah's sake. This is trap 8 in
`lab/provision-node.sh`, found by this set rather than inherited.

*Confirmed on the running node, 2026-09-20: `crio config` reports
`signature_policy = "/etc/crio/policy.json"` at line 654. (rung 1.)*

**3. `enable_criu_support` now defaults to `true` at CRI-O 1.37.0 (2026-09-19, stage 0).**
The `kubelet-checkpoint` lab's trap 3 says it defaults to false, which was true through
1.36 and is the reason CRIU can be installed, pass `criu check`, and still never be
called. `crio config --default` on the v1.37.0 bundle prints `enable_criu_support = true`
uncommented, at line 385. `lab/provision-node.sh` still sets it explicitly — the script
has to be correct on both versions, and an explicit setting documents the requirement
rather than relying on an upstream default that has already moved once.

*Confirmed on the running node, 2026-09-20. (rung 1.)*

**4. The controller-runtime version in §0.1 was wrong (2026-09-20, stage 0).**
Recorded as v0.25.1 and "not yet in a `go.mod`". The operator's `go.mod` pins **v0.25.0**,
which is what kubebuilder v4.16.0 scaffolds. Every locator in §1.1 was read at v0.25.0 as
a result, and checked to be identical at v0.25.1. Pinning a version in prose before a
build system has chosen one is how this happens.

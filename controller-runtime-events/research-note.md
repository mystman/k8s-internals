# Research note — the event-driven machine in controller-runtime

**Compiled:** 2026-09-07
**Method:** primary sources first — raw source files from `kubernetes/kubernetes`
(`staging/src/k8s.io/client-go/...`, `master` branch) and
`kubernetes-sigs/controller-runtime` (`main` branch), fetched via
`raw.githubusercontent.com`; plus the official controller-writing guide, the
archived design principles, the Kubebuilder book, and two kubernetes.io blog posts.

**Version baseline at time of writing:**
- Kubernetes **v1.37.0**, released **2026-08-26** (GitHub releases API).
- controller-runtime **v0.25.0**, released **2026-09-03** (GitHub releases API).

Because both repos were read at `master`/`main`, a few claims below describe code
that may be slightly ahead of the newest tagged release. Where a feature gate
carries an explicit version, that version is quoted from the gate registry itself.

---

## 1. The one idea: level-triggered is a stated design rule, not folklore

**Claim.** "Level-triggered, not edge-triggered" is written down as a Kubernetes
architectural principle, and edge-triggering is explicitly demoted to an optimisation.

> "Functionality must be *level-based*, meaning the system must operate correctly
> given the desired state and the current/observed state, regardless of how many
> intermediate state updates may have been missed. Edge-triggered behavior must be
> just an optimization."

**Source:** `kubernetes/design-proposals-archive`, `architecture/principles.md`,
section "Control logic". (Archived design proposals; the text predates the archive
move, origin ~2015–2016 `kubernetes/community`.) Fetched 2026-09-07.

**Claim.** The official controller-writing guide repeats it as practical guidance.

> "Level driven, not edge driven. Just like having a shell script that isn't running
> all the time, your controller may be off for an indeterminate amount of time before
> running again."
> "If an API object appears with a marker value of `true`, you can't count on having
> seen it turn from `false` to `true`, only that you now observe it being `true`.
> Even an API watch suffers from this problem..."

Same document also states, on ordering:

> "Random ordering between resources. ... Even with an objective ordering of
> 'created resourceA/X' and 'created resourceB/Y', your controller could observe
> 'created resourceB/Y' and 'created resourceA/X'."

And on concurrency:

> "Operate on one item at a time. If you use a `workqueue.Interface`, you'll be able
> to queue references to particular objects and later pop them in multiple 'worker'
> goroutines with a guarantee that no two goroutines will work on the same item at
> the same time."

**Source:** `kubernetes/community`,
`contributors/devel/sig-api-machinery/controllers.md`. Fetched 2026-09-07.

**Claim (the strongest single citation).** The API of `Reconcile` enforces the idea:
the request deliberately carries no event and no object.

> "Request contains the information necessary to reconcile a Kubernetes object. This
> includes the information to uniquely identify the object - its Name and Namespace.
> It does NOT contain information about any specific Event or the object contents itself."

**Source:** controller-runtime `pkg/reconcile/reconcile.go`, doc comment on `Request`
(lines ~62–64 at `main`). Fetched 2026-09-07.

Same file, on the queue:

> "The request type is what event handlers put into the workqueue. The workqueue then
> de-duplicates identical requests."

**Kubebuilder book agrees:** "A reconciler takes the name of an object, and returns
whether or not to try again" and "Our Request just has a name, but we can use the
client to fetch that object from the cache."
**Source:** `book.kubebuilder.io/cronjob-tutorial/controller-overview`. Fetched 2026-09-07.
*Caveat: the book does not itself use the phrase "level-triggered" on that page.*

---

## 2. Informers — and the part that actually changed recently

### 2.1 Pipeline shape
Reflector (`List` + `Watch`) → a FIFO of deltas → Indexer (in-memory, thread-safe
store) → event handlers fire. Confirmed by reading `reflector.go`,
`shared_informer.go`, `controller.go`, `thread_safe_store.go` in
`client-go/tools/cache`.

### 2.2 The List step is now a *streaming* list by default
`Reflector` has a `useWatchList` field:

> "useWatchList if turned on instructs the reflector to open a stream to bring data
> from the API server."

It is set from the `WatchListClient` gate (`reflector.go` ~line 361), with an
automatic fallback: `DoesClientNotSupportWatchListSemantics(lw)` disables it.

**Gate defaults** (`client-go/features/known_features.go`):
- `WatchListClient`: Beta, default **false** at 1.30 → Beta, default **true** at **1.35**.

So on a current cluster the initial sync is typically a watch-stream list, not a
paged `LIST`. **Confidence: high** (read from the gate registry directly).

### 2.3 DeltaFIFO → RealFIFO — the fact most write-ups get wrong

The file is **`the_real_fifo.go`** (not `real_fifo.go`; that path 404s), Copyright **2025**.
Type doc:

> "RealFIFO is a Queue in which every notification from the Reflector is passed in
> order to the Queue via Pop. This means that it
> 1. delivers notifications for items that have been deleted
> 2. delivers multiple notifications per item instead of simply the most recent value"

Its storage is `items []Delta` — a **flat, ordered slice**, versus DeltaFIFO's
`map[string]Deltas` + `queue []string`. That is the whole behavioural change: DeltaFIFO
collapsed multiple deltas per key and could reorder relative to other keys; RealFIFO
keeps one global, in-order stream and does **not** compress per key.

**Which one runs** is decided in `client-go/tools/cache/controller.go`, func `newQueueFIFO`:

```go
if clientgofeaturegate.FeatureGates().Enabled(clientgofeaturegate.InOrderInformers) {
    ... NewRealFIFOWithOptions(options)
} else {
    ... NewDeltaFIFOWithOptions(...)
}
```

**Gate defaults** (`known_features.go`), quoted exactly:
```go
InOrderInformers: {
    {Version: version.MustParse("1.33"), Default: true, PreRelease: Beta},
    {Version: version.MustParse("1.36"), Default: true, PreRelease: GA, LockToDefault: true},
},
```
Gate comment: *"owner: @deads2k / beta: v1.33 / Refactor informers to deliver watch
stream events in order instead of out of order."*

> **Correction of a widely repeated claim.** A web summary encountered during this
> research asserted "since client-go 1.36, RealFIFO replaced DeltaFIFO". That is
> wrong about the default. RealFIFO has been **on by default since v1.33** (Beta);
> v1.36 is when it went **GA and was locked to default** (`LockToDefault: true`),
> meaning it can no longer be turned off. DeltaFIFO's code still exists but is
> unreachable via the default informer path on 1.36+.

### 2.4 Adjacent gates worth knowing (all from the same registry)
- `InOrderInformersBatchProcess` — Beta, default true at **1.35**. "Allow InOrderInformer
  to process incoming events in batches to expedite the process rate."
- `AtomicFIFO` — Beta, default true at **1.36**. "Allow the client to process events
  atomically rather than a stream of events for items popped off the FIFO."
- `UnlockWhileProcessingFIFO` — Beta, default true at **1.36**.
- `InformerResourceVersion` — Alpha 1.30 → **GA 1.35**.

Note the constraint encoded in `RealFIFOOptions`: `AtomicEvents` requires
`KnownObjects == nil`, and `UnlockWhileProcessing` requires `AtomicEvents`.

### 2.5 Resync is purely local — a commonly misunderstood point
controller-runtime `pkg/cache/cache.go`: `defaultSyncPeriod = 10 * time.Hour`, with
"a 10 percent jitter between the SyncPeriod of all controllers". The doc comment says
resync exists to insure against controller/library bugs that drop a requeue, and then:

> "SyncPeriod will locally trigger an artificial Update event with the same object in
> both ObjectOld and ObjectNew for everything that is in the cache."
> "Predicates or Handlers that expect ObjectOld and ObjectNew to be different (such as
> GenerationChangedPredicate) will filter out this event, preventing it from triggering
> a reconciliation."
> **"SyncPeriod does not sync between the local cache and the server."**

Consequence to teach: resync is *not* a defence against a stale cache or missed watch
events. The doc's own recommendation for that is `reconcile.Result{RequeueAfter: t}`.
**Confidence: high** — quoted verbatim from source.

---

## 3. Listers / the cache-backed client

In controller-runtime the Lister's role is played by the cache-backed `client.Client`.
`pkg/client/client.go`:

> "The client's read behavior is determined by Options.Cache. If either Options.Cache
> or Options.Cache.Reader is nil, [it reads from the API server]. If both ... are
> non-nil, the client reads from a local cache. However, specific resources can still
> be configured to bypass the cache based on Options.Cache.Unstructured and
> Options.Cache.DisableFor."

`Get` implementation confirms the branch: `shouldBypassCache(obj)` → else
`return c.cache.Get(ctx, key, obj, opts...)`. Writes are not routed through the cache.

Newer option: `EnableReadYourWritesConsistency` — "controls if read requests against
the cache will block until the cache observed all write requests that started before
the read"; defaults to **false** (`ptr.Deref(..., false)`), and requires the cache
reader to implement `cacheapi.Informers`.

The kubernetes.io blog states the practical consequence plainly:

> "`r.Get()` and `r.List()` inside a reconciler typically do not read from the API
> server. They read from a local in-memory cache, which the manager warms up with
> **list** and then keeps current through **watch**."
> "Writes go straight to the API server, not through the cache."

**Source:** "How the controller-runtime Cache Actually Works, and Why Your Controller
Does Not Crash the API Server", kubernetes.io blog, **2026-07-29**, by Andrei Kvapil
and Timofei Larkin (Ænix).
*Source-quality caveat: the page carries a note that it was revised to correct
significant technical inaccuracies in the original text. Claims above were
cross-checked against source and hold.*

**Staleness is a real, acknowledged failure mode:**
> "Staleness in controllers comes from an outdated view of the world inside of the
> controller cache." ... "if the controller is restarted, it will need to rebuild its
> cache ... During this time, the controller's cache will be outdated."

**Source:** "Kubernetes v1.36: Staleness Mitigation and Observability for Controllers",
kubernetes.io blog, **2026-04-28**.

---

## 4. Workqueue — the dedup mechanism, precisely

`client-go/util/workqueue/queue.go`, type `Typed[T]` holds three things:
- `queue Queue[t]` — order of work. Invariant, quoted: *"Every element of queue should
  be in the dirty set and not in the processing set."*
- `dirty sets.Set[t]` — *"all of the items that need to be processed."*
- `processing sets.Set[t]` — *"Things that are currently being processed ... These
  things may be simultaneously in the dirty set."*

`Add(item)`:
1. if `dirty` already has it → `Touch` (if not processing) and **return** — this is the dedup.
2. else insert into `dirty`; if `processing` has it → **return without pushing** — this
   is what prevents two workers on one key.
3. else push onto `queue` and signal.

`Get()`: pops, then `processing.Insert(item)`, `dirty.Delete(item)`.

`Done(item)`: `processing.Delete(item)`; **if `dirty` still has it, push it back onto
the queue.** Doc: *"Done marks item as done processing, and if it has been marked as
dirty again while it was being processed, it will be re-added to the queue for
re-processing."*

Teaching consequence: N adds arriving during one reconcile collapse into **exactly one**
future reconcile, and no wakeup is lost. This only works because the queue element is a
key, not an event payload — coalescing two different payloads would be lossy.
**Confidence: high** — read from implementation, not docs.

---

## 5. Workers — the loop as it is actually written today

controller-runtime `pkg/internal/controller/controller.go`:

`processNextWorkItem`:
```go
obj, priority, shutdown := c.Queue.GetWithPriority()
if shutdown { return false }
defer c.Queue.Done(obj)          // Done is always called
c.reconcileHandler(ctx, obj, priority)
```

`reconcileHandler` — a 4-way switch on the result of `c.Reconcile(ctx, req)`:

| Outcome | Action |
|---|---|
| `err != nil`, and `errors.Is(err, reconcile.TerminalError(nil))` | metrics only — **no requeue** |
| `err != nil`, otherwise | `Queue.AddWithOpts({RateLimited: true, Priority})` — **no `Forget`** |
| `result.RequeueAfter > 0` | `Forget`, then `AddWithOpts({After: result.RequeueAfter, Priority})` |
| `result.Requeue` (deprecated) | `AddWithOpts({RateLimited: true, Priority})` |
| success | `Forget` |

> Divergence from the brief. The classic sample-controller shape is
> `Get` → `Reconcile` → `Forget`+`Done` / `AddRateLimited`+`Done`. Current
> controller-runtime differs in three ways worth stating: `Done` is **deferred** and
> therefore unconditional; the queue is a **priority** queue (`GetWithPriority`,
> `AddWithOpts`) rather than the plain `RateLimitingInterface`; and there is a
> **`TerminalError`** escape hatch that suppresses the retry entirely. The *semantics*
> the brief describes are right — this is just the current spelling.

Also logged as a warning: returning both a non-nil error and `RequeueAfter`/`Requeue`
— the error wins and the requeue hint is discarded.

**Priority queue is the default.** `pkg/config/controller.go` and
`pkg/controller/controller.go`: *"UsePriorityQueue configures the controllers queue to
use the controller-runtime provided priority queue. Note: This flag is enabled by
default."* Confirmed in code: `ptr.Deref(options.UsePriorityQueue, true)`.

Default rate limiter depends on it:
- priority queue on → `workqueue.NewTypedItemExponentialFailureRateLimiter[request](5*time.Millisecond, 1000*time.Second)`
- off → `workqueue.DefaultTypedControllerRateLimiter[request]()`

`handler.EnqueueRequestForObject` is what turns an event into a key:
> "enqueues a Request containing the Name and Namespace of the object that is the
> source of the Event."
(`pkg/handler/enqueue.go`; `Create`/`Update`/`Delete` each build a
`reconcile.Request{NamespacedName: ...}` and drop the rest of the event.)
Note `Update` enqueues for **both** `ObjectOld` and `ObjectNew`.

---

## 6. Open questions / things deliberately not claimed

- I did **not** verify the exact k8s release in which `the_real_fifo.go` first landed
  in the tree; the gate registry (1.33 Beta) is the load-bearing fact and the file
  header says 2025, which is consistent.
- `AtomicFIFO`/`UnlockWhileProcessingFIFO`/`InOrderInformersBatchProcess` are Beta and
  could still change; treat their behaviour as current-default, not permanent.
- Read at `master`/`main`, not at the v1.37.0 / v0.25.0 tags, so minor drift is possible.
- `processDeltasInBatch` (the `InOrderInformersBatchProcess` path) uses a
  `TransactionStore` when the store supports it; I read its signature and setup but did
  not trace every branch, so the store-before-notify guarantee below is verified for
  `processDeltas` specifically.

---

## 7. Two further facts verified after the first pass

### 7.1 The Indexer is updated *before* handlers are notified
`client-go/tools/cache/controller.go`, `processDeltas`, iterating "from oldest to newest":

```go
case Sync, Replaced, Added, Updated:
    if old, exists, err := clientState.Get(obj); err == nil && exists {
        if err := clientState.Update(obj); err != nil { return err }
        handler.OnUpdate(old, obj)
    } else {
        if err := clientState.Add(obj); err != nil { return err }
        handler.OnAdd(obj, isInInitialList)
    }
case Deleted:
    if err := clientState.Delete(obj); err != nil { ... }
```

Store mutation precedes the handler callback in every branch. **Consequence to teach:**
by the time your event handler runs and enqueues a key, a read of the cache is
guaranteed to observe at least the version that triggered it. The handler can therefore
safely discard the object and enqueue only the key. **Confidence: high.**

Also visible here: the `SyncAll` delta type does `objs := clientState.List()` then
`handler.OnUpdate(obj, obj)` for each — the same object on both sides. This is
client-go-level confirmation of the "resync is an artificial Update with old == new"
claim in §2.5.

### 7.2 `Forget` does not remove anything from the queue
`client-go/util/workqueue/rate_limiting_queue.go`, on `TypedRateLimitingInterface`:

> "Forget indicates that an item is finished being retried. Doesn't matter whether it's
> for perm failing or for success, we'll stop the rate limiter from tracking it. This
> only clears the `rateLimiter`, you still have to call `Done` on the queue."

And on the constructor: *"Remember to call Forget! If you don't, you may end up tracking
failures forever."*

**Consequence to teach:** `Forget` resets backoff, nothing else. It does not dequeue, and
it does not mark work complete — `Done` does that. This is why controller-runtime defers
`Done` unconditionally but calls `Forget` only on the success and `RequeueAfter` paths.

---

## 8. Corrections from execution (added 2026-09-11)

The claims above were written from source reading. They were then **executed** while
building `controller-runtime-events/`. Three needed correcting, one is a caveat
on the harness. Full evidence in that directory's chapter pages and demo READMEs.

### 8.1 DeltaFIFO groups deltas; it does not drop them (corrects §2.3)
§2.3 says DeltaFIFO "collapsed multiple deltas per key". Measured, driving both queues
with an identical six-event sequence (`02-informers/demos/fifo-ordering`):

```
DeltaFIFO : 3 Pop(s), 6 delta(s)     # grouped per key, cross-key interleaving lost
RealFIFO  : 6 Pop(s), 6 delta(s)     # one delta per Pop, arrival order preserved
```

**Six in, six out of both.** Nothing was discarded. What DeltaFIFO destroys is
*cross-key ordering* and *pop granularity* — which is what the gate name says
("deliver watch stream events in order instead of out of order"), and narrower than
the common "RealFIFO removed deduplication" summary.

The genuinely lossy cases are two, both in `Delete`
(`02-informers/demos/fifo-lost-deletes`):

```
delete of an object absent from knownObjects:   DeltaFIFO []              RealFIFO [Deleted ghost]
Add + Delete + Delete (duplicate deletion):     DeltaFIFO [Added Deleted] RealFIFO [Added Deleted Deleted]
```

`DeltaFIFO.Delete` returns nil early when the key is in neither `items` nor
`knownObjects` (delta_fifo.go:408); `RealFIFO.Delete` has no such guard
(the_real_fifo.go:363) and no dedup path at all.

### 8.2 The gate is executably locked (confirms and sharpens §2.3)
`KUBE_FEATURE_InOrderInformers=false` is refused at runtime on client-go v0.37.0:

```
E0911 envvar.go:179] "Could not set feature gate, feature is locked"
  feature="InOrderInformers" desiredState="false" lockedState=true
InOrderInformers enabled = true
```

So the §2.3 correction stands and is stronger than stated: default-on at **1.33**,
and from **1.36** there is no supported way back.

### 8.3 Store-before-notify is confirmed, but the first test was vacuous (affects §7.1)
The §7.1 guarantee holds — 101 handler invocations, 101 cache hits, 0 stale. But the
first measurement compared `resourceVersion`, and **the fake clientset never sets
`resourceVersion`** (it stays `""` through every update), so both sides parsed to 0
and every comparison trivially matched. Redone against the monotonic data payload,
with a printed check that 100 events carried parsed values up to 100.

**General caveat:** nothing built on `k8s.io/client-go/kubernetes/fake` exercises
resourceVersion semantics — conflict detection, optimistic concurrency, watch
resumption. Those need envtest.

### 8.4 Resync passes the same pointer (strengthens §2.5)
§2.5 quotes "the same object in both ObjectOld and ObjectNew". Measured
(`03-listers/demos/resync-replay`), it is literally the same pointer, and the
predicate consequence is executable:

```
OnUpdate invocations: 4   genuine change: 1   old==new: 3   SAME POINTER: 3
GenerationChangedPredicate.Update(resync event) = false
GenerationChangedPredicate.Update(gen 7->8)     = true
```

Also: client-go enforces a **1 s minimum** informer resync period; asking for less
logs a warning and rounds up.

### 8.5 Numbers worth having
- 2000 Lister reads cost **0** API actions; an informer costs exactly **2** (list + watch).
- 100,000 `Add`s of one key → `Len() == 1`; 200 adds during processing → `Len() == 0`.
- 16 workers / 64 keys / 320,000 adds → **0** same-key violations; the same harness on
  a plain channel → **21,940**.
- Retry backoff (5ms, 1000s) reaches the cap at failure **#19**; thereafter every
  retry is **16m40s** apart until a success calls `Forget`.
- `Forget` without `Done` → the key never returns from `Get` again. Silent, permanent.

## Sources
1. `kubernetes/design-proposals-archive` — `architecture/principles.md`
2. `kubernetes/community` — `contributors/devel/sig-api-machinery/controllers.md`
3. `kubernetes/kubernetes@master` — `staging/src/k8s.io/client-go/tools/cache/`:
   `the_real_fifo.go`, `delta_fifo.go`, `controller.go`, `shared_informer.go`, `reflector.go`
4. `kubernetes/kubernetes@master` — `staging/src/k8s.io/client-go/features/known_features.go`
5. `kubernetes/kubernetes@master` — `staging/src/k8s.io/client-go/util/workqueue/queue.go`
6. `kubernetes-sigs/controller-runtime@main` — `pkg/internal/controller/controller.go`,
   `pkg/controller/controller.go`, `pkg/config/controller.go`, `pkg/reconcile/reconcile.go`,
   `pkg/handler/enqueue.go`, `pkg/client/client.go`, `pkg/cache/cache.go`, `FAQ.md`
7. Kubebuilder book — `book.kubebuilder.io/cronjob-tutorial/controller-overview`
8. kubernetes.io blog, 2026-07-29 — "How the controller-runtime Cache Actually Works..."
9. kubernetes.io blog, 2026-04-28 — "Kubernetes v1.36: Staleness Mitigation and Observability for Controllers"
10. GitHub releases API — kubernetes/kubernetes, kubernetes-sigs/controller-runtime (versions/dates)

All URLs fetched 2026-09-07.

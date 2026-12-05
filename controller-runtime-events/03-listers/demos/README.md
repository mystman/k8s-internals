# Chapter 03 demos — The Cache You Read From

```sh
cd controller-runtime-events
go run ./03-listers/demos/cache-vs-apiserver   # §01, Fig. 1
go run ./03-listers/demos/stale-cache          # §02, Fig. 2
go run ./03-listers/demos/resync-replay        # §03/§04, Figs. 3-4
go run ./03-listers/demos/read-your-write      # see "measurements that failed"
```

## Demo map

| Demo | Shows | Figure |
|---|---|---|
| `cache-vs-apiserver` | 2000 Lister reads = **0** API actions; 2000 client reads = **2000**; informer startup = **2** | Fig. 1 (§01) |
| `stale-cache` | Watch cut → cache and API server diverge permanently while writes keep succeeding | Fig. 2 (§02) |
| `resync-replay` | 3 of 4 `OnUpdate` callbacks receive the **same pointer** as old and new; `GenerationChangedPredicate` returns false for them | Figs. 3–4 (§03, §04) |
| `read-your-write` | **Does not reproduce the effect it was written for** — see below. Kept as evidence of the limitation. |  — |

## What varies on your run

**Durable:**

- `0` API actions for any number of Lister reads; `2` for informer startup.
- Divergence in `stale-cache` persists indefinitely — no timing involved.
- Resync passes the identical pointer; the predicate returns `false`.

**Run-specific:**

- Every duration. The `13x` read-time ratio is against an in-process fake and
  **understates a real API server by orders of magnitude** — do not quote it.
- The count of resync callbacks (4 here) depends on how the fixed sleep lines up
  with the 1 s resync tick.

## Measurements that failed, and why they are still here

**`read-your-write` does not reproduce read-after-write staleness.** It reports
`0% stale` across 200 trials with a p50 catch-up of ~1 µs. That is not a finding
about Kubernetes; it is the fake clientset delivering watch events in-process
within microseconds. A real cluster round-trips through the network and etcd.

The demo is kept because the negative result is worth knowing: **you cannot test
cache-staleness handling against a fake clientset.** If your controller has logic
that depends on the staleness window, `envtest` (a real API server + etcd) is the
minimum fidelity required. §02 uses the deterministic cut-the-watch demo instead,
which shows the structural decoupling without pretending to measure latency.

## Traps hit while building these

1. **The watch registers asynchronously.** Baselining API actions immediately
   after `WaitForCacheSync` attributed **1** action to the Lister read loop. The
   `watch` call had not landed yet. Fixed with a 250 ms settle before baselining;
   the demo now prints any unexpected action instead of silently absorbing it.

2. **client-go enforces a 1 s minimum resync period.** Asking for 300 ms logs
   `"Warning: resync period is too small. Changing it to the minimum allowed
   value" minimumResyncPeriod="1s"` and rounds up. A demo that prints its
   requested period rather than the effective one publishes a wrong number.

3. **The fake clientset never sets `resourceVersion`** (it stays `""`). Any
   comparison of resourceVersions against this fake is vacuously true. All demos
   here discriminate on the data payload instead. This also forced a correction to
   chapter 02 — see that chapter's README.

4. **`GenerationChangedPredicate` is a type alias.** It is
   `TypedGenerationChangedPredicate[client.Object]`, so the methods do not appear
   on a grep for the un-typed name. It can be called directly as a plain function
   on a constructed `event.UpdateEvent`, which is far cheaper than standing up a
   manager to observe it.

No demo here is designed to fail; `read-your-write` is designed to *not find*
something, which is a different and deliberate result.

## Verifying the source quotes yourself

```sh
CR=$(go env GOMODCACHE)/sigs.k8s.io/controller-runtime@v0.25.0
grep -n "SyncPeriod does not sync" -B 22 $CR/pkg/cache/cache.go
grep -n "defaultSyncPeriod" $CR/pkg/cache/cache.go
grep -n "EnableReadYourWritesConsistency" -A 4 $CR/pkg/client/client.go
```

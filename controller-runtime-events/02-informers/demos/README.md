# Chapter 02 demos — The Queue That Changed

No cluster required. `fifo-ordering` and `fifo-lost-deletes` construct both queue
types directly; `store-before-notify` runs a real `SharedInformer` over a fake
clientset; `gate-locked` reads the client-go feature gate registry at runtime.

```sh
cd controller-runtime-events
go run ./02-informers/demos/fifo-ordering
go run ./02-informers/demos/fifo-lost-deletes
go run ./02-informers/demos/store-before-notify
go run ./02-informers/demos/gate-locked
KUBE_FEATURE_InOrderInformers=false go run ./02-informers/demos/gate-locked
```

## Demo map

| Demo | Shows | Figure |
|---|---|---|
| `fifo-ordering` | Identical 6-event sequence → DeltaFIFO 3 grouped pops vs RealFIFO 6 ordered pops; **6 deltas out of both** | Fig. 2 (§02) |
| `fifo-lost-deletes` | Case 1: DeltaFIFO yields `[]` for a delete of an unknown object. Case 2: DeltaFIFO dedups consecutive deletes | Fig. 3 (§03) |
| `gate-locked` | `InOrderInformers` refuses `KUBE_FEATURE_InOrderInformers=false` and logs `lockedState=true` | §04 |
| `store-before-notify` | 101 handler invocations, 101 cache hits, 0 stale, 0 misses | Fig. 4 (§05) |

## What varies on your run

**Durable — fully deterministic, no goroutines or timing involved:**

- `fifo-ordering`: 3 pops vs 6 pops; 6 deltas from both.
- `fifo-lost-deletes`: `[]` vs `[Deleted ghost]`; one `Deleted` vs two.
- `gate-locked`: the gate stays `true` and the error is logged.

**Run-specific:**

- The timestamp and goroutine id in the klog error line.
- `store-before-notify` reports **101**, not 100, invocations — the initial `Add`
  delivered during cache sync counts. The load-bearing numbers are the zeros.

## Traps hit while building these

1. **Neither FIFO exposes `Len()` or `ListKeys()`.** `Pop` blocks on an empty
   queue, so a naive drain loop hangs forever. The fix used here: `Close()` the
   queue after driving it, then `Pop` until it returns `ErrFIFOClosed`.

2. **The comparison is only fair with `KnownObjects` set.** `DeltaFIFO.Delete`
   takes a *different* branch when `knownObjects == nil` — it checks only
   `f.items`. An informer always supplies a store, so both queues here are given
   one that the driver keeps in sync. Omit it and Case 1 still drops the delta,
   but for a different reason, which would make the finding look broader than it is.

3. **"Deduplication" is the wrong word for what DeltaFIFO does to normal traffic.**
   The first version of this chapter was going to assert that DeltaFIFO discards
   deltas. Running it showed 6 in / 6 out. Grouping ≠ dropping, and the only real
   drops are in the deletion paths.

4. **The gate cannot be flipped, so don't write a demo that assumes it can.** An
   earlier plan was to run the informer twice, once per FIFO, and diff the handler
   callbacks. `LockToDefault` at 1.36 makes that impossible — which became the §04
   finding instead. Driving the queues directly is the only way to compare them on
   a current client-go.

No demo in this chapter is designed to fail. `gate-locked` prints a klog **error**
line when given the env var — that is the expected, successful result, not a failure.

## Verifying the source quotes yourself

```sh
CG=$(go env GOMODCACHE)/k8s.io/client-go@v0.37.0
grep -n "^// RealFIFO is" -A 5 $CG/tools/cache/the_real_fifo.go     # :88
grep -n "func (f \*RealFIFO) Delete" -A 9 $CG/tools/cache/the_real_fifo.go   # :363
grep -n "func (f \*DeltaFIFO) Delete" -A 28 $CG/tools/cache/delta_fifo.go    # :408
grep -n "func dedupDeltas" -A 12 $CG/tools/cache/delta_fifo.go      # :443
grep -n "InOrderInformers: {" -A 3 $CG/features/known_features.go   # :127
grep -n "func newQueueFIFO" -A 30 $CG/tools/cache/controller.go
```

## Correction applied after first publication

5. **The fake clientset does not maintain `resourceVersion`.** It stays `""` on
   every object through every update. `store-before-notify` originally compared
   `resourceVersion` between the event object and the cached one and reported
   "0 stale" — which was **vacuously true**, because `strconv.Atoi("")` is 0 on
   both sides. The comparison now uses the monotonically increasing data payload,
   and the demo prints `events carrying a parsed value > 0` so the test can be
   seen to have teeth. The conclusion did not change; the evidence for it did.

   Anything you build on a fake clientset that depends on resourceVersion
   semantics — conflict detection, watch resumption, optimistic concurrency — is
   not being tested. Use envtest for those.

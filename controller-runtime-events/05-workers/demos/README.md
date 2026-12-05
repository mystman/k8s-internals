# Chapter 05 demos — Forget Is Not Delete

```sh
cd controller-runtime-events
go run ./05-workers/demos/backoff          # §03, Fig. 2
go run ./05-workers/demos/forget-vs-done   # §04, §05, Fig. 4
go run ./05-workers/demos/terminal-error   # §02
```

## Demo map

| Demo | Shows | Figure |
|---|---|---|
| `backoff` | Delay doubles from 5 ms, hits the 1000 s cap at failure **#19**; `Forget` resets to 5 ms | Fig. 2 (§03) |
| `forget-vs-done` (part 1) | `Forget` leaves `Len()` unchanged — it does not dequeue | §04 |
| `forget-vs-done` (part 3) | `Forget` without `Done`: 100 adds, `Len()==0`, `Get` never returns | Fig. 4 (§05) |
| `terminal-error` | `errors.Is(err, TerminalError(nil))` is true through `%w` wrapping | §02 |

## What varies on your run

**Durable — deterministic arithmetic and set operations, no timing:**

- The full delay sequence 5 ms, 10 ms, 20 ms … and the cap first reached at **#19**.
- `Forget` → next delay is 5 ms; `NumRequeues` resets.
- `Len()` unchanged by `Forget`.
- The stall in part 3 is permanent, not slow.

**Run-specific:** only the 500 ms timeout part 3 waits before declaring the stall.

## Traps hit while building these

1. **A stalled queue hangs the process.** Part 3 constructs a queue whose `Get`
   never returns — calling it directly would hang forever and read as a broken
   demo rather than the finding. It runs in a goroutine behind a `select` with a
   timeout so the stall gets *reported*.

2. **There are two "default" rate limiters.** controller-runtime picks
   `NewTypedItemExponentialFailureRateLimiter(5ms, 1000s)` when `UsePriorityQueue`
   is true (the default) and `DefaultTypedControllerRateLimiter` otherwise. The
   latter is `MaxOf(exponential, bucket(10qps, 100 burst))`; its first six delays
   are *identical* because the burst is not exhausted, so a short measurement
   cannot tell them apart. Both are printed.

3. **`TerminalError` must be tested through wrapping.** It is matched with
   `errors.Is`, so `fmt.Errorf("...: %w", terminalErr)` still short-circuits the
   retry. Assuming the opposite would be a silent, expensive bug.

4. **`NumRequeues` counts `When()` calls, not real retries.** Reading the curve
   by calling `When` in a loop increments the same counter a controller would;
   that is what makes the reading faithful, but it means you cannot call `When`
   for inspection without perturbing the value.

No demo here is designed to fail. Part 3 demonstrates a bug, but reports it
cleanly rather than failing.

## Verifying the source quotes yourself

```sh
CR=$(go env GOMODCACHE)/sigs.k8s.io/controller-runtime@v0.25.0
sed -n '422,442p' $CR/pkg/internal/controller/controller.go   # processNextWorkItem, deferred Done
sed -n '464,520p' $CR/pkg/internal/controller/controller.go   # the four-way switch
grep -n "UsePriorityQueue" -A 4 $CR/pkg/controller/controller.go
grep -n "NewTypedItemExponentialFailureRateLimiter" $CR/pkg/controller/controller.go

CG=$(go env GOMODCACHE)/k8s.io/client-go@v0.37.0
grep -n "Forget indicates" -A 3 $CG/util/workqueue/rate_limiting_queue.go
```

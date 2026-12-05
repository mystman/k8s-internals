# Chapter 01 demos — Level, Not Edge

One Go module rooted at `controller-runtime-events/`. No cluster required:
the informer is driven by `k8s.io/client-go/kubernetes/fake`, so everything runs
in-process.

```sh
cd controller-runtime-events
go run ./01-level-triggered/demos/event-collapse            # figure 2, section 02
```

## Demo map

| Demo | Command | Shows | Figure |
|---|---|---|---|
| `event-collapse` | `go run ./01-level-triggered/demos/event-collapse` | 200 writes → 24 reconciles; 176 states never observed | Fig. 2 (§02) |
| `event-collapse` (sweep) | `for c in 0ms 1ms 5ms 10ms 20ms 50ms 100ms; do go run ./01-level-triggered/demos/event-collapse -terse -cost=$c; done` | Collapse is load-dependent; crossover at cost = write interval | Fig. 3 (§03) |
| `event-collapse` (count sweep) | `for n in 100 200 400 800; do go run ./01-level-triggered/demos/event-collapse -terse -cost=20ms -updates=$n; done` | Reconciles scale with burst duration, not event count | §04 table |
| `event-collapse` (gap sweep) | `for g in 0ms 1ms 4ms 8ms; do go run ./01-level-triggered/demos/event-collapse -terse -cost=20ms -gap=$g; done` | Same event count, different burst duration → different reconcile count | Fig. 4 (§04) |

Flags: `-updates` (default 200), `-gap` (default 1ms), `-cost` (default 20ms),
`-terse` (one line, for sweeps).

## What varies on your run

**Durable — should reproduce anywhere:**

- Collapse ratio is **1.0× with zero states skipped** when `-cost` is at or below `-gap`.
- Reconcile count tracks **burst wall-clock duration ÷ reconcile cost**, not event count.
- The last observed value always equals the last written value (`200` by default).

**Run-specific — will differ on your machine and between runs on mine:**

- Every absolute count: `24 reconciles`, `8.3×`, the `458ms` burst window.
- The exact observed-value list. Two runs at `-gap=0ms` gave 15.4× and 15.2×.
- `events delivered` at `-gap=0ms`: see the trap below.

## Traps hit while building this

1. **The fake watch drops events under pressure.** At `-gap=0ms` the run reports
   **198 events delivered for 200 writes** — `watch.NewRaceFreeFake` has a bounded
   channel and the producer outruns it. This is a property of the test double, not
   of a real API server. It is left in rather than tuned away because it
   accidentally demonstrates the chapter's point: two lost events, correct final
   state. Use `-gap=1ms` or larger when you want event-for-write parity.

2. **Reconcile cost must actually dominate the write interval or nothing happens.**
   The first version used a 0 ms reconcile and measured a perfect 1:1 ratio — which
   looks like a broken demo but is the real answer. It became the §03 crossover
   finding instead of a bug.

3. **`real_fifo.go` does not exist.** The file is `the_real_fifo.go`. A path guessed
   from the type name 404s, which is a good reminder to open the module cache rather
   than construct locators from memory.

4. **Version claims must come from the gate registry, not from prose.** Secondary
   sources say RealFIFO arrived "in 1.36". The registry in
   `client-go/features/known_features.go` says `InOrderInformers` defaults to true at
   **1.33** and is locked at 1.36. Chapters 02 and 04 depend on this distinction.

No demo in this chapter is designed to fail.

## Verifying the source quotes yourself

```sh
CR=$(go env GOMODCACHE)/sigs.k8s.io/controller-runtime@v0.25.0
CG=$(go env GOMODCACHE)/k8s.io/client-go@v0.37.0
grep -n "It does NOT contain" $CR/pkg/reconcile/reconcile.go        # :62
grep -n "TypedEnqueueRequestForObject\[T\]) Create" -A 12 $CR/pkg/handler/enqueue.go  # :50
grep -n "InOrderInformers: {" -A 3 $CG/features/known_features.go   # :127
```

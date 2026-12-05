# Chapter 04 demos — Dirty and Processing

```sh
cd controller-runtime-events
go run ./04-workqueue/demos/dedup                 # §02, §03
go run -race ./04-workqueue/demos/serialize       # §04
go run ./04-workqueue/demos/serialize -naive      # §05 — CONTROL, expected to FAIL
```

## Demo map

| Demo | Shows | Figure |
|---|---|---|
| `dedup` (part A) | 100,000 `Add`s of one key → `Len() == 1` | §02 |
| `dedup` (part B) | 200 adds while the key is held → `Len() == 0`, then `1` after `Done`, then exactly 1 reconcile | Fig. 3 (§03) |
| `serialize` | 16 workers / 64 keys / 320,000 adds → **0** same-key violations, 14 keys in flight | §04 |
| `serialize -naive` | **Designed to fail.** Same harness on a plain channel → **21,940** violations | Fig. 5 (§05) |

## The demo that is supposed to fail

`serialize -naive` swaps the workqueue for a plain buffered channel — no `dirty`,
no `processing`, no `Done`. It reports tens of thousands of same-key concurrency
violations and a 1.0× collapse ratio. **That is the correct, expected result.**

It exists because a detector that has never been seen firing is indistinguishable
from a broken one. Run it before believing the zero in `serialize`.

## What varies on your run

**Durable:**

- `Len() == 1` after 100,000 adds.
- `Len() == 0` while the key is held, no matter how many adds arrive.
- `Len() == 1` right after `Done`, and exactly one further `Get` to drain.
- Workqueue: **0** violations. Channel control: **many** violations.

**Run-specific:** the reconcile count (148,497), collapse ratio (2.2×), peak keys
in flight (14), violation count (21,940), and both elapsed times. These depend on
core count and scheduler timing. The durable claim is the *sign* of each, not
the value.

## Traps hit while building these

1. **Without an artificial hold, both arms report zero.** Workers finished faster
   than another could collide, so even the broken control looked correct. The
   20 µs `time.Sleep` inside the processing section exists to make overlap
   physically possible. A concurrency test whose critical section is too short to
   overlap is testing nothing.

2. **`Len()` is not "outstanding work".** It counts the `queue` slice only. Part B
   reads `0` while 200 changes are pending in `dirty`. Any assertion written
   against `Len()` during processing will be wrong about what it is measuring.

3. **The naive control must keep everything else identical.** Same worker count,
   same key distribution, same hold duration, same detector. Changing any of those
   alongside the queue swap would make the comparison meaningless.

4. **Run the real arm under `-race`.** The detector uses a shared map; without
   `-race` a genuine data race in the harness itself could masquerade as a clean
   result. The `serialize` arm is clean under `-race`.

## Verifying the source quotes yourself

```sh
CG=$(go env GOMODCACHE)/k8s.io/client-go@v0.37.0/util/workqueue/queue.go
sed -n '190,204p' $CG     # the three structures and the invariant
sed -n '227,254p' $CG     # Add: two early returns, two different jobs
sed -n '265,284p' $CG     # Get: move to processing, clear dirty
sed -n '289,302p' $CG     # Done: re-push only if still dirty
```

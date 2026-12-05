# The Event-Driven Machine

Six chapters on the machinery underneath every Kubernetes operator: **informers,
listers, the workqueue, and the workers**. One idea holds the set together —
controllers are **level-triggered, not edge-triggered**. A reconcile request carries a
name and a namespace and nothing else, because the event that caused it does not matter.

**Read the chapters:** <https://mystman.github.io/k8s-internals/controller-runtime-events/>

Chapter 00 is a no-code orientation; chapters 01–05 are investigations where every
claim was executed or read from source rather than recalled.

**Baseline:** go1.27.1 darwin/arm64 · client-go **v0.37.0** · controller-runtime
**v0.25.0** · Kubernetes v1.37.0 · built 2026-09-11

## Chapters

| # | Page | Headline finding |
|---|---|---|
| 00 | [The Whole Machine](00-orientation/index.html) | Beginner orientation — the four parts in pictures, no code. **No new measurements**; numbers carried from 01–05 |
| 01 | [Level, Not Edge](01-level-triggered/index.html) | Collapse is **load-dependent**: 1.0× with zero states skipped until reconcile cost exceeds the write interval |
| 02 | [The Queue That Changed](02-informers/index.html) | **6 deltas in, 6 out of both** FIFOs — the real loss is a deletion of an object the cache never knew |
| 03 | [The Cache You Read From](03-listers/index.html) | 2000 Lister reads = **0 API calls**; resync passes the **same pointer** as old and new |
| 04 | [Dirty and Processing](04-workqueue/index.html) | 100,000 adds → `Len()==1`; **0** same-key violations against **21,940** for a plain channel |
| 05 | [Forget Is Not Delete](05-workers/index.html) | Retry ceiling reached at failure **#19**, then 16m40s forever; `Forget` without `Done` stalls an object permanently |

Those `.html` links open the pages if you have the repository checked out locally. On
GitHub they will show you markup — use the site link above instead.

**Start at chapter 00** if you have not built a controller before; it defines every term
the rest of the set uses and contains no code at all.

## Running the demos

One Go module at this directory. **No cluster required** — informers run against
`k8s.io/client-go/kubernetes/fake`, and both FIFO types are driven directly.

```sh
go run ./01-level-triggered/demos/event-collapse
go run ./02-informers/demos/fifo-ordering
go run ./02-informers/demos/fifo-lost-deletes
go run ./02-informers/demos/gate-locked
go run ./02-informers/demos/store-before-notify
go run ./03-listers/demos/cache-vs-apiserver
go run ./03-listers/demos/stale-cache
go run ./03-listers/demos/resync-replay
go run ./04-workqueue/demos/dedup
go run -race ./04-workqueue/demos/serialize
go run ./04-workqueue/demos/serialize -naive     # CONTROL — expected to FAIL
go run ./05-workers/demos/backoff
go run ./05-workers/demos/forget-vs-done
go run ./05-workers/demos/terminal-error
```

The `-naive` control matters: a detector reporting zero violations proves nothing until
you can make it fire. It reports **21,940**.

One further program is in the tree but deliberately absent from that list:

```sh
go run ./03-listers/demos/read-your-write   # DEMOTED — see correction 3 below
```

It measures read-after-write staleness and reports 0% across 200 trials, because the
in-process fake clientset is too fast for the window to open. It is kept because a
negative result is worth showing, not because it demonstrates a chapter claim.

Each chapter's `demos/README.md` maps demos to figures, separates durable claims from
run-specific numbers, and lists the traps hit while building it.

## Corrections this set made to its own source material

[`research-note.md`](research-note.md) was written from source reading. Executing it
changed three things:

1. **DeltaFIFO does not drop ordinary deltas.** It *groups* them per key — six in, six
   out. The note's "collapsed multiple deltas per key" overstated it. The real lossy
   cases are narrow: a delete of an object absent from `knownObjects`, and consecutive
   duplicate deletions. (Ch. 02 §02–03)
2. **The fake clientset never sets `resourceVersion`.** A first-pass measurement built
   on comparing it was vacuously true — both sides parsed to zero — and had to be redone
   against the data payload. (Ch. 02 §05)
3. **Read-after-write staleness is not reproducible on a fake clientset** — it measured
   0% across 200 trials. The structural decoupling is shown deterministically instead.
   (Ch. 03 §02)

## Conventions

Colour carries meaning consistently in every diagram:

- **green** in dark mode, **blue** in light mode: level / current state / the cache (what survives)
- **rust** or **red**: edge / event payload / what is discarded
- **gold** or **ochre**: the `namespace/name` key
- **azure** or **black**: structure

Evidence is labelled by rung: **rung 1** executed, **rung 2** read from the pinned
module cache, **rung 3** official docs, **rung 4** explicitly unverified.

## Related

- [`../kubelet-checkpoint`](../kubelet-checkpoint) — the other topic in this repository,
  on container checkpointing. Same conventions, same stylesheet.

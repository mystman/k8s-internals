# k8s-internals

Kubernetes subsystems taken apart chapter by chapter, with every claim labelled by how
it was established rather than asserted from memory.

**Read the chapters:** <https://mystman.github.io/k8s-internals/>
(the `.html` files in this repository are pages, not source: GitHub will show you the
markup, the link above shows you the page)

## Topics

| Topic | Chapters | About |
|---|---|---|
| [controller-runtime-events](controller-runtime-events/) | 6 | Informers, listers, the workqueue and the workers: why controllers are level-triggered, not edge-triggered |
| [kubelet-checkpoint](kubelet-checkpoint/) | 7 | What a container checkpoint captures, what comes back, and the verb that does not exist |

Each topic opens with a no-code orientation chapter (`00-orientation/`) that defines
every term the rest of the set uses.

## How claims are labelled

| Rung | Means | What you can do with it |
|---|---|---|
| **1** | Ran it | Re-run the demo and compare: the command is printed under the output |
| **2** | Read the source | Follow the file and line reference into the pinned version |
| **3** | Official documentation | Follow the link; the date it was checked is on the page |
| **4** | Could not verify | Treat as an open question, not a fact |

Timings, counts and ratios came out of the machines named in each topic's README. The
*shape* of a result is the durable claim; exact figures will differ on your hardware.
Every `demos/README.md` separates the two explicitly.

## Layout

```
<topic>/
├── index.html            topic contents page
├── README.md             this view — chapters, how to run things
├── research-note.md      the dated factual base the chapters were built from
├── NN-<chapter>/
│   ├── index.html        the chapter
│   └── demos/            runnable programs, where the chapter has them
└── go.mod               one module per topic
```

## Running the code

The two topics have very different requirements, because the subjects do.

- **controller-runtime-events** needs no cluster. Informers run against
  `k8s.io/client-go/kubernetes/fake`. `go run` and you have the numbers.
- **kubelet-checkpoint** needs a Linux node with CRI-O and CRIU. containerd does not
  implement the CRI checkpoint call, so kind and most managed clusters cannot serve it.
  `lab/provision-node.sh` builds the node from scratch.

See each topic's README for the commands.

## Licence

Apache-2.0. See [LICENSE](LICENSE).

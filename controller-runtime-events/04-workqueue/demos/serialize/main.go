// "no two goroutines will work on the same item at the same time" — tested by
// hammering a queue with many producers and many workers, and flagging any
// moment two workers hold the same key.
package main

import (
	"flag"
	"fmt"
	"sync"
	"sync/atomic"
	"time"

	"k8s.io/client-go/util/workqueue"
)

const (
	workers   = 16
	keys      = 64
	producers = 8
	perProd   = 40000
)

var naive = flag.Bool("naive", false,
	"CONTROL: replace the workqueue with a plain buffered channel, which has no "+
		"dirty/processing sets. Expected to report violations, proving the detector works.")

func main() {
	flag.Parse()
	q := workqueue.NewTyped[string]()
	ch := make(chan string, 1<<20)
	get := func() (string, bool) {
		if *naive {
			k, ok := <-ch
			return k, !ok
		}
		return q.Get()
	}
	add := func(k string) {
		if *naive {
			ch <- k
			return
		}
		q.Add(k)
	}
	done := func(k string) {
		if !*naive {
			q.Done(k)
		}
	}
	pending := func() int {
		if *naive {
			return len(ch)
		}
		return q.Len()
	}
	shutdown := func() {
		if *naive {
			close(ch)
			return
		}
		q.ShutDown()
	}

	var mu sync.Mutex
	inFlight := map[string]int{}
	var violations, reconciles, adds int64
	maxConcurrent := 0

	var wg sync.WaitGroup
	for w := 0; w < workers; w++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			for {
				key, shut := get()
				if shut {
					return
				}
				mu.Lock()
				inFlight[key]++
				if inFlight[key] > 1 {
					atomic.AddInt64(&violations, 1)
				}
				if len(inFlight) > maxConcurrent {
					maxConcurrent = len(inFlight)
				}
				mu.Unlock()

				atomic.AddInt64(&reconciles, 1)
				time.Sleep(20 * time.Microsecond) // hold it long enough to overlap

				mu.Lock()
				inFlight[key]--
				if inFlight[key] == 0 {
					delete(inFlight, key)
				}
				mu.Unlock()
				done(key)
			}
		}()
	}

	var pwg sync.WaitGroup
	start := time.Now()
	for p := 0; p < producers; p++ {
		pwg.Add(1)
		go func(p int) {
			defer pwg.Done()
			for i := 0; i < perProd; i++ {
				add(fmt.Sprintf("ns/obj-%d", i%keys))
				atomic.AddInt64(&adds, 1)
			}
		}(p)
	}
	pwg.Wait()
	for pending() > 0 {
		time.Sleep(5 * time.Millisecond)
	}
	shutdown()
	wg.Wait()
	dur := time.Since(start)

	a, r, v := atomic.LoadInt64(&adds), atomic.LoadInt64(&reconciles), atomic.LoadInt64(&violations)
	fmt.Printf("queue implementation            : %s\n", map[bool]string{true: "plain channel (CONTROL, expected to fail)", false: "client-go workqueue"}[*naive])
	fmt.Printf("workers                         : %d\n", workers)
	fmt.Printf("distinct keys                   : %d\n", keys)
	fmt.Printf("Add() calls from %d producers    : %d\n", producers, a)
	fmt.Printf("reconciles actually executed    : %d\n", r)
	fmt.Printf("collapse ratio                  : %.1fx\n", float64(a)/float64(r))
	fmt.Printf("max distinct keys in flight     : %d  (workers=%d)\n", maxConcurrent, workers)
	fmt.Printf("SAME-KEY CONCURRENCY VIOLATIONS : %d   <- must be 0\n", v)
	fmt.Printf("elapsed                         : %v\n", dur.Round(time.Millisecond))
}

// Two claims about the workqueue's dirty/processing sets, measured:
//
//	A. N Add()s of one key collapse to a single queue entry
//	B. adds arriving while a worker holds the key are absorbed into `dirty`
//	   and become exactly ONE new entry when Done() is called
package main

import (
	"fmt"
	"sync"
	"time"

	"k8s.io/client-go/util/workqueue"
)

func main() {
	// ---- A ----
	q := workqueue.NewTyped[string]()
	const n = 100000
	for i := 0; i < n; i++ {
		q.Add("default/target")
	}
	fmt.Printf("A. Add(\"default/target\") x %d\n", n)
	fmt.Printf("   queue Len() = %d\n\n", q.Len())
	q.ShutDown()

	// ---- B ----
	q2 := workqueue.NewTyped[string]()
	q2.Add("default/target")

	var wg sync.WaitGroup
	held := make(chan struct{})
	release := make(chan struct{})
	var duringLen, afterDoneLen, secondGetCount int

	wg.Add(1)
	go func() {
		defer wg.Done()
		key, _ := q2.Get() // worker now HOLDS the key (it is in `processing`)
		close(held)
		<-release
		duringLen = q2.Len() // 200 adds have arrived by now
		q2.Done(key)
		afterDoneLen = q2.Len()
		// drain whatever Done() re-queued
		for {
			k, shut := q2.Get()
			if shut {
				return
			}
			secondGetCount++
			q2.Done(k)
			if q2.Len() == 0 {
				q2.ShutDown()
			}
		}
	}()

	<-held
	for i := 0; i < 200; i++ {
		q2.Add("default/target") // same key, while it is being processed
	}
	lenWhileProcessing := q2.Len()
	close(release)
	time.Sleep(50 * time.Millisecond)
	wg.Wait()

	fmt.Println("B. one worker holds the key, then 200 more Add()s arrive")
	fmt.Printf("   Len() while key is held, after 200 adds : %d   <- adds went to `dirty`, not the queue\n", lenWhileProcessing)
	fmt.Printf("   Len() observed by the worker before Done: %d\n", duringLen)
	fmt.Printf("   Len() immediately after Done()          : %d   <- Done() re-queued it, once\n", afterDoneLen)
	fmt.Printf("   further Get()s needed to drain          : %d   <- 200 adds produced exactly this many reconciles\n", secondGetCount)
}

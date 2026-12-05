// Forget and Done do different jobs. Getting them confused produces an object
// that silently stops being reconciled, with no error anywhere.
package main

import (
	"fmt"
	"time"

	"k8s.io/client-go/util/workqueue"
)

// try to Get with a timeout, so a permanently-stuck queue does not hang the demo
func getWithTimeout(q workqueue.TypedRateLimitingInterface[string], d time.Duration) (string, bool) {
	type res struct {
		k    string
		shut bool
	}
	ch := make(chan res, 1)
	go func() {
		k, s := q.Get()
		ch <- res{k, s}
	}()
	select {
	case r := <-ch:
		return r.k, true
	case <-time.After(d):
		return "", false
	}
}

func main() {
	fmt.Println("1. Forget() does not remove anything from the queue")
	q := workqueue.NewTypedRateLimitingQueue(workqueue.DefaultTypedControllerRateLimiter[string]())
	q.Add("a")
	fmt.Printf("   after Add(\"a\")            Len()=%d\n", q.Len())
	q.Forget("a")
	fmt.Printf("   after Forget(\"a\")         Len()=%d   <- still queued\n", q.Len())
	k, _ := q.Get()
	q.Done(k)
	fmt.Printf("   after Get()+Done()        Len()=%d\n\n", q.Len())

	fmt.Println("2. CORRECT: Get -> Forget -> Done. The key can be processed again.")
	q2 := workqueue.NewTypedRateLimitingQueue(workqueue.DefaultTypedControllerRateLimiter[string]())
	q2.Add("obj")
	k2, _ := q2.Get()
	q2.Forget(k2)
	q2.Done(k2)
	q2.Add("obj")
	if got, ok := getWithTimeout(q2, 300*time.Millisecond); ok {
		fmt.Printf("   re-added and retrieved: %q  <- healthy\n\n", got)
		q2.Done(got)
	} else {
		fmt.Printf("   re-added but NEVER retrieved\n\n")
	}

	fmt.Println("3. BUG: Get -> Forget, but Done() is never called.")
	q3 := workqueue.NewTypedRateLimitingQueue(workqueue.DefaultTypedControllerRateLimiter[string]())
	q3.Add("obj")
	k3, _ := q3.Get()
	q3.Forget(k3) // resets the rate limiter... and nothing else
	// no Done() — the key stays in `processing` forever

	for i := 0; i < 100; i++ {
		q3.Add("obj") // 100 more change events for this object
	}
	fmt.Printf("   100 further Add(\"obj\") calls, then Len()=%d\n", q3.Len())
	if got, ok := getWithTimeout(q3, 500*time.Millisecond); ok {
		fmt.Printf("   retrieved: %q\n", got)
	} else {
		fmt.Printf("   Get() timed out after 500ms: the key is NEVER returned again\n")
		fmt.Printf("   => this object has silently stopped reconciling. No error. No log.\n")
	}
}

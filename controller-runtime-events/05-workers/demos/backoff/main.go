// The retry curve a failing reconciler actually experiences, and what Forget does to it.
// controller-runtime's default WITH the priority queue (the default) is
// NewTypedItemExponentialFailureRateLimiter(5ms, 1000s).
package main

import (
	"fmt"
	"time"

	"k8s.io/client-go/util/workqueue"
)

func main() {
	rl := workqueue.NewTypedItemExponentialFailureRateLimiter[string](5*time.Millisecond, 1000*time.Second)

	fmt.Println("controller-runtime default with priority queue: exponential 5ms -> 1000s")
	fmt.Printf("%-10s %14s %16s\n", "failure", "delay", "cumulative")
	var cum time.Duration
	capped := -1
	for i := 1; i <= 22; i++ {
		d := rl.When("default/broken")
		cum += d
		if d >= 1000*time.Second && capped < 0 {
			capped = i
		}
		if i <= 12 || i%2 == 0 || d >= 1000*time.Second {
			fmt.Printf("%-10d %14v %16v\n", i, d, cum.Round(time.Second))
		}
	}
	fmt.Printf("\nrequeues recorded for this key : %d\n", rl.NumRequeues("default/broken"))
	fmt.Printf("first failure hitting the 1000s cap: #%d\n", capped)

	// Forget resets the counter
	next := rl.When("default/broken")
	rl.Forget("default/broken")
	after := rl.When("default/broken")
	fmt.Printf("\ndelay before Forget()          : %v\n", next)
	fmt.Printf("delay after  Forget()          : %v   <- counter reset\n", after)
	fmt.Printf("requeues after Forget()+When() : %d\n", rl.NumRequeues("default/broken"))

	// the other default: what you get WITHOUT the priority queue
	fmt.Println("\n--- DefaultTypedControllerRateLimiter (priority queue disabled) ---")
	d2 := workqueue.DefaultTypedControllerRateLimiter[string]()
	for i := 1; i <= 6; i++ {
		fmt.Printf("failure %d: %v\n", i, d2.When("default/other"))
	}
}

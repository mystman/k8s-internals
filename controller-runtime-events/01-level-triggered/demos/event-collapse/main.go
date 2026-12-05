// Demonstrates the level-triggered payoff: a burst of N updates produces far
// fewer reconciles than events, the reconciler never observes most intermediate
// values, and it still converges on the correct final state.
package main

import (
	"context"
	"flag"
	"fmt"
	"sync"
	"sync/atomic"
	"time"

	corev1 "k8s.io/api/core/v1"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/client-go/informers"
	"k8s.io/client-go/kubernetes/fake"
	"k8s.io/client-go/tools/cache"
	"k8s.io/client-go/util/workqueue"
)

var (
	updates       = flag.Int("updates", 200, "number of writes to issue")
	updateGap     = flag.Duration("gap", time.Millisecond, "delay between writes")
	reconcileCost = flag.Duration("cost", 20*time.Millisecond, "simulated reconcile duration")
	terse         = flag.Bool("terse", false, "one-line output for sweeps")
)

func main() {
	flag.Parse()
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()

	cs := fake.NewClientset(&corev1.ConfigMap{
		ObjectMeta: metav1.ObjectMeta{Name: "target", Namespace: "default"},
		Data:       map[string]string{"n": "0"},
	})

	factory := informers.NewSharedInformerFactory(cs, 0)
	cmInformer := factory.Core().V1().ConfigMaps()
	lister := cmInformer.Lister()

	q := workqueue.NewTypedRateLimitingQueue(
		workqueue.DefaultTypedControllerRateLimiter[string]())

	var eventsDelivered, addsCalled int64

	cmInformer.Informer().AddEventHandler(cache.ResourceEventHandlerFuncs{
		UpdateFunc: func(_, newObj interface{}) {
			atomic.AddInt64(&eventsDelivered, 1)
			key, err := cache.MetaNamespaceKeyFunc(newObj)
			if err != nil {
				return
			}
			atomic.AddInt64(&addsCalled, 1)
			q.Add(key) // only the key. the object is discarded here.
		},
	})

	factory.Start(ctx.Done())
	factory.WaitForCacheSync(ctx.Done())

	var (
		mu       sync.Mutex
		observed []string
		wg       sync.WaitGroup
	)
	wg.Add(1)
	go func() {
		defer wg.Done()
		for {
			key, shutdown := q.Get()
			if shutdown {
				return
			}
			// A reconcile: read CURRENT state from the cache, not from the event.
			ns, name, _ := cache.SplitMetaNamespaceKey(key)
			cm, err := lister.ConfigMaps(ns).Get(name)
			if err == nil {
				mu.Lock()
				observed = append(observed, cm.Data["n"])
				mu.Unlock()
			}
			time.Sleep(*reconcileCost) // simulate real work
			q.Forget(key)
			q.Done(key)
		}
	}()

	start := time.Now()
	for i := 1; i <= *updates; i++ {
		cm, err := cs.CoreV1().ConfigMaps("default").Get(ctx, "target", metav1.GetOptions{})
		if err != nil {
			panic(err)
		}
		cm.Data["n"] = fmt.Sprintf("%d", i)
		if _, err := cs.CoreV1().ConfigMaps("default").Update(ctx, cm, metav1.UpdateOptions{}); err != nil {
			panic(err)
		}
		time.Sleep(*updateGap)
	}
	writeWindow := time.Since(start)

	// Let the queue drain.
	for {
		time.Sleep(50 * time.Millisecond)
		if q.Len() == 0 {
			time.Sleep(2 * *reconcileCost)
			if q.Len() == 0 {
				break
			}
		}
	}
	q.ShutDown()
	wg.Wait()

	mu.Lock()
	defer mu.Unlock()

	if *terse {
		fmt.Printf("%-7v %8d %8d %9.1fx %10d\n", *reconcileCost, *updates,
			len(observed), float64(atomic.LoadInt64(&addsCalled))/float64(len(observed)),
			*updates-len(observed))
		return
	}
	fmt.Printf("writes issued        : %d over %v\n", *updates, writeWindow.Round(time.Millisecond))
	fmt.Printf("events delivered     : %d\n", atomic.LoadInt64(&eventsDelivered))
	fmt.Printf("keys Add()ed         : %d\n", atomic.LoadInt64(&addsCalled))
	fmt.Printf("reconciles executed  : %d\n", len(observed))
	fmt.Printf("collapse ratio       : %.1fx\n", float64(atomic.LoadInt64(&addsCalled))/float64(len(observed)))
	fmt.Printf("values observed      : %v\n", observed)
	fmt.Printf("final value in cache : %s\n", observed[len(observed)-1])
	fmt.Printf("intermediate values never observed: %d of %d\n",
		*updates-len(observed), *updates)
}

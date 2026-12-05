// Tests the ordering guarantee in processDeltas: is the Indexer already updated
// by the time an event handler runs? The handler reads the cache and compares
// resourceVersions against the object it was handed.
package main

import (
	"context"
	"fmt"
	"strconv"
	"sync"
	"time"

	corev1 "k8s.io/api/core/v1"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/client-go/informers"
	"k8s.io/client-go/kubernetes/fake"
	"k8s.io/client-go/tools/cache"
)

func main() {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	cs := fake.NewClientset(&corev1.ConfigMap{
		ObjectMeta: metav1.ObjectMeta{Name: "t", Namespace: "default"},
		Data:       map[string]string{"n": "0"},
	})
	f := informers.NewSharedInformerFactory(cs, 0)
	inf := f.Core().V1().ConfigMaps()
	lister := inf.Lister()

	var mu sync.Mutex
	var handled, cacheHit, cacheMiss, stale, fresher, nonzero, maxSeen int

	// NOTE: the fake clientset does not maintain resourceVersion (it stays ""),
	// so the monotonically increasing data payload is the only usable discriminator.
	check := func(obj interface{}) {
		evt := obj.(*corev1.ConfigMap)
		got, err := lister.ConfigMaps("default").Get("t")
		mu.Lock()
		defer mu.Unlock()
		handled++
		if err != nil {
			cacheMiss++
			return
		}
		cacheHit++
		e, _ := strconv.Atoi(evt.Data["n"])
		g, _ := strconv.Atoi(got.Data["n"])
		if e > 0 {
			nonzero++
		}
		if e > maxSeen {
			maxSeen = e
		}
		if g < e {
			stale++
		} else if g > e {
			fresher++
		}
	}
	inf.Informer().AddEventHandler(cache.ResourceEventHandlerFuncs{
		AddFunc:    func(o interface{}) { check(o) },
		UpdateFunc: func(_, o interface{}) { check(o) },
	})
	f.Start(ctx.Done())
	f.WaitForCacheSync(ctx.Done())

	for i := 1; i <= 100; i++ {
		c, _ := cs.CoreV1().ConfigMaps("default").Get(ctx, "t", metav1.GetOptions{})
		c.Data["n"] = strconv.Itoa(i)
		_, _ = cs.CoreV1().ConfigMaps("default").Update(ctx, c, metav1.UpdateOptions{})
		time.Sleep(time.Millisecond)
	}
	time.Sleep(300 * time.Millisecond)

	mu.Lock()
	defer mu.Unlock()
	fmt.Printf("handler invocations         : %d\n", handled)
	fmt.Printf("cache HIT at handler time   : %d\n", cacheHit)
	fmt.Printf("cache MISS at handler time  : %d\n", cacheMiss)
	fmt.Printf("cache STALE (data older than evt): %d   <- must be 0\n", stale)
	fmt.Printf("cache already FRESHER (ahead)   : %d\n", fresher)
	fmt.Printf("\n-- proof the comparison has teeth --\n")
	fmt.Printf("events carrying a parsed value > 0 : %d\n", nonzero)
	fmt.Printf("highest value seen by a handler    : %d\n", maxSeen)
}

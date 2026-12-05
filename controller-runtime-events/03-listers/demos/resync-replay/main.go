// Two claims about resync, tested:
//
//	(1) a resync delivers OnUpdate with old and new being the SAME object
//	(2) GenerationChangedPredicate therefore discards every resync event
package main

import (
	"context"
	"fmt"
	"sync"
	"time"

	corev1 "k8s.io/api/core/v1"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/client-go/informers"
	"k8s.io/client-go/kubernetes/fake"
	"k8s.io/client-go/tools/cache"
	"sigs.k8s.io/controller-runtime/pkg/event"
	"sigs.k8s.io/controller-runtime/pkg/predicate"
)

func main() {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	cs := fake.NewClientset(&corev1.ConfigMap{
		ObjectMeta: metav1.ObjectMeta{Name: "t", Namespace: "default", Generation: 7},
		Data:       map[string]string{"n": "0"},
	})

	const resync = 1 * time.Second // client-go enforces a 1s minimum; asking for less logs a warning and is rounded up
	f := informers.NewSharedInformerFactory(cs, resync)
	inf := f.Core().V1().ConfigMaps()

	var mu sync.Mutex
	var updates, sameRV, sameptr, realChanges int

	inf.Informer().AddEventHandler(cache.ResourceEventHandlerFuncs{
		UpdateFunc: func(o, n interface{}) {
			old := o.(*corev1.ConfigMap)
			nw := n.(*corev1.ConfigMap)
			mu.Lock()
			defer mu.Unlock()
			updates++
			// the fake clientset never sets resourceVersion, so compare payload
			if old.Data["n"] == nw.Data["n"] {
				sameRV++
				if old == nw {
					sameptr++
				}
			} else {
				realChanges++
			}
		},
	})
	f.Start(ctx.Done())
	f.WaitForCacheSync(ctx.Done())

	// one genuine change, then sit still through several resync periods
	cur, _ := cs.CoreV1().ConfigMaps("default").Get(ctx, "t", metav1.GetOptions{})
	cur.Data["n"] = "1"
	_, _ = cs.CoreV1().ConfigMaps("default").Update(ctx, cur, metav1.UpdateOptions{})
	time.Sleep(3*resync + 500*time.Millisecond)

	mu.Lock()
	fmt.Printf("resync period                      : %v\n", resync)
	fmt.Printf("OnUpdate invocations               : %d\n", updates)
	fmt.Printf("  ... with a genuine payload change: %d\n", realChanges)
	fmt.Printf("  ... with old payload == new      : %d   <- resync replays\n", sameRV)
	fmt.Printf("  ... where old and new are the SAME pointer: %d\n", sameptr)
	mu.Unlock()

	// (2) what GenerationChangedPredicate does with such an event
	obj := &corev1.ConfigMap{ObjectMeta: metav1.ObjectMeta{
		Name: "t", Namespace: "default", Generation: 7, ResourceVersion: "99"}}
	p := predicate.GenerationChangedPredicate{}
	resyncEvt := event.UpdateEvent{ObjectOld: obj, ObjectNew: obj}
	changed := obj.DeepCopy()
	changed.Generation = 8
	realEvt := event.UpdateEvent{ObjectOld: obj, ObjectNew: changed}

	fmt.Printf("\nGenerationChangedPredicate.Update(resync event, old==new) = %v   <- filtered out\n",
		p.Update(resyncEvt))
	fmt.Printf("GenerationChangedPredicate.Update(real change, gen 7->8)  = %v\n",
		p.Update(realEvt))
}

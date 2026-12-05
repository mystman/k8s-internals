// Writes do not travel through the cache. Stop the watch, write, and the cache
// stays at the old value indefinitely while the API server holds the new one.
// This is the structural fact behind cache staleness, made deterministic.
package main

import (
	"context"
	"fmt"
	"time"

	corev1 "k8s.io/api/core/v1"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/client-go/informers"
	"k8s.io/client-go/kubernetes/fake"
)

func main() {
	ctx := context.Background()
	cs := fake.NewClientset(&corev1.ConfigMap{
		ObjectMeta: metav1.ObjectMeta{Name: "t", Namespace: "default"},
		Data:       map[string]string{"n": "original"},
	})

	informerCtx, stopWatch := context.WithCancel(ctx)
	f := informers.NewSharedInformerFactory(cs, 0)
	inf := f.Core().V1().ConfigMaps()
	lister := inf.Lister()
	f.Start(informerCtx.Done())
	f.WaitForCacheSync(informerCtx.Done())
	time.Sleep(150 * time.Millisecond)

	show := func(label string) {
		fromCache, _ := lister.ConfigMaps("default").Get("t")
		fromAPI, _ := cs.CoreV1().ConfigMaps("default").Get(ctx, "t", metav1.GetOptions{})
		fmt.Printf("%-34s cache=%-10s api-server=%-10s %s\n",
			label, fromCache.Data["n"], fromAPI.Data["n"],
			map[bool]string{true: "AGREE", false: "*** DIVERGED ***"}[fromCache.Data["n"] == fromAPI.Data["n"]])
	}

	show("after initial sync")

	fmt.Println("\n-> stopping the watch (simulates a dropped connection / partition)")
	stopWatch()
	time.Sleep(200 * time.Millisecond)

	cur, _ := cs.CoreV1().ConfigMaps("default").Get(ctx, "t", metav1.GetOptions{})
	cur.Data["n"] = "updated"
	if _, err := cs.CoreV1().ConfigMaps("default").Update(ctx, cur, metav1.UpdateOptions{}); err != nil {
		panic(err)
	}
	fmt.Println("-> Update() returned successfully")
	fmt.Println()

	for _, d := range []time.Duration{0, 100 * time.Millisecond, time.Second} {
		time.Sleep(d)
		show(fmt.Sprintf("t+%v after the write", d))
	}
	fmt.Println("\nThe write succeeded. The cache never learned about it, because the")
	fmt.Println("only path from a write back into the cache is the watch stream.")
}

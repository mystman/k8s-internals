// The fake clientset records every API action. This counts what 2000 reads cost
// through a Lister (local cache) versus straight through the typed client.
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

const reads = 2000

func main() {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()

	objs := []runtimeObj{}
	_ = objs
	var seed []interface{}
	_ = seed
	cs := fake.NewClientset(&corev1.ConfigMap{
		ObjectMeta: metav1.ObjectMeta{Name: "t", Namespace: "default"},
		Data:       map[string]string{"n": "0"},
	})
	f := informers.NewSharedInformerFactory(cs, 0)
	inf := f.Core().V1().ConfigMaps()
	lister := inf.Lister()
	f.Start(ctx.Done())
	f.WaitForCacheSync(ctx.Done())

	// the watch registers asynchronously after WaitForCacheSync returns; let it
	// settle so it is not miscounted against the read loop below.
	time.Sleep(250 * time.Millisecond)
	base := len(cs.Actions())
	fmt.Printf("API actions after informer startup, settled: %d\n", base)
	for _, a := range cs.Actions() {
		fmt.Printf("   %s %s\n", a.GetVerb(), a.GetResource().Resource)
	}

	// ---- reads through the Lister ----
	t0 := time.Now()
	for i := 0; i < reads; i++ {
		if _, err := lister.ConfigMaps("default").Get("t"); err != nil {
			panic(err)
		}
	}
	listerDur := time.Since(t0)
	listerActions := len(cs.Actions()) - base
	if listerActions != 0 {
		fmt.Println("unexpected actions during lister loop:")
		for _, a := range cs.Actions()[base:] {
			fmt.Printf("   %s %s\n", a.GetVerb(), a.GetResource().Resource)
		}
	}

	// ---- the same reads through the typed client ----
	t1 := time.Now()
	for i := 0; i < reads; i++ {
		if _, err := cs.CoreV1().ConfigMaps("default").Get(ctx, "t", metav1.GetOptions{}); err != nil {
			panic(err)
		}
	}
	clientDur := time.Since(t1)
	clientActions := len(cs.Actions()) - base - listerActions

	fmt.Printf("\n%-26s %10s %14s %14s\n", "", "reads", "API actions", "total time")
	fmt.Printf("%-26s %10d %14d %14v\n", "Lister (local cache)", reads, listerActions, listerDur.Round(time.Microsecond))
	fmt.Printf("%-26s %10d %14d %14v\n", "typed client (API server)", reads, clientActions, clientDur.Round(time.Microsecond))
	fmt.Printf("\nper-read: lister %v   client %v   ratio %.0fx\n",
		(listerDur / reads).Round(time.Nanosecond),
		(clientDur / reads).Round(time.Nanosecond),
		float64(clientDur)/float64(listerDur))
}

type runtimeObj = interface{}

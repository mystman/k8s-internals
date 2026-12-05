// Writes go to the API server; the cache learns about them over the watch.
// This measures the gap: after Update() returns, how long until the Lister sees it,
// and how often does an immediate read return the OLD value?
package main

import (
	"context"
	"fmt"
	"sort"
	"strconv"
	"time"

	corev1 "k8s.io/api/core/v1"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/client-go/informers"
	"k8s.io/client-go/kubernetes/fake"
)

const trials = 200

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
	f.Start(ctx.Done())
	f.WaitForCacheSync(ctx.Done())
	time.Sleep(200 * time.Millisecond)

	var delays []time.Duration
	staleImmediately := 0

	for i := 1; i <= trials; i++ {
		cur, _ := cs.CoreV1().ConfigMaps("default").Get(ctx, "t", metav1.GetOptions{})
		cur.Data["n"] = strconv.Itoa(i)
		wrote, err := cs.CoreV1().ConfigMaps("default").Update(ctx, cur, metav1.UpdateOptions{})
		if err != nil {
			panic(err)
		}
		wroteRV, _ := strconv.Atoi(wrote.ResourceVersion)
		t0 := time.Now()

		// the read a reconciler would do immediately after writing
		if got, err := lister.ConfigMaps("default").Get("t"); err == nil {
			if rv, _ := strconv.Atoi(got.ResourceVersion); rv < wroteRV {
				staleImmediately++
			}
		}
		// now wait for the cache to catch up
		for {
			got, err := lister.ConfigMaps("default").Get("t")
			if err == nil {
				if rv, _ := strconv.Atoi(got.ResourceVersion); rv >= wroteRV {
					break
				}
			}
			if time.Since(t0) > 2*time.Second {
				break
			}
		}
		delays = append(delays, time.Since(t0))
		time.Sleep(2 * time.Millisecond)
	}

	sort.Slice(delays, func(i, j int) bool { return delays[i] < delays[j] })
	p := func(q float64) time.Duration { return delays[int(float64(len(delays)-1)*q)] }
	fmt.Printf("trials                              : %d\n", trials)
	fmt.Printf("read-after-write returned STALE     : %d  (%.0f%%)\n",
		staleImmediately, 100*float64(staleImmediately)/float64(trials))
	fmt.Printf("cache catch-up  min / p50 / p95 / max: %v / %v / %v / %v\n",
		delays[0].Round(time.Microsecond), p(.50).Round(time.Microsecond),
		p(.95).Round(time.Microsecond), delays[len(delays)-1].Round(time.Microsecond))
}

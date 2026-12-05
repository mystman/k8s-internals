// Drives a DeltaFIFO and a RealFIFO with the IDENTICAL event sequence and prints
// what each one yields on drain: how many Pops, in what order, and whether a
// create-then-delete pair survives.
package main

import (
	"fmt"

	corev1 "k8s.io/api/core/v1"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/client-go/tools/cache"
)

func cm(name, rv string) *corev1.ConfigMap {
	return &corev1.ConfigMap{ObjectMeta: metav1.ObjectMeta{
		Name: name, Namespace: "default", ResourceVersion: rv}}
}

type queue interface {
	Add(interface{}) error
	Update(interface{}) error
	Delete(interface{}) error
	Pop(cache.PopProcessFunc) (interface{}, error)
	Close()
}

// the identical sequence applied to both queues
func drive(q queue, known cache.Store) {
	steps := []struct {
		op  string
		obj *corev1.ConfigMap
	}{
		{"add", cm("alpha", "1")},
		{"add", cm("beta", "1")},
		{"update", cm("alpha", "2")},
		{"update", cm("beta", "2")},
		{"add", cm("gamma", "1")},
		{"delete", cm("gamma", "1")},
	}
	for _, s := range steps {
		switch s.op {
		case "add":
			_ = known.Add(s.obj)
			_ = q.Add(s.obj)
		case "update":
			_ = known.Update(s.obj)
			_ = q.Update(s.obj)
		case "delete":
			_ = known.Delete(s.obj)
			_ = q.Delete(s.obj)
		}
	}
}

func drain(label string, q queue) {
	fmt.Printf("\n%s\n", label)
	pops := 0
	deltas := 0
	q.Close() // so Pop returns ErrFIFOClosed once drained instead of blocking
	for {
		_, err := q.Pop(func(obj interface{}, isInitial bool) error {
			pops++
			ds, ok := obj.(cache.Deltas)
			if !ok {
				fmt.Printf("  pop %d: unexpected type %T\n", pops, obj)
				return nil
			}
			parts := ""
			for _, d := range ds {
				deltas++
				o := d.Object.(*corev1.ConfigMap)
				parts += fmt.Sprintf("[%s %s@rv%s] ", d.Type, o.Name, o.ResourceVersion)
			}
			fmt.Printf("  pop %d -> %d delta(s): %s\n", pops, len(ds), parts)
			return nil
		})
		if err != nil {
			break
		}
	}
	fmt.Printf("  TOTAL: %d Pop(s), %d delta(s)\n", pops, deltas)
}

func main() {
	fmt.Println("event sequence applied to BOTH queues, no Pop until fully queued:")
	fmt.Println("  add alpha@rv1, add beta@rv1, update alpha@rv2, update beta@rv2, add gamma@rv1, delete gamma")

	dKnown := cache.NewStore(cache.MetaNamespaceKeyFunc)
	d := cache.NewDeltaFIFOWithOptions(cache.DeltaFIFOOptions{
		KeyFunction: cache.MetaNamespaceKeyFunc, KnownObjects: dKnown,
		EmitDeltaTypeReplaced: true,
	})
	drive(d, dKnown)
	drain("DeltaFIFO  (pre-1.33 default):", d)

	rKnown := cache.NewStore(cache.MetaNamespaceKeyFunc)
	r := cache.NewRealFIFOWithOptions(cache.RealFIFOOptions{
		KeyFunction: cache.MetaNamespaceKeyFunc, KnownObjects: rKnown,
	})
	drive(r, rKnown)
	drain("RealFIFO   (default since 1.33, locked 1.36):", r)
}

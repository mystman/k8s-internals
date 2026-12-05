// Two cases where DeltaFIFO and RealFIFO differ in CONTENT, not just grouping:
//
//	(1) deleting an object the queue has never seen
//	(2) two consecutive deletions of the same object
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

type q interface {
	Add(interface{}) error
	Delete(interface{}) error
	Pop(cache.PopProcessFunc) (interface{}, error)
	Close()
}

func drain(q q) []string {
	var out []string
	q.Close()
	for {
		_, err := q.Pop(func(obj interface{}, _ bool) error {
			for _, d := range obj.(cache.Deltas) {
				o := d.Object.(*corev1.ConfigMap)
				out = append(out, fmt.Sprintf("%s %s", d.Type, o.Name))
			}
			return nil
		})
		if err != nil {
			return out
		}
	}
}

func newDelta(known cache.Store) *cache.DeltaFIFO {
	return cache.NewDeltaFIFOWithOptions(cache.DeltaFIFOOptions{
		KeyFunction: cache.MetaNamespaceKeyFunc, KnownObjects: known})
}
func newReal(known cache.Store) *cache.RealFIFO {
	return cache.NewRealFIFOWithOptions(cache.RealFIFOOptions{
		KeyFunction: cache.MetaNamespaceKeyFunc, KnownObjects: known})
}

func main() {
	ghost := cm("ghost", "1")

	fmt.Println("CASE 1 — Delete() an object that is in neither the queue nor knownObjects")
	fmt.Println("         (what a relist-while-deleted race produces)")
	ds, rs := cache.NewStore(cache.MetaNamespaceKeyFunc), cache.NewStore(cache.MetaNamespaceKeyFunc)
	d, r := newDelta(ds), newReal(rs)
	_ = d.Delete(ghost)
	_ = r.Delete(ghost)
	fmt.Printf("  DeltaFIFO yields: %v\n", drain(d))
	fmt.Printf("  RealFIFO  yields: %v\n", drain(r))

	fmt.Println("\nCASE 2 — Add() then Delete() twice (duplicate deletion report)")
	ds2, rs2 := cache.NewStore(cache.MetaNamespaceKeyFunc), cache.NewStore(cache.MetaNamespaceKeyFunc)
	d2, r2 := newDelta(ds2), newReal(rs2)
	obj := cm("twice", "1")
	for _, pair := range []struct {
		s cache.Store
		x q
	}{{ds2, d2}, {rs2, r2}} {
		_ = pair.s.Add(obj)
		_ = pair.x.Add(obj)
		_ = pair.x.Delete(obj)
		_ = pair.x.Delete(obj)
	}
	fmt.Printf("  DeltaFIFO yields: %v\n", drain(d2))
	fmt.Printf("  RealFIFO  yields: %v\n", drain(r2))
}

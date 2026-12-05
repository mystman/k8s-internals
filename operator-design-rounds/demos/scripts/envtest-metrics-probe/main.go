// Answers the stage-0 envtest-metrics question: does envtest's kube-apiserver expose
// /metrics — specifically the apiserver_cache_list_* family — to the client that
// envtest.Environment.Start() hands back?
package main

import (
	"context"
	"fmt"
	"os"
	"strings"

	corev1 "k8s.io/api/core/v1"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/client-go/kubernetes"
	"sigs.k8s.io/controller-runtime/pkg/envtest"
)

func main() {
	env := &envtest.Environment{}
	cfg, err := env.Start()
	if err != nil {
		fmt.Println("START FAILED:", err)
		os.Exit(1)
	}
	defer env.Stop()

	cs, err := kubernetes.NewForConfig(cfg)
	if err != nil {
		fmt.Println("CLIENT FAILED:", err)
		os.Exit(1)
	}

	ctx := context.Background()

	// version, so the baseline table records what actually answered
	if v, err := cs.Discovery().ServerVersion(); err == nil {
		fmt.Println("apiserver version:", v.GitVersion)
	}

	// apiserver_cache_list_* only increments once a LIST is served FROM THE WATCH
	// CACHE. resourceVersion="0" is what makes that happen; without it the list
	// goes to etcd and the counters stay at zero (or absent).
	for i := 0; i < 3; i++ {
		if _, err := cs.CoreV1().ConfigMaps("").List(ctx, metav1.ListOptions{ResourceVersion: "0"}); err != nil {
			fmt.Println("cached LIST failed:", err)
		}
		if _, err := cs.CoreV1().Pods("").List(ctx, metav1.ListOptions{ResourceVersion: "0"}); err != nil {
			fmt.Println("cached LIST failed:", err)
		}
	}
	// one uncached list too, for contrast
	_, _ = cs.CoreV1().Secrets("").List(ctx, metav1.ListOptions{})
	_ = corev1.Pod{}

	raw, err := cs.Discovery().RESTClient().Get().AbsPath("/metrics").DoRaw(ctx)
	if err != nil {
		fmt.Println("METRICS SCRAPE FAILED:", err)
		os.Exit(1)
	}
	fmt.Println("metrics scrape OK, bytes:", len(raw))

	body := string(raw)
	fmt.Println("--- lines matching apiserver_cache_list ---")
	n := 0
	for _, l := range strings.Split(body, "\n") {
		if strings.Contains(l, "apiserver_cache_list") {
			fmt.Println(l)
			n++
		}
	}
	fmt.Println("--- count:", n, "---")

	// corroborating families chapter 03 might lean on
	for _, fam := range []string{
		"apiserver_watch_cache_", "apiserver_request_total",
		"apiserver_response_sizes", "apiserver_storage_objects",
		"apiserver_selfrequest_total", "apiserver_cache_",
	} {
		c := strings.Count(body, "\n"+fam)
		fmt.Printf("family %-30s lines: %d\n", fam, c)
	}

	if err := os.WriteFile("/tmp/envtest-metrics-raw.txt", raw, 0o644); err != nil {
		fmt.Println("write raw failed:", err)
	} else {
		fmt.Println("raw metrics written to /tmp/envtest-metrics-raw.txt")
	}
}

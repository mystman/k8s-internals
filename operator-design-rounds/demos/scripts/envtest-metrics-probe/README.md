# envtest metrics probe — stage 0

Answers: *does envtest's API server expose `apiserver_cache_list_*` to the test client?*

```sh
export KUBEBUILDER_ASSETS="$(setup-envtest use 1.37.0 -p path)"
go run .                                  # main.go — default envtest
# then swap in main_show_hidden.go.txt as main.go and re-run for variant B
```

`main.go` does three things that matter:

1. It LISTs with `ResourceVersion: "0"`. Without that the list goes to etcd and no
   watch-cache counter moves, which would make an absent metric look like an
   authorization problem.
2. It scrapes `/metrics` through the same `rest.Config` envtest hands back, which is
   the actual question — not whether the endpoint exists, but whether the test client
   may read it.
3. `main_show_hidden.go.txt` repeats it with
   `--show-hidden-metrics-for-version=1.36` appended to the API server, which is what
   distinguishes *hidden* from *removed*.

Result and the source locators behind it: `../../output/stage-00-envtest-metrics.txt`.

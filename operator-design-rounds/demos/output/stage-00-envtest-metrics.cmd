# Stage 0, task 0.C — does envtest's kube-apiserver expose the watch-cache LIST
# counters to the client envtest.Environment.Start() hands back? The answer
# decides whether chapter 03 runs on the laptop or needs a cluster.
#
# Probe source: demos/scripts/envtest-metrics-probe/ (main.go, and the
# main_show_hidden.go.txt variant that distinguishes hidden from removed).
# Re-run on 2026-09-20 to produce this transcript; first run 2026-09-19.

export KUBEBUILDER_ASSETS="$(setup-envtest use 1.37.0 -p path)"

# variant A — default envtest
cd demos/scripts/envtest-metrics-probe && go run .

# variant B — the same probe with the API server told to serve hidden metrics
cp main_show_hidden.go.txt main.go && go run . ; git checkout main.go

# the two raw scrapes the runs leave behind
grep -E '^apiserver_storage_list_total\{' /tmp/envtest-metrics-raw.txt
grep -E '^# HELP apiserver_storage_list_total' /tmp/envtest-metrics-raw.txt

# the source locators quoted below, read in the module cache, not on the web
grep -n 'cache_list\|DeprecatedVersion' \
  "$(go env GOMODCACHE)/k8s.io/apiserver@v0.37.0/pkg/storage/cacher/metrics/metrics.go"
grep -n 'apiserver_storage_list' \
  "$(go env GOMODCACHE)/k8s.io/apiserver@v0.37.0/pkg/storage/metrics/metrics.go"
grep -n 'func shouldHide\|deprecationPeriodMinorVersions\|hiddenMinor' \
  "$(go env GOMODCACHE)/k8s.io/component-base@v0.37.0/metrics/registry.go"

// TerminalError is the escape hatch that stops a retry loop. This shows how the
// controller detects one, and that wrapping still works.
package main

import (
	"errors"
	"fmt"

	"sigs.k8s.io/controller-runtime/pkg/reconcile"
)

func main() {
	plain := errors.New("connection refused")
	terminal := reconcile.TerminalError(errors.New("spec.replicas must be >= 0"))
	wrapped := fmt.Errorf("reconciling widget: %w", terminal)

	// this is the exact test controller-runtime's reconcileHandler performs
	isTerminal := func(err error) bool {
		return errors.Is(err, reconcile.TerminalError(nil))
	}

	for _, tc := range []struct {
		name string
		err  error
	}{
		{"plain error", plain},
		{"TerminalError", terminal},
		{"TerminalError wrapped with %w", wrapped},
		{"nil", nil},
	} {
		fmt.Printf("%-32s errors.Is(err, TerminalError(nil)) = %-5v   requeued? %v\n",
			tc.name, isTerminal(tc.err), tc.err != nil && !isTerminal(tc.err))
	}

	fmt.Printf("\nTerminalError message : %v\n", terminal)
	fmt.Printf("Unwrap()              : %v\n", errors.Unwrap(terminal))
}

// InOrderInformers is GA and LockToDefault since 1.36. Can it still be disabled?
package main

import (
	"fmt"
	"os"

	"k8s.io/client-go/features"
)

func main() {
	fmt.Printf("KUBE_FEATURE_InOrderInformers env = %q\n", os.Getenv("KUBE_FEATURE_InOrderInformers"))
	defer func() {
		if r := recover(); r != nil {
			fmt.Printf("gate read PANICKED: %v\n", r)
			fmt.Println("=> the gate is locked; RealFIFO cannot be opted out of")
		}
	}()
	fmt.Printf("InOrderInformers enabled = %v\n", features.FeatureGates().Enabled(features.InOrderInformers))
}

package sandbox

import (
	"context"
	"testing"
)

func TestDockerRejectsInvalidSpec(t *testing.T) {
	d := &DockerDriver{}
	if _, err := d.Ensure(context.Background(), SandboxSpec{}); err == nil {
		t.Fatal("invalid spec allowed")
	}
	if err := d.Stop(context.Background(), ""); err == nil {
		t.Fatal("invalid account allowed")
	}
}

func TestBoundedTrialRuntime(t *testing.T) {
	d := DockerDriver{HostProvider: true, MemoryMB: 512}
	spec := SandboxSpec{MemoryLimitMB: 2048}
	args, err := d.runtimeOptions(&spec, "model.example")
	if err != nil || len(args) != 2 || args[1] != "model.example:host-gateway" || spec.MemoryLimitMB != 512 {
		t.Fatal("missing provider mapping or trial cap")
	}
	d.MemoryMB = 8192
	if _, err = d.runtimeOptions(&spec, "model.example"); err == nil {
		t.Fatal("must not raise cap")
	}
}

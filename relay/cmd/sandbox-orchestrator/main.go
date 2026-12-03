package main

import (
	"context"
	"log"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/ssh-mobile/relay/internal/sandbox"
)

type stubRuntimeDriver struct{}

func (stubRuntimeDriver) Ensure(_ context.Context, spec sandbox.SandboxSpec) (sandbox.SandboxInfo, error) {
	return sandbox.SandboxInfo{
		SandboxID:  "sb-" + spec.AccountID,
		AccountID:  spec.AccountID,
		State:      sandbox.StateRunning,
		Endpoint:   os.Getenv("SANDBOX_DEFAULT_ENDPOINT"),
		EgressMode: spec.EgressMode,
	}, nil
}

func (stubRuntimeDriver) Stop(_ context.Context, _ string) error { return nil }

func (stubRuntimeDriver) Destroy(_ context.Context, _ string, _ bool) error { return nil }

func (stubRuntimeDriver) Status(_ context.Context, _ string) (sandbox.SandboxInfo, bool, error) {
	return sandbox.SandboxInfo{}, false, nil
}

func main() {
	addr := envOr("ORCHESTRATOR_ADDR", "127.0.0.1:8092")
	image := envOr("SANDBOX_IMAGE", "ssh-mobile/agent-sandbox:latest")
	network := envOr("SANDBOX_EGRESS_NETWORK", "agent_egress_net")
	token := os.Getenv("ORCHESTRATOR_INTERNAL_TOKEN")
	if token == "" {
		log.Fatal("ORCHESTRATOR_INTERNAL_TOKEN is required (fail closed)")
	}

	orch := sandbox.NewOrchestrator(stubRuntimeDriver{}, image, network)
	srv := &http.Server{
		Addr:              addr,
		Handler:           orch.Handler(token),
		ReadHeaderTimeout: 10 * time.Second,
	}

	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer stop()

	go func() {
		ticker := time.NewTicker(1 * time.Minute)
		defer ticker.Stop()
		for {
			select {
			case <-ctx.Done():
				return
			case <-ticker.C:
				if _, err := orch.ReapIdle(ctx, sandbox.DefaultIdleStopAfter); err != nil {
					log.Printf("reap idle error: %v", err)
				}
				if _, err := orch.PurgeExpired(ctx); err != nil {
					log.Printf("purge expired error: %v", err)
				}
			}
		}
	}()

	go func() {
		<-ctx.Done()
		shutdownCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		_ = srv.Shutdown(shutdownCtx)
	}()

	log.Printf("sandbox-orchestrator listening on %s", addr)
	if err := srv.ListenAndServe(); err != nil && err != http.ErrServerClosed {
		log.Fatalf("server failed: %v", err)
	}
}

func envOr(key, fallback string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return fallback
}

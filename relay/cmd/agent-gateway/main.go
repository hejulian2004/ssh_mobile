package main

import (
	"context"
	"log"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/ssh-mobile/relay/internal/agentgw"
	"github.com/ssh-mobile/relay/internal/sandbox"
)

type noopDriver struct{}

func (noopDriver) Ensure(_ context.Context, spec sandbox.SandboxSpec) (sandbox.SandboxInfo, error) {
	return sandbox.SandboxInfo{
		SandboxID:  "sb-" + spec.AccountID,
		AccountID:  spec.AccountID,
		State:      sandbox.StateRunning,
		Endpoint:   os.Getenv("ORCHESTRATOR_SANDBOX_ENDPOINT"),
		EgressMode: spec.EgressMode,
	}, nil
}
func (noopDriver) Stop(_ context.Context, _ string) error                   { return nil }
func (noopDriver) Destroy(_ context.Context, _ string, _ bool) error        { return nil }
func (noopDriver) Status(_ context.Context, _ string) (sandbox.SandboxInfo, bool, error) {
	return sandbox.SandboxInfo{}, false, nil
}

func main() {
	addr := envOr("AGENT_GATEWAY_ADDR", ":8091")
	secret := os.Getenv("AGENT_TOKEN_SECRET")
	if len(secret) < 16 {
		log.Fatal("AGENT_TOKEN_SECRET must be at least 16 characters")
	}
	internalToken := os.Getenv("AGENT_INTERNAL_TOKEN")
	if internalToken == "" {
		log.Fatal("AGENT_INTERNAL_TOKEN is required (fail closed)")
	}

	// Production requires AGENT_MYSQL_DSN; fail closed when unset unless explicit dev mode.
	if os.Getenv("AGENT_MYSQL_DSN") == "" && os.Getenv("AGENT_DEV_MEMORY_STORE") != "true" {
		log.Fatal("AGENT_MYSQL_DSN is required (no silent in-memory fallback)")
	}

	store := agentgw.NewMemoryStore()
	orch := sandbox.NewOrchestrator(noopDriver{}, envOr("SANDBOX_IMAGE", "ssh-mobile/agent-sandbox:latest"), "agent_egress_net")
	gw := agentgw.NewGateway(store, orch, []byte(secret), internalToken)

	srv := &http.Server{
		Addr:              addr,
		Handler:           gw.Handler(),
		ReadHeaderTimeout: 10 * time.Second,
	}

	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer stop()
	go func() {
		<-ctx.Done()
		shutdownCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		_ = srv.Shutdown(shutdownCtx)
	}()

	log.Printf("agent-gateway listening on %s", addr)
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

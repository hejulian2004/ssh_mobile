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
)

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

	var store agentgw.Store
	if dsn := os.Getenv("AGENT_MYSQL_DSN"); dsn != "" {
		ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
		db, err := agentgw.OpenMySQL(ctx, dsn)
		cancel()
		if err != nil {
			log.Fatal("cannot initialize agent_control")
		}
		defer db.Close()
		store = db
	} else {
		store = agentgw.NewMemoryStore()
	}
	orch, err := agentgw.NewComputeNode(envOr("ORCHESTRATOR_URL", "http://127.0.0.1:8092"), os.Getenv("ORCHESTRATOR_INTERNAL_TOKEN"))
	if err != nil {
		log.Fatal("invalid orchestrator configuration")
	}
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

package sandbox

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"sort"
	"strings"
	"sync"
	"time"
)

// Orchestrator coordinates per-account Sandboxes on a compute node.
type Orchestrator struct {
	driver        SandboxDriver
	defaultImage  string
	egressNetwork string
	now           func() time.Time

	mu      sync.RWMutex
	records map[string]SandboxInfo
}

// NewOrchestrator creates a compute-node Sandbox orchestrator.
func NewOrchestrator(driver SandboxDriver, defaultImage, egressNetwork string) *Orchestrator {
	return &Orchestrator{
		driver:        driver,
		defaultImage:  defaultImage,
		egressNetwork: egressNetwork,
		now:           func() time.Time { return time.Now().UTC() },
		records:       make(map[string]SandboxInfo),
	}
}

// Ensure guarantees a running Sandbox for accountID, reusing an existing warm
// instance when already running.
func (o *Orchestrator) Ensure(ctx context.Context, accountID string, mode EgressMode) (SandboxInfo, error) {
	if mode == "" {
		mode = EgressModeBlacklist
	}
	spec := SandboxSpec{
		AccountID:     accountID,
		Image:         o.defaultImage,
		CPUQuotaCores: DefaultCPUQuotaCores,
		MemoryLimitMB: DefaultMemoryLimitMB,
		VolumeQuotaGB: DefaultVolumeQuotaGB,
		PidsLimit:     DefaultPidsLimit,
		EgressMode:    mode,
		EgressNetwork: o.egressNetwork,
	}
	if err := spec.Validate(); err != nil {
		return SandboxInfo{}, err
	}

	info, err := o.driver.Ensure(ctx, spec)
	if err != nil {
		return SandboxInfo{}, err
	}
	if info.LastActiveAt.IsZero() {
		info.LastActiveAt = o.now()
	}
	if info.CreatedAt.IsZero() {
		info.CreatedAt = o.now()
	}
	o.mu.Lock()
	o.records[accountID] = info
	o.mu.Unlock()
	return info, nil
}

// Stop halts the container for accountID while retaining its workspace volume.
func (o *Orchestrator) Stop(ctx context.Context, accountID string) error {
	if !validAccountID.MatchString(accountID) {
		return errors.New("invalid account_id")
	}
	if err := o.driver.Stop(ctx, accountID); err != nil {
		return err
	}
	o.mu.Lock()
	if rec, ok := o.records[accountID]; ok {
		rec.State = StateStopped
		rec.ActiveRuns = 0
		o.records[accountID] = rec
	}
	o.mu.Unlock()
	return nil
}

// Destroy terminates the Sandbox and optionally removes its persistent volume.
func (o *Orchestrator) Destroy(ctx context.Context, accountID string, deleteVolume bool) error {
	if !validAccountID.MatchString(accountID) {
		return errors.New("invalid account_id")
	}
	if err := o.driver.Destroy(ctx, accountID, deleteVolume); err != nil {
		return err
	}
	o.mu.Lock()
	delete(o.records, accountID)
	o.mu.Unlock()
	return nil
}

// TouchActivity refreshes LastActiveAt and active run count for idle reaping.
func (o *Orchestrator) TouchActivity(accountID string, activeRuns int) {
	o.mu.Lock()
	if rec, ok := o.records[accountID]; ok {
		rec.LastActiveAt = o.now()
		rec.ActiveRuns = activeRuns
		o.records[accountID] = rec
	}
	o.mu.Unlock()
}

// ReapIdle stops running Sandboxes with zero active runs idle longer than ttl.
func (o *Orchestrator) ReapIdle(ctx context.Context, idleTTL time.Duration) (int, error) {
	cutoff := o.now().Add(-idleTTL)
	var toStop []string

	o.mu.RLock()
	for id, rec := range o.records {
		if rec.State == StateRunning && rec.ActiveRuns == 0 && rec.LastActiveAt.Before(cutoff) {
			toStop = append(toStop, id)
		}
	}
	o.mu.RUnlock()

	stopped := 0
	for _, id := range toStop {
		if err := o.Stop(ctx, id); err != nil {
			return stopped, err
		}
		stopped++
	}
	return stopped, nil
}

// List returns a deterministic snapshot of all known Sandboxes on this node.
func (o *Orchestrator) List() []SandboxInfo {
	o.mu.RLock()
	out := make([]SandboxInfo, 0, len(o.records))
	for _, rec := range o.records {
		out = append(out, rec)
	}
	o.mu.RUnlock()
	sort.Slice(out, func(i, j int) bool { return out[i].AccountID < out[j].AccountID })
	return out
}

// Handler exposes the internal orchestrator HTTP API (protected by mTLS/token).
func (o *Orchestrator) Handler(internalToken string) http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("/healthz", func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write([]byte("ok"))
	})

	requireAuth := func(next http.HandlerFunc) http.HandlerFunc {
		return func(w http.ResponseWriter, r *http.Request) {
			if internalToken == "" || r.Header.Get("Authorization") != "Bearer "+internalToken {
				http.Error(w, "unauthorized", http.StatusUnauthorized)
				return
			}
			next(w, r)
		}
	}

	mux.HandleFunc("/internal/sandboxes", requireAuth(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet {
			http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"sandboxes": o.List()})
	}))

	mux.HandleFunc("/internal/sandboxes/ensure", requireAuth(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost {
			http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
			return
		}
		var req struct {
			AccountID  string     `json:"account_id"`
			EgressMode EgressMode `json:"egress_mode"`
		}
		if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
			http.Error(w, "invalid json", http.StatusBadRequest)
			return
		}
		info, err := o.Ensure(r.Context(), req.AccountID, req.EgressMode)
		if err != nil {
			http.Error(w, err.Error(), http.StatusBadRequest)
			return
		}
		writeJSON(w, http.StatusOK, info)
	}))

	mux.HandleFunc("/internal/sandboxes/", requireAuth(func(w http.ResponseWriter, r *http.Request) {
		trimmed := strings.TrimPrefix(r.URL.Path, "/internal/sandboxes/")
		parts := strings.Split(trimmed, "/")
		if len(parts) != 2 {
			http.NotFound(w, r)
			return
		}
		accountID, action := parts[0], parts[1]
		if r.Method != http.MethodPost {
			http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
			return
		}
		switch action {
		case "stop":
			if err := o.Stop(r.Context(), accountID); err != nil {
				http.Error(w, err.Error(), http.StatusBadRequest)
				return
			}
			writeJSON(w, http.StatusOK, map[string]any{"status": "stopped"})
		case "destroy":
			deleteVol := r.URL.Query().Get("delete_volume") == "true"
			if err := o.Destroy(r.Context(), accountID, deleteVol); err != nil {
				http.Error(w, err.Error(), http.StatusBadRequest)
				return
			}
			writeJSON(w, http.StatusOK, map[string]any{"status": "destroyed"})
		default:
			http.NotFound(w, r)
		}
	}))

	return mux
}

func writeJSON(w http.ResponseWriter, status int, payload any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(payload)
}

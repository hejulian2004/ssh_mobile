package agentgw

import (
	"context"
	"crypto/ed25519"
	"crypto/rand"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"net/http"
	"strings"
	"sync"
	"time"

	"github.com/ssh-mobile/relay/internal/sandbox"
)

// SandboxClient is the gateway's boundary to sandbox-orchestrator.
type SandboxClient interface {
	Ensure(ctx context.Context, accountID string, mode sandbox.EgressMode) (sandbox.SandboxInfo, error)
	Stop(ctx context.Context, accountID string) error
	Destroy(ctx context.Context, accountID string, deleteVolume bool) error
	List() []sandbox.SandboxInfo
	GetRetentionPolicy() sandbox.RetentionPolicy
	SetAutoDeleteAfterDays(days int) error
}

// Gateway owns account auth, device binding, per-account quota, and Sandbox
// routing for /v3/agent/* and /internal/agent/v1/*.
type Gateway struct {
	store         Store
	sandboxes     SandboxClient
	tokenSecret   []byte
	internalToken string
	now           func() time.Time

	quotaMu    sync.Mutex
	activeRuns map[string]int
}

func NewGateway(store Store, sandboxes SandboxClient, tokenSecret []byte, internalToken string) *Gateway {
	return &Gateway{
		store:         store,
		sandboxes:     sandboxes,
		tokenSecret:   tokenSecret,
		internalToken: internalToken,
		now:           func() time.Time { return time.Now().UTC() },
		activeRuns:    make(map[string]int),
	}
}

// TryAcquireRunSlot enforces per-account concurrent run quota.
func (g *Gateway) TryAcquireRunSlot(account Account) bool {
	limit := account.MaxActiveRuns
	if limit <= 0 {
		limit = 2
	}
	g.quotaMu.Lock()
	defer g.quotaMu.Unlock()
	if g.activeRuns[account.ID] >= limit {
		return false
	}
	g.activeRuns[account.ID]++
	return true
}

// ReleaseRunSlot decrements the active run counter for accountID.
func (g *Gateway) ReleaseRunSlot(accountID string) {
	g.quotaMu.Lock()
	if g.activeRuns[accountID] > 0 {
		g.activeRuns[accountID]--
	}
	g.quotaMu.Unlock()
}

// Handler mounts public /v3/agent/* and internal /internal/agent/v1/* routes.
func (g *Gateway) Handler() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("/healthz", func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write([]byte("ok"))
	})
	mux.HandleFunc("GET /v3/agent/ws", g.handleWS)
	mux.HandleFunc("/v3/agent/auth/register", g.handleRegister)
	mux.HandleFunc("/v3/agent/auth/login", g.handleLogin)
	mux.HandleFunc("/v3/agent/devices/bind", g.handleBindDevice)
	mux.HandleFunc("/v3/agent/sandbox/ensure", g.handleEnsureSandbox)

	// Internal admin routes (blocked publicly by Caddy).
	mux.HandleFunc("/internal/agent/v1/accounts", g.requireInternal(g.handleAdminListAccounts))
	mux.HandleFunc("/internal/agent/v1/accounts/", g.requireInternal(g.handleAdminAccountAction))
	mux.HandleFunc("/internal/agent/v1/sandboxes", g.requireInternal(g.handleAdminListSandboxes))
	mux.HandleFunc("/internal/agent/v1/retention", g.requireInternal(g.handleAdminRetention))
	return mux
}

func (g *Gateway) handleRegister(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}
	var req struct {
		Email    string `json:"email"`
		Password string `json:"password"`
	}
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		http.Error(w, "invalid json", http.StatusBadRequest)
		return
	}
	email := strings.ToLower(strings.TrimSpace(req.Email))
	if !strings.Contains(email, "@") {
		http.Error(w, "invalid email", http.StatusBadRequest)
		return
	}
	hashHex, saltHex, err := HashPassword(req.Password)
	if err != nil {
		http.Error(w, err.Error(), http.StatusBadRequest)
		return
	}
	idBytes := make([]byte, 8)
	_, _ = rand.Read(idBytes)
	acct := Account{
		ID:            "acct-" + hex.EncodeToString(idBytes),
		Email:         email,
		PasswordHash:  hashHex,
		PasswordSalt:  saltHex,
		MaxActiveRuns: 2,
		EgressMode:    sandbox.EgressModeBlacklist,
		CreatedAt:     g.now(),
	}
	if err := g.store.CreateAccount(r.Context(), acct); err != nil {
		http.Error(w, "account unavailable", http.StatusConflict)
		return
	}
	tok, exp := IssueAccessToken(g.tokenSecret, acct.ID, g.now())
	writeJSON(w, http.StatusCreated, map[string]any{
		"account_id":   acct.ID,
		"access_token": tok,
		"expires_at":   exp.Format(time.RFC3339),
	})
}

func (g *Gateway) handleLogin(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}
	var req struct {
		Email    string `json:"email"`
		Password string `json:"password"`
	}
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		http.Error(w, "invalid json", http.StatusBadRequest)
		return
	}
	acct, err := g.store.GetAccountByEmail(r.Context(), strings.ToLower(strings.TrimSpace(req.Email)))
	if err != nil || !VerifyPassword(req.Password, acct.PasswordHash, acct.PasswordSalt) {
		http.Error(w, "invalid credentials", http.StatusUnauthorized)
		return
	}
	tok, exp := IssueAccessToken(g.tokenSecret, acct.ID, g.now())
	writeJSON(w, http.StatusOK, map[string]any{
		"account_id":   acct.ID,
		"access_token": tok,
		"expires_at":   exp.Format(time.RFC3339),
	})
}

func (g *Gateway) handleBindDevice(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}
	acct, ok := g.authenticateBearer(w, r)
	if !ok {
		return
	}
	var req struct {
		DeviceID     string `json:"device_id"`
		PublicKeyB64 string `json:"public_key_b64"`
	}
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		http.Error(w, "invalid json", http.StatusBadRequest)
		return
	}
	pub, err := base64.StdEncoding.DecodeString(req.PublicKeyB64)
	if err != nil || len(pub) != ed25519.PublicKeySize || strings.TrimSpace(req.DeviceID) == "" {
		http.Error(w, "invalid device_id or ed25519 public key", http.StatusBadRequest)
		return
	}
	now := g.now()
	if err := g.store.BindDevice(r.Context(), BoundDevice{
		AccountID:  acct.ID,
		DeviceID:   req.DeviceID,
		PublicKey:  pub,
		BoundAt:    now,
		LastSeenAt: now,
	}); err != nil {
		http.Error(w, "storage unavailable", http.StatusInternalServerError)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"bound": true, "device_id": req.DeviceID})
}

// handleEnsureSandbox verifies both account Bearer token AND bound device
// Ed25519 proof + anti-replay nonce before ensuring the user's Sandbox.
func (g *Gateway) handleEnsureSandbox(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}
	acct, ok := g.authenticateAccountAndDevice(w, r)
	if !ok {
		return
	}
	info, err := g.sandboxes.Ensure(r.Context(), acct.ID, acct.EgressMode)
	if err != nil {
		http.Error(w, "sandbox unavailable: "+err.Error(), http.StatusServiceUnavailable)
		return
	}
	info.Endpoint = ""
	writeJSON(w, http.StatusOK, info)
}

func (g *Gateway) authenticateBearer(w http.ResponseWriter, r *http.Request) (Account, bool) {
	auth := r.Header.Get("Authorization")
	if !strings.HasPrefix(auth, "Bearer ") {
		http.Error(w, "missing bearer token", http.StatusUnauthorized)
		return Account{}, false
	}
	accountID, err := VerifyAccessToken(g.tokenSecret, strings.TrimPrefix(auth, "Bearer "), g.now())
	if err != nil {
		http.Error(w, "unauthorized: "+err.Error(), http.StatusUnauthorized)
		return Account{}, false
	}
	acct, err := g.store.GetAccountByID(r.Context(), accountID)
	if err != nil {
		http.Error(w, "account not found", http.StatusUnauthorized)
		return Account{}, false
	}
	return acct, true
}

func (g *Gateway) authenticateAccountAndDevice(w http.ResponseWriter, r *http.Request) (Account, bool) {
	acct, ok := g.authenticateBearer(w, r)
	if !ok {
		return Account{}, false
	}
	deviceID := r.Header.Get("X-Device-Id")
	ts := r.Header.Get("X-Device-Timestamp")
	nonce := r.Header.Get("X-Device-Nonce")
	proof := r.Header.Get("X-Device-Proof")

	dev, err := g.store.GetBoundDevice(r.Context(), acct.ID, deviceID)
	if err != nil {
		http.Error(w, "device not bound", http.StatusForbidden)
		return Account{}, false
	}
	if err := VerifyDeviceProof(dev.PublicKey, r.Method, r.URL.Path, ts, nonce, proof, g.now()); err != nil {
		http.Error(w, "invalid device proof: "+err.Error(), http.StatusUnauthorized)
		return Account{}, false
	}
	if err := g.store.ConsumeNonce(r.Context(), acct.ID+":"+deviceID, nonce, 10*time.Minute); err != nil {
		http.Error(w, "replay detected", http.StatusUnauthorized)
		return Account{}, false
	}
	return acct, true
}

func (g *Gateway) requireInternal(next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if g.internalToken == "" || r.Header.Get("Authorization") != "Bearer "+g.internalToken {
			http.Error(w, "unauthorized", http.StatusUnauthorized)
			return
		}
		next(w, r)
	}
}

func (g *Gateway) handleAdminListAccounts(w http.ResponseWriter, r *http.Request) {
	accounts, err := g.store.ListAccounts(r.Context())
	if err != nil {
		http.Error(w, "storage unavailable", http.StatusInternalServerError)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"accounts": accounts})
}

func (g *Gateway) handleAdminListSandboxes(w http.ResponseWriter, _ *http.Request) {
	items := g.sandboxes.List()
	if items == nil {
		http.Error(w, "orchestrator unavailable", 503)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"sandboxes": items})
}

func (g *Gateway) handleAdminRetention(w http.ResponseWriter, r *http.Request) {
	switch r.Method {
	case http.MethodGet:
		policy := g.sandboxes.GetRetentionPolicy()
		if policy.AutoDeleteAfterDays < 0 {
			http.Error(w, "orchestrator unavailable", 503)
			return
		}
		writeJSON(w, http.StatusOK, policy)
	case http.MethodPost:
		var req sandbox.RetentionPolicy
		if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
			http.Error(w, "invalid json", http.StatusBadRequest)
			return
		}
		if err := g.sandboxes.SetAutoDeleteAfterDays(req.AutoDeleteAfterDays); err != nil {
			http.Error(w, err.Error(), http.StatusBadRequest)
			return
		}
		policy := g.sandboxes.GetRetentionPolicy()
		if policy.AutoDeleteAfterDays < 0 {
			http.Error(w, "orchestrator unavailable", 503)
			return
		}
		writeJSON(w, http.StatusOK, policy)
	default:
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
	}
}

func (g *Gateway) handleAdminAccountAction(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		http.Error(w, "method not allowed", 405)
		return
	}
	trimmed := strings.TrimPrefix(r.URL.Path, "/internal/agent/v1/accounts/")
	parts := strings.Split(trimmed, "/")
	if len(parts) != 2 {
		http.NotFound(w, r)
		return
	}
	accountID, action := parts[0], parts[1]
	switch action {
	case "policy":
		var req struct {
			MaxActiveRuns int                `json:"max_active_runs"`
			EgressMode    sandbox.EgressMode `json:"egress_mode"`
		}
		if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
			http.Error(w, "invalid json", http.StatusBadRequest)
			return
		}
		if err := g.store.UpdateAccountPolicy(r.Context(), accountID, req.MaxActiveRuns, req.EgressMode); err != nil {
			http.Error(w, err.Error(), http.StatusNotFound)
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"updated": true})
	case "stop":
		if err := g.sandboxes.Stop(r.Context(), accountID); err != nil {
			http.Error(w, err.Error(), http.StatusBadRequest)
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"status": "stopped"})
	case "destroy":
		deleteVol := r.URL.Query().Get("delete_volume") == "true"
		if err := g.sandboxes.Destroy(r.Context(), accountID, deleteVol); err != nil {
			http.Error(w, err.Error(), http.StatusBadRequest)
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"status": "destroyed"})
	default:
		http.NotFound(w, r)
	}
}

func writeJSON(w http.ResponseWriter, status int, payload any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(payload)
}

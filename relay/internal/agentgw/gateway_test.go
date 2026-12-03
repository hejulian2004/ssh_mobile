package agentgw

import (
	"bytes"
	"context"
	"crypto/ed25519"
	"crypto/rand"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strconv"
	"testing"
	"time"

	"github.com/ssh-mobile/relay/internal/sandbox"
)

type stubDriver struct {
	items map[string]sandbox.SandboxInfo
}

func (s *stubDriver) Ensure(_ context.Context, spec sandbox.SandboxSpec) (sandbox.SandboxInfo, error) {
	info := sandbox.SandboxInfo{
		SandboxID:  "sb-" + spec.AccountID,
		AccountID:  spec.AccountID,
		State:      sandbox.StateRunning,
		Endpoint:   "ws://127.0.0.1:8081/ws",
		EgressMode: spec.EgressMode,
	}
	s.items[spec.AccountID] = info
	return info, nil
}
func (s *stubDriver) Stop(_ context.Context, id string) error {
	if info, ok := s.items[id]; ok {
		info.State = sandbox.StateStopped
		s.items[id] = info
	}
	return nil
}
func (s *stubDriver) Destroy(_ context.Context, id string, _ bool) error {
	delete(s.items, id)
	return nil
}
func (s *stubDriver) Status(_ context.Context, id string) (sandbox.SandboxInfo, bool, error) {
	v, ok := s.items[id]
	return v, ok, nil
}

func TestGatewayAuthBindDeviceReplayProtectionAndAdminPolicy(t *testing.T) {
	store := NewMemoryStore()
	orch := sandbox.NewOrchestrator(&stubDriver{items: map[string]sandbox.SandboxInfo{}}, "img:1", "agent_egress")
	gw := NewGateway(store, orch, []byte("test-signing-key-32-bytes-long!!"), "admin-internal-tok")
	srv := httptest.NewServer(gw.Handler())
	defer srv.Close()

	// 1. Register account.
	regBody, _ := json.Marshal(map[string]string{
		"email":    "alice@example.com",
		"password": "strong-password-123",
	})
	resp, err := http.Post(srv.URL+"/v3/agent/auth/register", "application/json", bytes.NewReader(regBody))
	if err != nil || resp.StatusCode != http.StatusCreated {
		t.Fatalf("register failed: err=%v status=%v", err, resp.StatusCode)
	}
	var regOut map[string]string
	_ = json.NewDecoder(resp.Body).Decode(&regOut)
	resp.Body.Close()
	token := regOut["access_token"]
	accountID := regOut["account_id"]

	// 2. Bind Ed25519 device.
	pub, priv, _ := ed25519.GenerateKey(rand.Reader)
	bindBody, _ := json.Marshal(map[string]string{
		"device_id":      "dev-pixel-1",
		"public_key_b64": base64.StdEncoding.EncodeToString(pub),
	})
	req, _ := http.NewRequest(http.MethodPost, srv.URL+"/v3/agent/devices/bind", bytes.NewReader(bindBody))
	req.Header.Set("Authorization", "Bearer "+token)
	resp, err = http.DefaultClient.Do(req)
	if err != nil || resp.StatusCode != http.StatusOK {
		t.Fatalf("bind failed: err=%v status=%v", err, resp.StatusCode)
	}
	resp.Body.Close()

	// 3. Ensure sandbox with signed Ed25519 proof succeeds.
	ts := strconv.FormatInt(time.Now().UTC().Unix(), 10)
	nonce := "nonce-unique-123456"
	msg := fmt.Sprintf("POST\n/v3/agent/sandbox/ensure\n%s\n%s", ts, nonce)
	sig := base64.RawURLEncoding.EncodeToString(ed25519.Sign(priv, []byte(msg)))

	doEnsure := func() *http.Response {
		r, _ := http.NewRequest(http.MethodPost, srv.URL+"/v3/agent/sandbox/ensure", nil)
		r.Header.Set("Authorization", "Bearer "+token)
		r.Header.Set("X-Device-Id", "dev-pixel-1")
		r.Header.Set("X-Device-Timestamp", ts)
		r.Header.Set("X-Device-Nonce", nonce)
		r.Header.Set("X-Device-Proof", sig)
		res, err := http.DefaultClient.Do(r)
		if err != nil {
			t.Fatalf("ensure call failed: %v", err)
		}
		return res
	}

	res1 := doEnsure()
	res1.Body.Close()
	if res1.StatusCode != http.StatusOK {
		t.Fatalf("expected 200 on first ensure, got %d", res1.StatusCode)
	}

	// 4. Replaying the same nonce MUST fail closed (401).
	res2 := doEnsure()
	res2.Body.Close()
	if res2.StatusCode != http.StatusUnauthorized {
		t.Fatalf("expected 401 on replayed nonce, got %d", res2.StatusCode)
	}

	// 5. Internal admin policy update + stop works with internal token.
	policyBody, _ := json.Marshal(map[string]any{
		"max_active_runs": 4,
		"egress_mode":     "whitelist",
	})
	adminReq, _ := http.NewRequest(http.MethodPost, srv.URL+"/internal/agent/v1/accounts/"+accountID+"/policy", bytes.NewReader(policyBody))
	adminReq.Header.Set("Authorization", "Bearer admin-internal-tok")
	adminResp, err := http.DefaultClient.Do(adminReq)
	if err != nil || adminResp.StatusCode != http.StatusOK {
		t.Fatalf("admin policy update failed: err=%v status=%v", err, adminResp.StatusCode)
	}
	adminResp.Body.Close()

	// 6. Quota enforcement.
	acct, _ := store.GetAccountByID(context.Background(), accountID)
	if acct.MaxActiveRuns != 4 || acct.EgressMode != sandbox.EgressModeWhitelist {
		t.Fatalf("policy did not persist: %+v", acct)
	}
	for i := 0; i < 4; i++ {
		if !gw.TryAcquireRunSlot(acct) {
			t.Fatalf("slot %d should succeed", i)
		}
	}
	if gw.TryAcquireRunSlot(acct) {
		t.Fatal("5th slot should exceed quota")
	}
	gw.ReleaseRunSlot(accountID)
	if !gw.TryAcquireRunSlot(acct) {
		t.Fatal("slot after release should succeed")
	}
}

func TestAuthCryptoEdgeCasesAndGatewayRoutes(t *testing.T) {
	if _, _, err := HashPassword("short"); err == nil {
		t.Fatal("expected short password rejection")
	}
	h, s, err := HashPassword("valid-pass-123")
	if err != nil {
		t.Fatalf("hash failed: %v", err)
	}
	if !VerifyPassword("valid-pass-123", h, s) || VerifyPassword("wrong-pass-123", h, s) {
		t.Fatal("password verify mismatch")
	}
	if VerifyPassword("valid-pass-123", "zz", s) || VerifyPassword("valid-pass-123", h, "zz") {
		t.Fatal("malformed hex should fail closed")
	}

	secret := []byte("0123456789abcdef0123456789abcdef")
	now := time.Date(2026, 12, 3, 12, 0, 0, 0, time.UTC)
	tok, _ := IssueAccessToken(secret, "acct-1", now)
	if id, err := VerifyAccessToken(secret, tok, now.Add(5*time.Minute)); err != nil || id != "acct-1" {
		t.Fatalf("valid token rejected: id=%s err=%v", id, err)
	}
	if _, err := VerifyAccessToken(secret, tok, now.Add(2*time.Hour)); err == nil {
		t.Fatal("expired token should fail")
	}
	if _, err := VerifyAccessToken(secret, "bad.token", now); err == nil {
		t.Fatal("malformed token should fail")
	}
	if _, err := VerifyAccessToken([]byte("wrong-secret"), tok, now); err == nil {
		t.Fatal("wrong secret should fail")
	}

	pub, _, _ := ed25519.GenerateKey(rand.Reader)
	ts := strconv.FormatInt(now.Unix(), 10)
	if err := VerifyDeviceProof([]byte("short"), "POST", "/", ts, "nonce-123456", "sig", now); err == nil {
		t.Fatal("short pubkey should fail")
	}
	if err := VerifyDeviceProof(pub, "POST", "/", "bad-ts", "nonce-123456", "sig", now); err == nil {
		t.Fatal("bad ts should fail")
	}
	if err := VerifyDeviceProof(pub, "POST", "/", strconv.FormatInt(now.Add(-10*time.Minute).Unix(), 10), "nonce-123456", "sig", now); err == nil {
		t.Fatal("skewed ts should fail")
	}
	if err := VerifyDeviceProof(pub, "POST", "/", ts, "short", "sig", now); err == nil {
		t.Fatal("short nonce should fail")
	}

	// Gateway login + admin list/stop/destroy + error branches.
	store := NewMemoryStore()
	orch := sandbox.NewOrchestrator(&stubDriver{items: map[string]sandbox.SandboxInfo{}}, "img:1", "net")
	gw := NewGateway(store, orch, secret, "adm-tok")
	srv := httptest.NewServer(gw.Handler())
	defer srv.Close()

	// Healthz
	r, _ := http.Get(srv.URL + "/healthz")
	r.Body.Close()
	if r.StatusCode != http.StatusOK {
		t.Fatalf("healthz got %d", r.StatusCode)
	}

	// Register + duplicate register + login success/fail
	regPayload := []byte(`{"email":"bob@example.com","password":"password-1234"}`)
	r1, _ := http.Post(srv.URL+"/v3/agent/auth/register", "application/json", bytes.NewReader(regPayload))
	var out map[string]string
	_ = json.NewDecoder(r1.Body).Decode(&out)
	r1.Body.Close()
	rDup, _ := http.Post(srv.URL+"/v3/agent/auth/register", "application/json", bytes.NewReader(regPayload))
	rDup.Body.Close()
	if rDup.StatusCode != http.StatusConflict {
		t.Fatalf("expected 409 on duplicate register, got %d", rDup.StatusCode)
	}
	rLogin, _ := http.Post(srv.URL+"/v3/agent/auth/login", "application/json", bytes.NewReader(regPayload))
	rLogin.Body.Close()
	if rLogin.StatusCode != http.StatusOK {
		t.Fatalf("expected 200 on login, got %d", rLogin.StatusCode)
	}
	rBadLogin, _ := http.Post(srv.URL+"/v3/agent/auth/login", "application/json", bytes.NewReader([]byte(`{"email":"bob@example.com","password":"wrong"}`)))
	rBadLogin.Body.Close()
	if rBadLogin.StatusCode != http.StatusUnauthorized {
		t.Fatalf("expected 401 on bad login, got %d", rBadLogin.StatusCode)
	}

	// Internal admin routes
	acctID := out["account_id"]
	for _, tc := range []struct {
		method string
		path   string
		want   int
	}{
		{http.MethodGet, "/internal/agent/v1/accounts", http.StatusOK},
		{http.MethodGet, "/internal/agent/v1/sandboxes", http.StatusOK},
		{http.MethodPost, "/internal/agent/v1/accounts/" + acctID + "/stop", http.StatusOK},
		{http.MethodPost, "/internal/agent/v1/accounts/" + acctID + "/destroy?delete_volume=true", http.StatusOK},
		{http.MethodPost, "/internal/agent/v1/accounts/" + acctID + "/unknown", http.StatusNotFound},
	} {
		req, _ := http.NewRequest(tc.method, srv.URL+tc.path, nil)
		req.Header.Set("Authorization", "Bearer adm-tok")
		res, err := http.DefaultClient.Do(req)
		if err != nil {
			t.Fatalf("%s %s err: %v", tc.method, tc.path, err)
		}
		res.Body.Close()
		if res.StatusCode != tc.want {
			t.Fatalf("%s %s want %d got %d", tc.method, tc.path, tc.want, res.StatusCode)
		}
	}
}

func TestGatewayErrorPathsAndEdgeCases(t *testing.T) {
	secret := []byte("0123456789abcdef0123456789abcdef")
	store := NewMemoryStore()
	orch := sandbox.NewOrchestrator(&stubDriver{items: map[string]sandbox.SandboxInfo{}}, "img:1", "net")
	gw := NewGateway(store, orch, secret, "adm-tok")
	srv := httptest.NewServer(gw.Handler())
	defer srv.Close()

	// Store not-found branches + default quota fallback + nonce expiry sweep
	if _, err := store.GetAccountByEmail(context.Background(), "none@example.com"); err == nil {
		t.Fatal("expected ErrAccountNotFound")
	}
	if _, err := store.GetAccountByID(context.Background(), "missing"); err == nil {
		t.Fatal("expected ErrAccountNotFound")
	}
	if err := store.UpdateAccountPolicy(context.Background(), "missing", 2, sandbox.EgressModeBlacklist); err == nil {
		t.Fatal("expected ErrAccountNotFound")
	}
	if _, err := store.GetBoundDevice(context.Background(), "missing", "dev"); err == nil {
		t.Fatal("expected ErrDeviceNotBound")
	}
	_ = store.ConsumeNonce(context.Background(), "s", "old-nonce", -1*time.Second)
	if err := store.ConsumeNonce(context.Background(), "s", "old-nonce", time.Minute); err != nil {
		t.Fatalf("expired nonce should be swept and accepted: %v", err)
	}

	// Default quota (MaxActiveRuns <= 0 falls back to 2)
	defaultAcct := Account{ID: "acct-default", MaxActiveRuns: 0}
	if !gw.TryAcquireRunSlot(defaultAcct) || !gw.TryAcquireRunSlot(defaultAcct) || gw.TryAcquireRunSlot(defaultAcct) {
		t.Fatal("expected default quota limit of 2")
	}

	// VerifyDeviceProof invalid base64 + invalid signature
	pub, _, _ := ed25519.GenerateKey(rand.Reader)
	now := time.Now().UTC()
	ts := strconv.FormatInt(now.Unix(), 10)
	if err := VerifyDeviceProof(pub, "POST", "/", ts, "nonce-123456", "!!!not-base64!!!", now); err == nil {
		t.Fatal("expected invalid base64 error")
	}
	badSig := base64.StdEncoding.EncodeToString(make([]byte, ed25519.SignatureSize))
	if err := VerifyDeviceProof(pub, "POST", "/", ts, "nonce-123456", badSig, now); err == nil {
		t.Fatal("expected invalid signature error")
	}

	// Register two accounts so ListAccounts exercises sorting
	reg := func(email string) (string, string) {
		body, _ := json.Marshal(map[string]string{"email": email, "password": "password-1234"})
		r, _ := http.Post(srv.URL+"/v3/agent/auth/register", "application/json", bytes.NewReader(body))
		var out map[string]string
		_ = json.NewDecoder(r.Body).Decode(&out)
		r.Body.Close()
		return out["account_id"], out["access_token"]
	}
	acctID, tok := reg("user1@example.com")
	_, _ = reg("user2@example.com")
	accts, _ := store.ListAccounts(context.Background())
	if len(accts) != 2 {
		t.Fatalf("expected 2 accounts, got %d", len(accts))
	}

	// Orphan token (valid signature, account deleted/missing)
	orphanTok, _ := IssueAccessToken(secret, "acct-ghost", now)

	// HTTP method/validation/auth error matrix
	for _, tc := range []struct {
		method string
		path   string
		auth   string
		body   string
		want   int
	}{
		{http.MethodGet, "/v3/agent/auth/register", "", "", http.StatusMethodNotAllowed},
		{http.MethodPost, "/v3/agent/auth/register", "", "{bad", http.StatusBadRequest},
		{http.MethodPost, "/v3/agent/auth/register", "", `{"email":"bad","password":"password-123"}`, http.StatusBadRequest},
		{http.MethodPost, "/v3/agent/auth/register", "", `{"email":"x@y.com","password":"short"}`, http.StatusBadRequest},
		{http.MethodGet, "/v3/agent/auth/login", "", "", http.StatusMethodNotAllowed},
		{http.MethodPost, "/v3/agent/auth/login", "", "{bad", http.StatusBadRequest},
		{http.MethodGet, "/v3/agent/devices/bind", "", "", http.StatusMethodNotAllowed},
		{http.MethodPost, "/v3/agent/devices/bind", "", "{}", http.StatusUnauthorized},
		{http.MethodPost, "/v3/agent/devices/bind", "Bearer bad.tok", "{}", http.StatusUnauthorized},
		{http.MethodPost, "/v3/agent/devices/bind", "Bearer " + orphanTok, "{}", http.StatusUnauthorized},
		{http.MethodPost, "/v3/agent/devices/bind", "Bearer " + tok, "{bad", http.StatusBadRequest},
		{http.MethodPost, "/v3/agent/devices/bind", "Bearer " + tok, `{"device_id":"","public_key_b64":"bad"}`, http.StatusBadRequest},
		{http.MethodGet, "/v3/agent/sandbox/ensure", "", "", http.StatusMethodNotAllowed},
		{http.MethodPost, "/v3/agent/sandbox/ensure", "", "", http.StatusUnauthorized},
		{http.MethodPost, "/v3/agent/sandbox/ensure", "Bearer " + tok, "", http.StatusForbidden},
		{http.MethodGet, "/internal/agent/v1/accounts", "", "", http.StatusUnauthorized},
		{http.MethodPost, "/internal/agent/v1/accounts/only-one", "Bearer adm-tok", "", http.StatusNotFound},
		{http.MethodPost, "/internal/agent/v1/accounts/" + acctID + "/policy", "Bearer adm-tok", "{bad", http.StatusBadRequest},
		{http.MethodPost, "/internal/agent/v1/accounts/missing/policy", "Bearer adm-tok", `{"max_active_runs":3}`, http.StatusNotFound},
	} {
		req, _ := http.NewRequest(tc.method, srv.URL+tc.path, bytes.NewBufferString(tc.body))
		if tc.auth != "" {
			req.Header.Set("Authorization", tc.auth)
		}
		res, err := http.DefaultClient.Do(req)
		if err != nil {
			t.Fatalf("%s %s err: %v", tc.method, tc.path, err)
		}
		res.Body.Close()
		if res.StatusCode != tc.want {
			t.Fatalf("%s %s: want %d got %d", tc.method, tc.path, tc.want, res.StatusCode)
		}
	}
}

func TestGatewayEmptyInternalTokenFailsClosed(t *testing.T) {
	store := NewMemoryStore()
	orch := sandbox.NewOrchestrator(&stubDriver{items: map[string]sandbox.SandboxInfo{}}, "img:1", "net")
	gw := NewGateway(store, orch, []byte("0123456789abcdef0123456789abcdef"), "")
	srv := httptest.NewServer(gw.Handler())
	defer srv.Close()

	res, err := http.Get(srv.URL + "/internal/agent/v1/accounts")
	if err != nil {
		t.Fatalf("request failed: %v", err)
	}
	res.Body.Close()
	if res.StatusCode != http.StatusUnauthorized {
		t.Fatalf("expected 401 when internal token is empty, got %d", res.StatusCode)
	}
}

func TestGatewayAdminRetentionEndpoint(t *testing.T) {
	store := NewMemoryStore()
	orch := sandbox.NewOrchestrator(&stubDriver{items: map[string]sandbox.SandboxInfo{}}, "img:1", "net")
	gw := NewGateway(store, orch, []byte("0123456789abcdef0123456789abcdef"), "adm-tok")
	srv := httptest.NewServer(gw.Handler())
	defer srv.Close()

	// Default is 0 (never auto-delete).
	req, _ := http.NewRequest(http.MethodGet, srv.URL+"/internal/agent/v1/retention", nil)
	req.Header.Set("Authorization", "Bearer adm-tok")
	res, _ := http.DefaultClient.Do(req)
	var pol sandbox.RetentionPolicy
	_ = json.NewDecoder(res.Body).Decode(&pol)
	res.Body.Close()
	if res.StatusCode != http.StatusOK || pol.AutoDeleteAfterDays != 0 {
		t.Fatalf("expected default 0, got status=%d days=%d", res.StatusCode, pol.AutoDeleteAfterDays)
	}

	// Update to 90 days.
	setReq, _ := http.NewRequest(http.MethodPost, srv.URL+"/internal/agent/v1/retention", bytes.NewBufferString(`{"auto_delete_after_days":90}`))
	setReq.Header.Set("Authorization", "Bearer adm-tok")
	setRes, _ := http.DefaultClient.Do(setReq)
	setRes.Body.Close()
	if setRes.StatusCode != http.StatusOK {
		t.Fatalf("expected 200, got %d", setRes.StatusCode)
	}
	if orch.GetRetentionPolicy().AutoDeleteAfterDays != 90 {
		t.Fatalf("expected orchestrator retention=90")
	}

	// Bad json / negative / unsupported method rejected.
	for _, tc := range []struct {
		method string
		body   string
		want   int
	}{
		{http.MethodPost, "{bad", http.StatusBadRequest},
		{http.MethodPost, `{"auto_delete_after_days":-5}`, http.StatusBadRequest},
		{http.MethodDelete, "", http.StatusMethodNotAllowed},
	} {
		r, _ := http.NewRequest(tc.method, srv.URL+"/internal/agent/v1/retention", bytes.NewBufferString(tc.body))
		r.Header.Set("Authorization", "Bearer adm-tok")
		resp, _ := http.DefaultClient.Do(r)
		resp.Body.Close()
		if resp.StatusCode != tc.want {
			t.Fatalf("%s %s: want %d got %d", tc.method, tc.body, tc.want, resp.StatusCode)
		}
	}
}

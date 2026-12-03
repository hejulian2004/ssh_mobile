package sandbox

import (
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"slices"
	"testing"
	"time"
)

type fakeDriver struct {
	sandboxes map[string]SandboxInfo
	stopped   []string
	destroyed map[string]bool
}

func newFakeDriver() *fakeDriver {
	return &fakeDriver{
		sandboxes: make(map[string]SandboxInfo),
		destroyed: make(map[string]bool),
	}
}

func (f *fakeDriver) Ensure(_ context.Context, spec SandboxSpec) (SandboxInfo, error) {
	if existing, ok := f.sandboxes[spec.AccountID]; ok {
		existing.State = StateRunning
		existing.EgressMode = spec.EgressMode
		f.sandboxes[spec.AccountID] = existing
		return existing, nil
	}
	info := SandboxInfo{
		SandboxID:  "sb-" + spec.AccountID,
		AccountID:  spec.AccountID,
		State:      StateRunning,
		Endpoint:   "ws://127.0.0.1:8081/ws",
		EgressMode: spec.EgressMode,
	}
	f.sandboxes[spec.AccountID] = info
	return info, nil
}

func (f *fakeDriver) Stop(_ context.Context, accountID string) error {
	f.stopped = append(f.stopped, accountID)
	if info, ok := f.sandboxes[accountID]; ok {
		info.State = StateStopped
		f.sandboxes[accountID] = info
	}
	return nil
}

func (f *fakeDriver) Destroy(_ context.Context, accountID string, deleteVolume bool) error {
	delete(f.sandboxes, accountID)
	f.destroyed[accountID] = deleteVolume
	return nil
}

func (f *fakeDriver) Status(_ context.Context, accountID string) (SandboxInfo, bool, error) {
	info, ok := f.sandboxes[accountID]
	return info, ok, nil
}

func TestBuildDockerRunscArgsSecurityBoundaries(t *testing.T) {
	spec := SandboxSpec{
		AccountID:     "acct-alice",
		Image:         "ssh-mobile/agent-sandbox:latest",
		CPUQuotaCores: DefaultCPUQuotaCores,
		MemoryLimitMB: DefaultMemoryLimitMB,
		VolumeQuotaGB: DefaultVolumeQuotaGB,
		PidsLimit:     DefaultPidsLimit,
		EgressMode:    EgressModeBlacklist,
		EgressNetwork: "agent_egress_net",
	}
	args, err := BuildDockerRunscArgs(spec, "sb-alice")
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	for _, required := range []string{
		"--runtime=runsc",
		"--read-only",
		"--cap-drop=ALL",
		"--security-opt=no-new-privileges:true",
		"--pids-limit=256",
	} {
		if !slices.Contains(args, required) {
			t.Fatalf("missing required hardened flag %q in %v", required, args)
		}
	}

	// Host network must be rejected (fail closed).
	spec.EgressNetwork = "host"
	if _, err := BuildDockerRunscArgs(spec, "sb-alice"); err == nil {
		t.Fatal("expected host network to be rejected")
	}
}

func TestOrchestratorLifecycleAndIdleReaping(t *testing.T) {
	driver := newFakeDriver()
	orch := NewOrchestrator(driver, "agent-sandbox:test", "agent_egress")
	now := time.Date(2026, 12, 3, 12, 0, 0, 0, time.UTC)
	orch.now = func() time.Time { return now }

	alice, err := orch.Ensure(context.Background(), "alice", EgressModeBlacklist)
	if err != nil {
		t.Fatalf("ensure alice failed: %v", err)
	}
	if alice.SandboxID != "sb-alice" {
		t.Fatalf("unexpected sandbox id: %s", alice.SandboxID)
	}

	// Advance 20 minutes; idle sandbox with 0 active runs should be stopped.
	now = now.Add(20 * time.Minute)
	stopped, err := orch.ReapIdle(context.Background(), DefaultIdleStopAfter)
	if err != nil {
		t.Fatalf("reap idle failed: %v", err)
	}
	if stopped != 1 {
		t.Fatalf("expected 1 stopped sandbox, got %d", stopped)
	}

	// Destroy removes record and forwards deleteVolume flag.
	if err := orch.Destroy(context.Background(), "alice", true); err != nil {
		t.Fatalf("destroy failed: %v", err)
	}
	if !driver.destroyed["alice"] {
		t.Fatal("expected deleteVolume=true to propagate")
	}
}

func TestOrchestratorHTTPAuthAndEndpoints(t *testing.T) {
	orch := NewOrchestrator(newFakeDriver(), "agent-sandbox:test", "agent_egress")
	srv := httptest.NewServer(orch.Handler("secret-internal-token"))
	defer srv.Close()

	// Unauthenticated request rejected.
	resp, err := http.Get(srv.URL + "/internal/sandboxes")
	if err != nil {
		t.Fatalf("get failed: %v", err)
	}
	resp.Body.Close()
	if resp.StatusCode != http.StatusUnauthorized {
		t.Fatalf("expected 401, got %d", resp.StatusCode)
	}

	// Authenticated ensure succeeds.
	body, _ := json.Marshal(map[string]string{
		"account_id":  "bob",
		"egress_mode": "whitelist",
	})
	req, _ := http.NewRequest(http.MethodPost, srv.URL+"/internal/sandboxes/ensure", bytes.NewReader(body))
	req.Header.Set("Authorization", "Bearer secret-internal-token")
	resp, err = http.DefaultClient.Do(req)
	if err != nil {
		t.Fatalf("ensure request failed: %v", err)
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("expected 200, got %d", resp.StatusCode)
	}
}

func TestSpecValidationAndOrchestratorErrorBranches(t *testing.T) {
	badSpecs := []SandboxSpec{
		{AccountID: "bad/id", Image: "img", CPUQuotaCores: 1, MemoryLimitMB: 512, PidsLimit: 64, EgressMode: EgressModeBlacklist, EgressNetwork: "net"},
		{AccountID: "ok", Image: "", CPUQuotaCores: 1, MemoryLimitMB: 512, PidsLimit: 64, EgressMode: EgressModeBlacklist, EgressNetwork: "net"},
		{AccountID: "ok", Image: "img", CPUQuotaCores: 0, MemoryLimitMB: 512, PidsLimit: 64, EgressMode: EgressModeBlacklist, EgressNetwork: "net"},
		{AccountID: "ok", Image: "img", CPUQuotaCores: 1, MemoryLimitMB: 64, PidsLimit: 64, EgressMode: EgressModeBlacklist, EgressNetwork: "net"},
		{AccountID: "ok", Image: "img", CPUQuotaCores: 1, MemoryLimitMB: 512, PidsLimit: 4, EgressMode: EgressModeBlacklist, EgressNetwork: "net"},
		{AccountID: "ok", Image: "img", CPUQuotaCores: 1, MemoryLimitMB: 512, PidsLimit: 64, EgressMode: "invalid", EgressNetwork: "net"},
	}
	for i, spec := range badSpecs {
		if err := spec.Validate(); err == nil {
			t.Fatalf("case %d: expected validation error", i)
		}
	}

	orch := NewOrchestrator(newFakeDriver(), "img:1", "net")
	if _, err := orch.Ensure(context.Background(), "alice", ""); err != nil {
		t.Fatalf("default mode ensure failed: %v", err)
	}
	orch.TouchActivity("alice", 1)
	if len(orch.List()) != 1 {
		t.Fatalf("expected 1 sandbox in list")
	}
	if err := orch.Stop(context.Background(), "bad/id"); err == nil {
		t.Fatal("expected invalid account error on Stop")
	}
	if err := orch.Destroy(context.Background(), "bad/id", false); err == nil {
		t.Fatal("expected invalid account error on Destroy")
	}

	srv := httptest.NewServer(orch.Handler("tok"))
	defer srv.Close()

	// Healthz
	res, err := http.Get(srv.URL + "/healthz")
	if err != nil || res.StatusCode != http.StatusOK {
		t.Fatalf("healthz failed: %v", err)
	}
	res.Body.Close()

	// List, stop, destroy via HTTP
	for _, tc := range []struct {
		method string
		path   string
		want   int
	}{
		{http.MethodGet, "/internal/sandboxes", http.StatusOK},
		{http.MethodPost, "/internal/sandboxes", http.StatusMethodNotAllowed},
		{http.MethodGet, "/internal/sandboxes/ensure", http.StatusMethodNotAllowed},
		{http.MethodPost, "/internal/sandboxes/alice/stop", http.StatusOK},
		{http.MethodPost, "/internal/sandboxes/alice/destroy?delete_volume=true", http.StatusOK},
		{http.MethodPost, "/internal/sandboxes/alice/unknown", http.StatusNotFound},
		{http.MethodGet, "/internal/sandboxes/alice/stop", http.StatusMethodNotAllowed},
	} {
		req, _ := http.NewRequest(tc.method, srv.URL+tc.path, nil)
		req.Header.Set("Authorization", "Bearer tok")
		r, err := http.DefaultClient.Do(req)
		if err != nil {
			t.Fatalf("%s %s err: %v", tc.method, tc.path, err)
		}
		r.Body.Close()
		if r.StatusCode != tc.want {
			t.Fatalf("%s %s: want %d got %d", tc.method, tc.path, tc.want, r.StatusCode)
		}
	}
}

type errDriver struct {
	err error
}

func (e errDriver) Ensure(context.Context, SandboxSpec) (SandboxInfo, error) {
	return SandboxInfo{}, e.err
}
func (e errDriver) Stop(context.Context, string) error              { return e.err }
func (e errDriver) Destroy(context.Context, string, bool) error     { return e.err }
func (e errDriver) Status(context.Context, string) (SandboxInfo, bool, error) {
	return SandboxInfo{}, false, e.err
}

func TestOrchestratorDriverFailuresAndHandlerErrors(t *testing.T) {
	// Multi-account List sorting + invalid ensure path
	driver := newFakeDriver()
	orch := NewOrchestrator(driver, "img:1", "net")
	_, _ = orch.Ensure(context.Background(), "zoe", EgressModeBlacklist)
	_, _ = orch.Ensure(context.Background(), "amy", EgressModeWhitelist)
	list := orch.List()
	if len(list) != 2 || list[0].AccountID != "amy" || list[1].AccountID != "zoe" {
		t.Fatalf("unexpected sorted list: %+v", list)
	}

	// Driver error propagation
	failOrch := NewOrchestrator(errDriver{err: context.DeadlineExceeded}, "img:1", "net")
	if _, err := failOrch.Ensure(context.Background(), "alice", EgressModeBlacklist); err == nil {
		t.Fatal("expected Ensure error")
	}
	if err := failOrch.Stop(context.Background(), "alice"); err == nil {
		t.Fatal("expected Stop error")
	}
	if err := failOrch.Destroy(context.Background(), "alice", true); err == nil {
		t.Fatal("expected Destroy error")
	}

	// ReapIdle error propagation
	failOrch.records["alice"] = SandboxInfo{
		AccountID:    "alice",
		State:        StateRunning,
		ActiveRuns:   0,
		LastActiveAt: time.Now().UTC().Add(-1 * time.Hour),
	}
	if _, err := failOrch.ReapIdle(context.Background(), DefaultIdleStopAfter); err == nil {
		t.Fatal("expected ReapIdle error")
	}

	// HTTP error branches (bad json, bad account id, wrong path depth, driver error)
	srv := httptest.NewServer(failOrch.Handler("tok"))
	defer srv.Close()

	for _, tc := range []struct {
		method string
		path   string
		body   string
		want   int
	}{
		{http.MethodPost, "/internal/sandboxes/ensure", "{bad", http.StatusBadRequest},
		{http.MethodPost, "/internal/sandboxes/ensure", `{"account_id":"alice"}`, http.StatusBadRequest},
		{http.MethodPost, "/internal/sandboxes/only-one-part", "", http.StatusNotFound},
		{http.MethodPost, "/internal/sandboxes/alice/stop", "", http.StatusBadRequest},
		{http.MethodPost, "/internal/sandboxes/alice/destroy", "", http.StatusBadRequest},
	} {
		req, _ := http.NewRequest(tc.method, srv.URL+tc.path, bytes.NewBufferString(tc.body))
		req.Header.Set("Authorization", "Bearer tok")
		r, err := http.DefaultClient.Do(req)
		if err != nil {
			t.Fatalf("%s %s err: %v", tc.method, tc.path, err)
		}
		r.Body.Close()
		if r.StatusCode != tc.want {
			t.Fatalf("%s %s: want %d got %d", tc.method, tc.path, tc.want, r.StatusCode)
		}
	}
}

func TestOrchestratorEmptyTokenFailsClosed(t *testing.T) {
	orch := NewOrchestrator(newFakeDriver(), "img:1", "net")
	srv := httptest.NewServer(orch.Handler(""))
	defer srv.Close()

	res, err := http.Get(srv.URL + "/internal/sandboxes")
	if err != nil {
		t.Fatalf("request failed: %v", err)
	}
	res.Body.Close()
	if res.StatusCode != http.StatusUnauthorized {
		t.Fatalf("expected 401 when internal token is empty, got %d", res.StatusCode)
	}
}

func TestOrchestratorRetentionDefaultNeverDeleteAndAdminConfig(t *testing.T) {
	driver := newFakeDriver()
	orch := NewOrchestrator(driver, "img:1", "net")
	now := time.Date(2026, 12, 3, 12, 0, 0, 0, time.UTC)
	orch.now = func() time.Time { return now }

	// Default policy is 0 (never auto-delete).
	if pol := orch.GetRetentionPolicy(); pol.AutoDeleteAfterDays != 0 {
		t.Fatalf("expected default auto_delete_after_days=0, got %d", pol.AutoDeleteAfterDays)
	}
	_, _ = orch.Ensure(context.Background(), "alice", EgressModeBlacklist)

	// Even after 500 days, PurgeExpired deletes nothing when disabled.
	now = now.Add(500 * 24 * time.Hour)
	deleted, err := orch.PurgeExpired(context.Background())
	if err != nil || deleted != 0 {
		t.Fatalf("expected 0 deleted under default never-delete policy, got deleted=%d err=%v", deleted, err)
	}
	if len(orch.List()) != 1 {
		t.Fatal("alice sandbox must still exist under default policy")
	}

	// Admin configures 30-day auto-delete via HTTP.
	srv := httptest.NewServer(orch.Handler("tok"))
	defer srv.Close()

	// Negative days rejected.
	badReq, _ := http.NewRequest(http.MethodPost, srv.URL+"/internal/sandboxes/retention", bytes.NewBufferString(`{"auto_delete_after_days":-1}`))
	badReq.Header.Set("Authorization", "Bearer tok")
	badRes, _ := http.DefaultClient.Do(badReq)
	badRes.Body.Close()
	if badRes.StatusCode != http.StatusBadRequest {
		t.Fatalf("expected 400 on negative days, got %d", badRes.StatusCode)
	}

	// Set 30 days.
	setReq, _ := http.NewRequest(http.MethodPost, srv.URL+"/internal/sandboxes/retention", bytes.NewBufferString(`{"auto_delete_after_days":30}`))
	setReq.Header.Set("Authorization", "Bearer tok")
	setRes, _ := http.DefaultClient.Do(setReq)
	setRes.Body.Close()
	if setRes.StatusCode != http.StatusOK {
		t.Fatalf("expected 200 setting retention, got %d", setRes.StatusCode)
	}

	// GET returns 30.
	getReq, _ := http.NewRequest(http.MethodGet, srv.URL+"/internal/sandboxes/retention", nil)
	getReq.Header.Set("Authorization", "Bearer tok")
	getRes, _ := http.DefaultClient.Do(getReq)
	var pol RetentionPolicy
	_ = json.NewDecoder(getRes.Body).Decode(&pol)
	getRes.Body.Close()
	if pol.AutoDeleteAfterDays != 30 {
		t.Fatalf("expected 30, got %d", pol.AutoDeleteAfterDays)
	}

	// Now PurgeExpired deletes expired alice sandbox + volume.
	deleted, err = orch.PurgeExpired(context.Background())
	if err != nil || deleted != 1 || !driver.destroyed["alice"] {
		t.Fatalf("expected alice purged after enabling 30d retention: deleted=%d err=%v", deleted, err)
	}
}

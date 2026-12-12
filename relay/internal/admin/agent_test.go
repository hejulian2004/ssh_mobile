package admin

import (
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestAgentRoutesRequireAdmin(t *testing.T) {
	s := NewServer(Config{})
	defer s.Close()
	mux := http.NewServeMux()
	s.RegisterRoutes(mux)
	w := httptest.NewRecorder()
	mux.ServeHTTP(w, httptest.NewRequest("GET", "/api/admin/v1/agent/accounts", nil))
	if w.Code != 401 {
		t.Fatal(w.Code)
	}
	req := httptest.NewRequest("POST", "/api/admin/v1/agent/accounts/acct-1/destroy", nil)
	req.Header.Set("Origin", "https://other.example")
	w = httptest.NewRecorder()
	mux.ServeHTTP(w, req)
	if w.Code != 403 {
		t.Fatal(w.Code)
	}
}

func TestAgentForwardsOnlyManagementCredentials(t *testing.T) {
	gw := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Cookie") != "" || r.Header.Get("Authorization") != "Bearer internal" || r.URL.RequestURI() != "/internal/agent/v1/accounts/acct-1/destroy?delete_volume=true" {
			t.Error("unexpected management request")
		}
		w.Write([]byte(`{"status":"destroyed"}`))
	}))
	defer gw.Close()
	s := NewServer(Config{AgentGatewayURL: gw.URL, AgentInternalToken: "internal"})
	defer s.Close()
	req := httptest.NewRequest("POST", agentPrefix+"accounts/acct-1/destroy?delete_volume=true", nil)
	req.Header.Set("Cookie", "browser")
	w := httptest.NewRecorder()
	s.agentHandler(w, req)
	if w.Code != 200 {
		t.Fatal(w.Code)
	}
}

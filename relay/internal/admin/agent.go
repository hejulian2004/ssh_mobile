package admin

import (
	"encoding/json"
	"io"
	"net/http"
	"regexp"
	"strings"
	"time"
)

const agentPrefix = "/api/admin/v1/agent/"

var accountPath = regexp.MustCompile("^acct-[a-zA-Z0-9_-]+$")

func (s *Server) agentHandler(w http.ResponseWriter, r *http.Request) {
	unavailable := func() { writeAdminError(w, 503, adminErrorInternal, "Agent gateway unavailable.") }
	if s.config.AgentInternalToken == "" || s.config.AgentGatewayURL == "" {
		unavailable()
		return
	}
	if id := r.PathValue("account"); id != "" && !accountPath.MatchString(id) {
		writeAdminError(w, 400, adminErrorInvalidRequest, "Invalid account.")
		return
	}
	path := strings.TrimPrefix(r.URL.Path, agentPrefix)
	if strings.HasSuffix(path, "/destroy") && r.URL.Query().Get("delete_volume") == "true" {
		path += "?delete_volume=true"
	}
	req, err := http.NewRequestWithContext(r.Context(), r.Method, strings.TrimRight(s.config.AgentGatewayURL, "/")+"/internal/agent/v1/"+path, http.MaxBytesReader(w, r.Body, 16384))
	if err != nil {
		unavailable()
		return
	}
	req.Header.Set("Authorization", "Bearer "+s.config.AgentInternalToken)
	req.Header.Set("Content-Type", "application/json")
	client := http.Client{Timeout: 12 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
	res, err := client.Do(req)
	if err != nil {
		unavailable()
		return
	}
	defer res.Body.Close()
	if res.StatusCode != http.StatusOK {
		unavailable()
		return
	}
	data, err := io.ReadAll(io.LimitReader(res.Body, 2<<20))
	if err != nil || !json.Valid(data) {
		unavailable()
		return
	}
	w.Header().Set("Content-Type", "application/json")
	w.Write(data)
}

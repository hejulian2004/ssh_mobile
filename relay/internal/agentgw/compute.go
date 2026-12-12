package agentgw

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"github.com/ssh-mobile/relay/internal/sandbox"
	"io"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"time"
)

type ComputeNode struct {
	base, token string
	client      *http.Client
}

func NewComputeNode(base, token string) (*ComputeNode, error) {
	u, err := url.Parse(base)
	if err != nil || token == "" || u.Host == "" || u.User != nil || u.RawQuery != "" || u.Fragment != "" || (u.Scheme != "https" && !(u.Scheme == "http" && u.Hostname() == "127.0.0.1")) {
		return nil, errors.New("invalid orchestrator address or token")
	}
	return &ComputeNode{base: strings.TrimRight(base, "/") + "/internal/sandboxes", token: token, client: &http.Client{Timeout: time.Minute, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}}, nil
}

func (n *ComputeNode) request(ctx context.Context, path string, in, out any) error {
	method := http.MethodGet
	var body io.Reader
	if in != nil {
		method = http.MethodPost
		data, err := json.Marshal(in)
		if err != nil {
			return err
		}
		body = bytes.NewReader(data)
	}
	req, err := http.NewRequestWithContext(ctx, method, n.base+path, body)
	if err != nil {
		return err
	}
	req.Header.Set("Authorization", "Bearer "+n.token)
	req.Header.Set("Content-Type", "application/json")
	res, err := n.client.Do(req)
	if err != nil {
		return errors.New("orchestrator unavailable")
	}
	defer res.Body.Close()
	if res.StatusCode != 200 {
		return errors.New("orchestrator rejected request")
	}
	if out == nil {
		return nil
	}
	return json.NewDecoder(io.LimitReader(res.Body, 1<<20)).Decode(out)
}
func (n *ComputeNode) Ensure(ctx context.Context, id string, mode sandbox.EgressMode) (sandbox.SandboxInfo, error) {
	var info sandbox.SandboxInfo
	err := n.request(ctx, "/ensure", map[string]string{"account_id": id, "egress_mode": string(mode)}, &info)
	if err != nil || info.AccountID != id || info.SandboxID != "sb-"+id {
		return sandbox.SandboxInfo{}, errors.New("sandbox unavailable")
	}
	info.Endpoint = "ws" + strings.TrimPrefix(n.base, "http") + "/" + url.PathEscape(id) + "/ws"
	return info, nil
}
func (n *ComputeNode) Stop(ctx context.Context, id string) error {
	return n.request(ctx, "/"+url.PathEscape(id)+"/stop", struct{}{}, nil)
}
func (n *ComputeNode) Destroy(ctx context.Context, id string, deleteVolume bool) error {
	return n.request(ctx, "/"+url.PathEscape(id)+"/destroy?delete_volume="+strconv.FormatBool(deleteVolume), struct{}{}, nil)
}
func (n *ComputeNode) List() []sandbox.SandboxInfo {
	var out struct{ Sandboxes []sandbox.SandboxInfo }
	if n.request(context.Background(), "", nil, &out) != nil {
		return nil
	}
	return out.Sandboxes
}
func (n *ComputeNode) GetRetentionPolicy() sandbox.RetentionPolicy {
	var p sandbox.RetentionPolicy
	if n.request(context.Background(), "/retention", nil, &p) != nil {
		return sandbox.RetentionPolicy{AutoDeleteAfterDays: -1}
	}
	return p
}
func (n *ComputeNode) SetAutoDeleteAfterDays(days int) error {
	return n.request(context.Background(), "/retention", sandbox.RetentionPolicy{AutoDeleteAfterDays: days}, nil)
}

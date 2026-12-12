package agentgw

import (
	"context"
	"github.com/ssh-mobile/relay/internal/sandbox"
	"net/http/httptest"
	"testing"
)

func TestComputeNode(t *testing.T) {
	orch := sandbox.NewOrchestrator(&stubDriver{items: map[string]sandbox.SandboxInfo{}}, "test", "egress")
	srv := httptest.NewServer(orch.Handler("token"))
	defer srv.Close()
	if _, err := NewComputeNode("http://example.com", "token"); err == nil {
		t.Fatal("plaintext remote")
	}
	node, err := NewComputeNode(srv.URL, "token")
	if err != nil {
		t.Fatal(err)
	}
	ctx := context.Background()
	if _, err = node.Ensure(ctx, "alice", sandbox.EgressModeBlacklist); err != nil {
		t.Fatal(err)
	}
	if len(node.List()) != 1 {
		t.Fatal("missing sandbox")
	}
	if node.SetAutoDeleteAfterDays(3) != nil || node.GetRetentionPolicy().AutoDeleteAfterDays != 3 {
		t.Fatal("policy")
	}
	if node.Stop(ctx, "alice") != nil || node.Destroy(ctx, "alice", false) != nil {
		t.Fatal("lifecycle")
	}
}

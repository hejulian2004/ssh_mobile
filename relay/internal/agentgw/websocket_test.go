package agentgw

import (
	"context"
	"crypto/ed25519"
	"crypto/rand"
	"encoding/base64"
	"encoding/binary"
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/gorilla/websocket"
	v1 "github.com/ssh-mobile/relay/internal/agentgw/v1"
	"github.com/ssh-mobile/relay/internal/sandbox"
	"google.golang.org/protobuf/proto"
)

type testEndpoint struct {
	SandboxClient
	url string
}

func (s testEndpoint) Ensure(_ context.Context, id string, _ sandbox.EgressMode) (sandbox.SandboxInfo, error) {
	return sandbox.SandboxInfo{AccountID: id, SandboxID: "sb", Endpoint: s.url, State: sandbox.StateRunning}, nil
}

func TestBridge(t *testing.T) {
	ctx := context.Background()
	store := NewMemoryStore()
	pub, priv, _ := ed25519.GenerateKey(rand.Reader)
	store.CreateAccount(ctx, Account{ID: "a", Email: "a@example.test"})
	store.BindDevice(ctx, BoundDevice{AccountID: "a", DeviceID: "d", PublicKey: pub})
	secret := make([]byte, 32)
	token, _ := IssueAccessToken(secret, "a", time.Now())
	up := websocket.Upgrader{}
	backend := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		c, err := up.Upgrade(w, r, nil)
		if err != nil {
			return
		}
		defer c.Close()
		body, _ := proto.Marshal(&v1.ServerFrame{Version: 1, Kind: &v1.ServerFrame_Ready{Ready: &v1.Ready{AccountId: "a", SandboxId: "sb"}}})
		c.WriteMessage(2, append(binary.BigEndian.AppendUint32(nil, uint32(len(body))), body...))
		_, b, err := c.ReadMessage()
		if err != nil || string(b) != string([]byte{0, 0, 0, 5, 8, 1, 130, 1, 0}) {
			return
		}
		c.WriteMessage(2, []byte{0, 0, 0, 5, 8, 1, 146, 1, 0})
	}))
	defer backend.Close()
	gw := NewGateway(store, testEndpoint{url: "ws" + strings.TrimPrefix(backend.URL, "http")}, secret, "internal")
	srv := httptest.NewServer(gw.Handler())
	defer srv.Close()
	url := "ws" + strings.TrimPrefix(srv.URL, "http") + "/v3/agent/ws"
	_, res, _ := websocket.DefaultDialer.Dial(url, nil)
	if res == nil || res.StatusCode != 401 {
		t.Fatal("expected authentication challenge", res)
	}
	ts := strconv.FormatInt(time.Now().Unix(), 10)
	nonce := "nonce-unique-123456"
	sig := ed25519.Sign(priv, []byte("GET\n/v3/agent/ws\n"+ts+"\n"+nonce))
	c, _, err := websocket.DefaultDialer.Dial(url, http.Header{"Authorization": {"Bearer " + token}, "X-Device-Id": {"d"}, "X-Device-Timestamp": {ts}, "X-Device-Nonce": {nonce}, "X-Device-Proof": {base64.RawURLEncoding.EncodeToString(sig)}})
	if err != nil {
		t.Fatal(err)
	}
	defer c.Close()
	c.SetReadDeadline(time.Now().Add(3 * time.Second))
	if _, _, err = c.ReadMessage(); err != nil {
		t.Fatal(err)
	}
	c.WriteMessage(2, []byte{0, 0, 0, 5, 8, 1, 130, 1, 0})
	_, b, err := c.ReadMessage()
	if err != nil || len(b) != 9 || b[6] != 146 {
		t.Fatal("missing pong", err)
	}
}

package agentgw

import (
	"encoding/binary"
	"errors"
	"net/http"
	"net/url"
	"strconv"
	"time"

	"github.com/gorilla/websocket"
	v1 "github.com/ssh-mobile/relay/internal/agentgw/v1"
	"github.com/ssh-mobile/relay/internal/sandbox"
	"google.golang.org/protobuf/proto"
)

const frameLimit = (1 << 20) + 4

func readFrame(c *websocket.Conn, m proto.Message) ([]byte, error) {
	kind, b, err := c.ReadMessage()
	if err != nil {
		return nil, err
	}
	if kind != websocket.BinaryMessage || len(b) < 4 || len(b) > frameLimit || int(binary.BigEndian.Uint32(b)) != len(b)-4 {
		return nil, errors.New("invalid frame")
	}
	if err = proto.Unmarshal(b[4:], m); err != nil {
		return nil, err
	}
	return b, nil
}

func (g *Gateway) handleWS(w http.ResponseWriter, r *http.Request) {
	acct, ok := g.authenticateAccountAndDevice(w, r)
	if !ok {
		return
	}
	if !websocket.IsWebSocketUpgrade(r) {
		http.Error(w, "upgrade required", 426)
		return
	}
	info, err := g.sandboxes.Ensure(r.Context(), acct.ID, acct.EgressMode)
	endpoint, parseErr := url.Parse(info.Endpoint)
	if err != nil || info.AccountID != acct.ID || info.SandboxID == "" || info.State != sandbox.StateRunning || parseErr != nil ||
		(endpoint.Scheme != "wss" && !(endpoint.Scheme == "ws" && (endpoint.Hostname() == "127.0.0.1" || endpoint.Hostname() == "::1"))) {
		http.Error(w, "sandbox unavailable", 503)
		return
	}
	dialer := websocket.Dialer{HandshakeTimeout: 10 * time.Second}
	headers := http.Header{}
	if acct.MaxActiveRuns > 0 {
		headers.Set("X-Agent-Max-Runs", strconv.Itoa(acct.MaxActiveRuns))
	}
	if node, ok := g.sandboxes.(*ComputeNode); ok {
		headers.Set("Authorization", "Bearer "+node.token)
	}
	upstream, _, err := dialer.DialContext(r.Context(), info.Endpoint, headers)
	if err != nil {
		http.Error(w, "sandbox unavailable", 503)
		return
	}
	defer upstream.Close()
	upstream.SetReadLimit(frameLimit)
	upstream.SetReadDeadline(time.Now().Add(10 * time.Second))
	var first v1.ServerFrame
	ready, err := readFrame(upstream, &first)
	if err != nil || first.Version != 1 || first.GetReady().GetAccountId() != acct.ID || first.GetReady().GetSandboxId() != info.SandboxID {
		http.Error(w, "sandbox identity mismatch", 503)
		return
	}
	upgrade := websocket.Upgrader{HandshakeTimeout: 10 * time.Second}
	client, err := upgrade.Upgrade(w, r, nil)
	if err != nil {
		return
	}
	defer client.Close()
	client.SetReadLimit(frameLimit)
	client.SetWriteDeadline(time.Now().Add(10 * time.Second))
	if client.WriteMessage(websocket.BinaryMessage, ready) != nil {
		return
	}
	done := make(chan struct{}, 2)
	go forwardFrames(client, upstream, true, done)
	go forwardFrames(upstream, client, false, done)
	<-done
	client.Close()
	upstream.Close()
	<-done
}

func forwardFrames(src, dst *websocket.Conn, fromClient bool, done chan<- struct{}) {
	defer func() { done <- struct{}{} }()
	for {
		src.SetReadDeadline(time.Now().Add(45 * time.Second))
		var data []byte
		var err error
		if fromClient {
			var msg v1.ClientFrame
			data, err = readFrame(src, &msg)
			if err != nil || msg.Version != 1 {
				return
			}
		} else {
			var msg v1.ServerFrame
			data, err = readFrame(src, &msg)
			if err != nil || msg.Version != 1 || msg.GetReady() != nil {
				return
			}
		}
		dst.SetWriteDeadline(time.Now().Add(10 * time.Second))
		if dst.WriteMessage(websocket.BinaryMessage, data) != nil {
			return
		}
	}
}

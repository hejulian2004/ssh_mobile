// Unit and protocol-boundary tests for Redis-backed administrator sessions.

package admin

import (
	"bufio"
	"bytes"
	"context"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"
)

// fakeSessionRedis is a minimal in-process RESP2 server emulating the commands
// issued by redisSessionStore so tests stay deterministic without Docker.
type fakeSessionRedis struct {
	ln       net.Listener
	mu       sync.Mutex
	members  map[string]float64
	rawSeen  []string
	failNext error
	wg       sync.WaitGroup
}

// startFakeSessionRedis starts a loopback RESP2 server and registers cleanup.
func startFakeSessionRedis(t *testing.T) *fakeSessionRedis {
	t.Helper()
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatalf("listen fake redis: %v", err)
	}
	srv := &fakeSessionRedis{
		ln:      ln,
		members: make(map[string]float64),
	}
	srv.wg.Add(1)
	go srv.acceptLoop()
	t.Cleanup(func() {
		_ = ln.Close()
		srv.wg.Wait()
	})
	return srv
}

// url returns the redis:// connection URL for this fake server.
func (s *fakeSessionRedis) url() string {
	return "redis://" + s.ln.Addr().String() + "/0"
}

// acceptLoop serves incoming RESP2 connections until the listener closes.
func (s *fakeSessionRedis) acceptLoop() {
	defer s.wg.Done()
	for {
		conn, err := s.ln.Accept()
		if err != nil {
			return
		}
		s.wg.Add(1)
		go s.handleConn(conn)
	}
}

// handleConn processes sequential RESP2 array commands on conn.
func (s *fakeSessionRedis) handleConn(conn net.Conn) {
	defer s.wg.Done()
	defer conn.Close()
	reader := bufio.NewReader(conn)
	for {
		args, err := readRESPArray(reader)
		if err != nil {
			if !errors.Is(err, io.EOF) {
				return
			}
			return
		}
		if len(args) == 0 {
			continue
		}
		reply := s.dispatch(args)
		if _, err := io.WriteString(conn, reply); err != nil {
			return
		}
	}
}

// dispatch executes one RESP2 command and returns the encoded RESP2 response.
func (s *fakeSessionRedis) dispatch(args []string) string {
	cmd := strings.ToUpper(args[0])
	s.mu.Lock()
	defer s.mu.Unlock()
	s.rawSeen = append(s.rawSeen, strings.Join(args, " "))
	if cmd == "PING" {
		return "+PONG\r\n"
	}
	if cmd == "CLIENT" || cmd == "SELECT" || cmd == "QUIT" {
		return "+OK\r\n"
	}
	if s.failNext != nil {
		err := s.failNext
		s.failNext = nil
		return "-ERR " + err.Error() + "\r\n"
	}
	switch cmd {
	case "EVAL":
		if len(args) < 8 {
			return "-ERR wrong number of arguments\r\n"
		}
		nowMs, err1 := strconv.ParseFloat(args[4], 64)
		expiresAtMs, err2 := strconv.ParseFloat(args[5], 64)
		maxSessions, err3 := strconv.Atoi(args[6])
		member := args[7]
		if err1 != nil || err2 != nil || err3 != nil {
			return "-ERR invalid eval arguments\r\n"
		}
		if expiresAtMs <= nowMs {
			return ":-1\r\n"
		}
		for k, exp := range s.members {
			if exp <= nowMs {
				delete(s.members, k)
			}
		}
		if _, exists := s.members[member]; !exists && len(s.members) >= maxSessions {
			return ":0\r\n"
		}
		s.members[member] = expiresAtMs
		return ":1\r\n"
	case "ZSCORE":
		if len(args) < 3 {
			return "-ERR wrong number of arguments\r\n"
		}
		score, ok := s.members[args[2]]
		if !ok {
			return "$-1\r\n"
		}
		val := strconv.FormatFloat(score, 'f', -1, 64)
		return fmt.Sprintf("$%d\r\n%s\r\n", len(val), val)
	case "ZREM":
		if len(args) < 3 {
			return "-ERR wrong number of arguments\r\n"
		}
		removed := 0
		for _, member := range args[2:] {
			if _, ok := s.members[member]; ok {
				delete(s.members, member)
				removed++
			}
		}
		return fmt.Sprintf(":%d\r\n", removed)
	default:
		return "-ERR unsupported command " + cmd + "\r\n"
	}
}

// readRESPArray reads one RESP2 array of bulk strings from reader.
func readRESPArray(reader *bufio.Reader) ([]string, error) {
	line, err := reader.ReadString('\n')
	if err != nil {
		return nil, err
	}
	line = strings.TrimRight(line, "\r\n")
	if !strings.HasPrefix(line, "*") {
		return strings.Fields(line), nil
	}
	count, err := strconv.Atoi(line[1:])
	if err != nil || count < 0 {
		return nil, errors.New("invalid resp array length")
	}
	args := make([]string, 0, count)
	for range count {
		hdr, err := reader.ReadString('\n')
		if err != nil {
			return nil, err
		}
		hdr = strings.TrimRight(hdr, "\r\n")
		if !strings.HasPrefix(hdr, "$") {
			return nil, errors.New("expected bulk string")
		}
		n, err := strconv.Atoi(hdr[1:])
		if err != nil || n < 0 {
			return nil, errors.New("invalid bulk length")
		}
		buf := make([]byte, n+2)
		if _, err := io.ReadFull(reader, buf); err != nil {
			return nil, err
		}
		args = append(args, string(buf[:n]))
	}
	return args, nil
}

func TestAdminSessionRedisURLValidationAndBounds(t *testing.T) {
	for _, bad := range []string{"", "http://127.0.0.1:6379/0", "redis://", "not-a-url"} {
		if _, err := adminSessionRedisOptions(bad); err == nil {
			t.Fatalf("adminSessionRedisOptions(%q) succeeded, want error", bad)
		}
	}
	secretURL := "redis://default:super-secret-pass@127.0.0.1:6379/2?dial_timeout=99s&max_retries=9"
	opts, err := adminSessionRedisOptions(secretURL)
	if err != nil {
		t.Fatalf("adminSessionRedisOptions valid URL failed: %v", err)
	}
	if opts.Protocol != 2 || !opts.ContextTimeoutEnabled || opts.MaxRetries != -1 {
		t.Fatalf("unexpected safety flags: protocol=%d ctx=%v retries=%d", opts.Protocol, opts.ContextTimeoutEnabled, opts.MaxRetries)
	}
	if opts.DialTimeout != adminSessionDialTimeout || opts.ReadTimeout != adminSessionCmdTimeout || opts.WriteTimeout != adminSessionCmdTimeout {
		t.Fatalf("timeouts were not clamped: dial=%v read=%v write=%v", opts.DialTimeout, opts.ReadTimeout, opts.WriteTimeout)
	}
	if opts.PoolSize != adminSessionPoolSize || opts.MaxActiveConns != adminSessionMaxActiveConn {
		t.Fatalf("pool bounds were not clamped: pool=%d maxActive=%d", opts.PoolSize, opts.MaxActiveConns)
	}
}

func TestRedisSessionStoreLifecycleCapacityExpiryAndHashing(t *testing.T) {
	fake := startFakeSessionRedis(t)
	store := newRedisSessionStoreFromURL(fake.url(), 2, nil)
	t.Cleanup(func() { _ = store.Close() })
	rs, ok := store.(*redisSessionStore)
	if !ok {
		t.Fatalf("expected *redisSessionStore, got %T", store)
	}
	now := time.Unix(1_700_000_000, 0)
	rs.now = func() time.Time { return now }

	ctx := context.Background()
	rawTokenA := "raw-secret-cookie-token-alpha"
	rawTokenB := "raw-secret-cookie-token-beta"
	rawTokenC := "raw-secret-cookie-token-gamma"

	if err := rs.Create(ctx, "", time.Minute); !errors.Is(err, errInvalidSessionTTL) {
		t.Fatalf("empty token Create err = %v, want invalid TTL", err)
	}
	if err := rs.Create(ctx, rawTokenA, 0); !errors.Is(err, errInvalidSessionTTL) {
		t.Fatalf("zero TTL Create err = %v, want invalid TTL", err)
	}
	if exists, err := rs.Exists(ctx, ""); err != nil || exists {
		t.Fatalf("empty token Exists = (%v,%v), want (false,nil)", exists, err)
	}
	if err := rs.Delete(ctx, ""); err != nil {
		t.Fatalf("empty token Delete err = %v, want nil", err)
	}

	if err := rs.Create(ctx, rawTokenA, 30*time.Second); err != nil {
		t.Fatalf("Create A failed: %v", err)
	}
	if err := rs.Create(ctx, rawTokenB, 2*time.Minute); err != nil {
		t.Fatalf("Create B failed: %v", err)
	}
	if err := rs.Create(ctx, rawTokenC, time.Minute); !errors.Is(err, errSessionCapacity) {
		t.Fatalf("Create C over capacity err = %v, want errSessionCapacity", err)
	}
	if exists, err := rs.Exists(ctx, rawTokenA); err != nil || !exists {
		t.Fatalf("Exists A = (%v,%v), want (true,nil)", exists, err)
	}

	// Ensure raw session cookie tokens never cross the wire to Redis.
	fake.mu.Lock()
	for _, seen := range fake.rawSeen {
		for _, tok := range []string{rawTokenA, rawTokenB, rawTokenC} {
			if strings.Contains(seen, tok) {
				fake.mu.Unlock()
				t.Fatalf("raw token leaked to Redis command: %s", seen)
			}
		}
	}
	fake.mu.Unlock()

	// Advance past A's TTL; A expires lazily and frees capacity for C.
	now = now.Add(31 * time.Second)
	if exists, err := rs.Exists(ctx, rawTokenA); err != nil || exists {
		t.Fatalf("expired Exists A = (%v,%v), want (false,nil)", exists, err)
	}
	if err := rs.Create(ctx, rawTokenC, time.Minute); err != nil {
		t.Fatalf("Create C after expiry failed: %v", err)
	}
	if err := rs.Delete(ctx, rawTokenC); err != nil {
		t.Fatalf("Delete C failed: %v", err)
	}
	if exists, err := rs.Exists(ctx, rawTokenC); err != nil || exists {
		t.Fatalf("deleted Exists C = (%v,%v), want (false,nil)", exists, err)
	}

	// Backend errors propagate instead of reporting missing/authenticated.
	fake.mu.Lock()
	fake.failNext = errors.New("boom")
	fake.mu.Unlock()
	if _, err := rs.Exists(ctx, rawTokenB); err == nil {
		t.Fatal("expected Redis error from Exists to propagate")
	}
	fake.mu.Lock()
	fake.failNext = errors.New("boom")
	fake.mu.Unlock()
	if err := rs.Create(ctx, rawTokenC, time.Minute); err == nil {
		t.Fatal("expected Redis error from Create to propagate")
	}
}

func TestAdminServerInvalidSessionRedisURLFailsClosedWithoutMemoryFallback(t *testing.T) {
	server := NewServer(Config{
		Address:         ":0",
		AdminUser:       "admin",
		AdminPassword:   "password-long-enough",
		AuthKey:         bytes.Repeat([]byte{0x11}, 32),
		SessionRedisURL: "http://invalid-scheme:6379/0",
	})
	t.Cleanup(func() { _ = server.Close() })
	mux := http.NewServeMux()
	server.RegisterRoutes(mux)

	health := httptest.NewRecorder()
	mux.ServeHTTP(health, httptest.NewRequest(http.MethodGet, PathHealthz, nil))
	if health.Code != http.StatusNoContent {
		t.Fatalf("health status = %d, want 204", health.Code)
	}

	loginReq := httptest.NewRequest(
		http.MethodPost,
		PathAuthLogin,
		strings.NewReader(`{"username":"admin","password":"password-long-enough"}`),
	)
	loginReq.Header.Set("Content-Type", "application/json")
	loginRec := httptest.NewRecorder()
	mux.ServeHTTP(loginRec, loginReq)
	if loginRec.Code != http.StatusServiceUnavailable {
		t.Fatalf("login status with invalid session Redis URL = %d, want 503", loginRec.Code)
	}

	sessReq := httptest.NewRequest(http.MethodGet, PathAuthSession, nil)
	sessReq.AddCookie(&http.Cookie{Name: sessionCookieName, Value: "any-token"})
	sessRec := httptest.NewRecorder()
	mux.ServeHTTP(sessRec, sessReq)
	if sessRec.Code != http.StatusServiceUnavailable {
		t.Fatalf("session status with invalid session Redis URL = %d, want 503", sessRec.Code)
	}
}

func TestRedisSessionStoreRealRedisIntegration(t *testing.T) {
	rawURL := strings.TrimSpace(os.Getenv("ADMIN_TEST_SESSION_REDIS_URL"))
	if rawURL == "" {
		t.Skip("ADMIN_TEST_SESSION_REDIS_URL is not set; skipping real Redis session integration test")
	}
	store := newRedisSessionStoreFromURL(rawURL, 4, nil)
	t.Cleanup(func() { _ = store.Close() })
	ctx := context.Background()
	tok := "integration-test-session-" + strconv.FormatInt(time.Now().UnixNano(), 10)
	if err := store.Create(ctx, tok, 30*time.Second); err != nil {
		t.Fatalf("Create failed: %v", err)
	}
	exists, err := store.Exists(ctx, tok)
	if err != nil || !exists {
		t.Fatalf("Exists = (%v,%v), want (true,nil)", exists, err)
	}
	if err := store.Delete(ctx, tok); err != nil {
		t.Fatalf("Delete failed: %v", err)
	}
	exists, err = store.Exists(ctx, tok)
	if err != nil || exists {
		t.Fatalf("Exists after delete = (%v,%v), want (false,nil)", exists, err)
	}
}

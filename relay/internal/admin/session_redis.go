// Redis-backed SessionStore for administrator sessions with bounded capacity
// and fail-closed error semantics.

package admin

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"log/slog"
	"net/url"
	"strings"
	"time"

	"github.com/redis/go-redis/v9"
)

const (
	adminSessionIndexKey      = "admin:session:index"
	adminSessionDialTimeout   = 2 * time.Second
	adminSessionCmdTimeout    = 2 * time.Second
	adminSessionPoolTimeout   = 2 * time.Second
	adminSessionPoolSize      = 64
	adminSessionMaxActiveConn = 64
)

var errInvalidSessionTTL = errors.New("admin session TTL must be positive")

// createSessionScript atomically prunes expired session digests, enforces
// maxSessions on active entries, records the new digest with its expiry
// timestamp (ms), and keeps the index TTL at least as long as its longest entry.
const createSessionScript = `
local now = tonumber(ARGV[1])
local expiresAt = tonumber(ARGV[2])
local ttl = expiresAt - now
if ttl <= 0 then
  return -1
end
redis.call('ZREMRANGEBYSCORE', KEYS[1], '-inf', now)
local existing = redis.call('ZSCORE', KEYS[1], ARGV[4])
if not existing and redis.call('ZCARD', KEYS[1]) >= tonumber(ARGV[3]) then
  return 0
end
redis.call('ZADD', KEYS[1], expiresAt, ARGV[4])
local currentTTL = redis.call('PTTL', KEYS[1])
if currentTTL < ttl then
  redis.call('PEXPIRE', KEYS[1], ttl)
end
return 1
`

// redisSessionStore stores SHA-256 digests of administrator session tokens in
// a Redis sorted set scored by expiry timestamp in Unix milliseconds.
type redisSessionStore struct {
	client      *redis.Client
	maxSessions int
	now         func() time.Time
}

// adminSessionRedisOptions parses and validates ADMIN_SESSION_REDIS_URL while
// enforcing process-owned timeouts, single-attempt semantics, and pool bounds.
// Errors omit raw URLs so credentials are never leaked to logs.
func adminSessionRedisOptions(rawURL string) (*redis.Options, error) {
	trimmed := strings.TrimSpace(rawURL)
	parsed, err := url.Parse(trimmed)
	if err != nil || (parsed.Scheme != "redis" && parsed.Scheme != "rediss") || parsed.Host == "" {
		return nil, errors.New("ADMIN_SESSION_REDIS_URL must be a valid redis:// or rediss:// URL")
	}
	opts, err := redis.ParseURL(trimmed)
	if err != nil {
		return nil, errors.New("ADMIN_SESSION_REDIS_URL could not be parsed")
	}
	opts.Protocol = 2
	opts.ContextTimeoutEnabled = true
	opts.MaxRetries = -1
	opts.DialTimeout = adminSessionDialTimeout
	opts.ReadTimeout = adminSessionCmdTimeout
	opts.WriteTimeout = adminSessionCmdTimeout
	opts.PoolTimeout = adminSessionPoolTimeout
	opts.PoolSize = adminSessionPoolSize
	opts.MaxActiveConns = adminSessionMaxActiveConn
	return opts, nil
}

// newRedisSessionStoreFromURL returns a Redis-backed SessionStore when rawURL
// is valid. Invalid URLs fail closed via unavailableSessionStore instead of
// falling back to process-local memory. Transient connectivity errors are
// logged at startup and remain fail-closed on every auth operation until Redis
// becomes reachable.
func newRedisSessionStoreFromURL(rawURL string, maxSessions int, logger *slog.Logger) SessionStore {
	if logger == nil {
		logger = slog.Default()
	}
	opts, err := adminSessionRedisOptions(rawURL)
	if err != nil {
		logger.Warn("admin session Redis URL invalid; admin auth will fail closed",
			"component", "admin-session", "error", err)
		return unavailableSessionStore{}
	}
	if maxSessions <= 0 {
		maxSessions = defaultMaxSessions
	}
	client := redis.NewClient(opts)
	ctx, cancel := context.WithTimeout(context.Background(), adminSessionDialTimeout)
	defer cancel()
	if err := client.Ping(ctx).Err(); err != nil {
		logger.Warn("admin session Redis unreachable at startup; auth requests will fail closed until reachable",
			"component", "admin-session")
	}
	return &redisSessionStore{
		client:      client,
		maxSessions: maxSessions,
		now:         time.Now,
	}
}

// sessionTokenDigest returns the hex-encoded SHA-256 digest of token so raw
// session cookie values are never persisted in Redis.
func sessionTokenDigest(token string) string {
	sum := sha256.Sum256([]byte(token))
	return hex.EncodeToString(sum[:])
}

// Create stores token's digest in Redis with an atomic capacity check.
// Returns errSessionCapacity when maxSessions active sessions already exist.
func (r *redisSessionStore) Create(ctx context.Context, token string, ttl time.Duration) error {
	if token == "" || ttl <= 0 {
		return errInvalidSessionTTL
	}
	nowMs := r.now().UnixMilli()
	expiresAtMs := nowMs + ttl.Milliseconds()
	if expiresAtMs <= nowMs {
		expiresAtMs = nowMs + 1
	}
	res, err := r.client.Eval(
		ctx,
		createSessionScript,
		[]string{adminSessionIndexKey},
		nowMs,
		expiresAtMs,
		r.maxSessions,
		sessionTokenDigest(token),
	).Int64()
	if err != nil {
		return err
	}
	switch res {
	case 1:
		return nil
	case 0:
		return errSessionCapacity
	default:
		return errInvalidSessionTTL
	}
}

// Exists checks whether token's digest is present and unexpired in Redis.
// Expired entries are removed lazily. Redis errors propagate for fail-closed handling.
func (r *redisSessionStore) Exists(ctx context.Context, token string) (bool, error) {
	if token == "" {
		return false, nil
	}
	digest := sessionTokenDigest(token)
	score, err := r.client.ZScore(ctx, adminSessionIndexKey, digest).Result()
	if errors.Is(err, redis.Nil) {
		return false, nil
	}
	if err != nil {
		return false, err
	}
	nowMs := float64(r.now().UnixMilli())
	if score <= nowMs {
		_ = r.client.ZRem(ctx, adminSessionIndexKey, digest).Err()
		return false, nil
	}
	return true, nil
}

// Delete removes token's digest from Redis on administrator logout.
func (r *redisSessionStore) Delete(ctx context.Context, token string) error {
	if token == "" {
		return nil
	}
	return r.client.ZRem(ctx, adminSessionIndexKey, sessionTokenDigest(token)).Err()
}

// Close closes the underlying Redis client pool.
func (r *redisSessionStore) Close() error {
	if r.client == nil {
		return nil
	}
	return r.client.Close()
}

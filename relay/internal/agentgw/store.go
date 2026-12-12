package agentgw

import (
	"context"
	"errors"
	"sort"
	"sync"
	"time"

	"github.com/ssh-mobile/relay/internal/sandbox"
)

var (
	ErrAccountNotFound = errors.New("account not found")
	ErrAccountExists   = errors.New("account email already registered")
	ErrDeviceNotBound  = errors.New("device is not bound to account")
	ErrReplayDetected  = errors.New("proof nonce replay detected")
)

// Account represents a cloud-agent user account.
// PasswordHash stores PBKDF2-SHA256 derived bytes; plaintext passwords and
// BYOK API keys are never persisted.
type Account struct {
	ID              string             `json:"account_id"`
	Email           string             `json:"email"`
	PasswordHash    string             `json:"-"`
	PasswordSalt    string             `json:"-"`
	EmailVerifiedAt *time.Time         `json:"email_verified_at,omitempty"`
	MaxActiveRuns   int                `json:"max_active_runs"`
	EgressMode      sandbox.EgressMode `json:"egress_mode"`
	CreatedAt       time.Time          `json:"created_at"`
}

// BoundDevice links a client's Ed25519 public key to an Account.
type BoundDevice struct {
	AccountID  string    `json:"account_id"`
	DeviceID   string    `json:"device_id"`
	PublicKey  []byte    `json:"-"`
	BoundAt    time.Time `json:"bound_at"`
	LastSeenAt time.Time `json:"last_seen_at"`
}

// Store owns the agent_control schema (accounts, bound devices, anti-replay
// nonces). Production deployments MUST open MySQL and fail closed on error;
// MemoryStore is used only for deterministic unit tests.
type Store interface {
	CreateAccount(ctx context.Context, acct Account) error
	GetAccountByEmail(ctx context.Context, email string) (Account, error)
	GetAccountByID(ctx context.Context, id string) (Account, error)
	ListAccounts(ctx context.Context) ([]Account, error)
	UpdateAccountPolicy(ctx context.Context, id string, maxActiveRuns int, egressMode sandbox.EgressMode) error
	BindDevice(ctx context.Context, dev BoundDevice) error
	GetBoundDevice(ctx context.Context, accountID, deviceID string) (BoundDevice, error)
	ConsumeNonce(ctx context.Context, scope, nonce string, ttl time.Duration) error
}

// AgentControlSchemaSQL defines the dedicated MySQL schema for agent-gateway.
// Separate from Relay's schema and Analytics DB.
const AgentControlSchemaSQL = `
CREATE TABLE IF NOT EXISTS agent_accounts (
  account_id VARCHAR(64) PRIMARY KEY,
  email VARCHAR(255) NOT NULL UNIQUE,
  password_hash VARCHAR(128) NOT NULL,
  password_salt VARCHAR(64) NOT NULL,
  email_verified_at TIMESTAMP NULL,
  max_active_runs INT NOT NULL DEFAULT 2,
  egress_mode VARCHAR(16) NOT NULL DEFAULT 'blacklist',
  created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS agent_bound_devices (
  account_id VARCHAR(64) NOT NULL,
  device_id VARCHAR(128) NOT NULL,
  ed25519_pub_key VARBINARY(32) NOT NULL,
  bound_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  last_seen_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (account_id, device_id)
);
CREATE TABLE IF NOT EXISTS agent_nonces (
 digest BINARY(32) PRIMARY KEY,
 expires_at DATETIME(6) NOT NULL,
 INDEX expiry(expires_at)
);
`

// MemoryStore is a concurrency-safe in-memory Store for unit tests.
type MemoryStore struct {
	mu       sync.RWMutex
	accounts map[string]Account
	byEmail  map[string]string
	devices  map[string]BoundDevice
	nonces   map[string]time.Time
}

func NewMemoryStore() *MemoryStore {
	return &MemoryStore{
		accounts: make(map[string]Account),
		byEmail:  make(map[string]string),
		devices:  make(map[string]BoundDevice),
		nonces:   make(map[string]time.Time),
	}
}

func (m *MemoryStore) CreateAccount(_ context.Context, acct Account) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	if _, exists := m.byEmail[acct.Email]; exists {
		return ErrAccountExists
	}
	m.accounts[acct.ID] = acct
	m.byEmail[acct.Email] = acct.ID
	return nil
}

func (m *MemoryStore) GetAccountByEmail(_ context.Context, email string) (Account, error) {
	m.mu.RLock()
	defer m.mu.RUnlock()
	id, ok := m.byEmail[email]
	if !ok {
		return Account{}, ErrAccountNotFound
	}
	return m.accounts[id], nil
}

func (m *MemoryStore) GetAccountByID(_ context.Context, id string) (Account, error) {
	m.mu.RLock()
	defer m.mu.RUnlock()
	acct, ok := m.accounts[id]
	if !ok {
		return Account{}, ErrAccountNotFound
	}
	return acct, nil
}

func (m *MemoryStore) ListAccounts(_ context.Context) ([]Account, error) {
	m.mu.RLock()
	out := make([]Account, 0, len(m.accounts))
	for _, acct := range m.accounts {
		out = append(out, acct)
	}
	m.mu.RUnlock()
	sort.Slice(out, func(i, j int) bool { return out[i].ID < out[j].ID })
	return out, nil
}

func (m *MemoryStore) UpdateAccountPolicy(_ context.Context, id string, maxActiveRuns int, egressMode sandbox.EgressMode) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	acct, ok := m.accounts[id]
	if !ok {
		return ErrAccountNotFound
	}
	if maxActiveRuns > 0 {
		acct.MaxActiveRuns = maxActiveRuns
	}
	if egressMode != "" {
		acct.EgressMode = egressMode
	}
	m.accounts[id] = acct
	return nil
}

func (m *MemoryStore) BindDevice(_ context.Context, dev BoundDevice) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.devices[dev.AccountID+":"+dev.DeviceID] = dev
	return nil
}

func (m *MemoryStore) GetBoundDevice(_ context.Context, accountID, deviceID string) (BoundDevice, error) {
	m.mu.RLock()
	defer m.mu.RUnlock()
	dev, ok := m.devices[accountID+":"+deviceID]
	if !ok {
		return BoundDevice{}, ErrDeviceNotBound
	}
	return dev, nil
}

func (m *MemoryStore) ConsumeNonce(_ context.Context, scope, nonce string, ttl time.Duration) error {
	now := time.Now().UTC()
	key := scope + ":" + nonce
	m.mu.Lock()
	defer m.mu.Unlock()
	for k, exp := range m.nonces {
		if now.After(exp) {
			delete(m.nonces, k)
		}
	}
	if _, exists := m.nonces[key]; exists {
		return ErrReplayDetected
	}
	m.nonces[key] = now.Add(ttl)
	return nil
}

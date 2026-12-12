package agentgw

import (
	"context"
	"crypto/sha256"
	"database/sql"
	"errors"
	"strings"
	"time"

	"github.com/go-sql-driver/mysql"
	"github.com/ssh-mobile/relay/internal/sandbox"
)

type MySQLStore struct{ db *sql.DB }

func (s *MySQLStore) Close() error { return s.db.Close() }

func OpenMySQL(ctx context.Context, dsn string) (*MySQLStore, error) {
	cfg, err := mysql.ParseDSN(dsn)
	if err != nil || cfg.DBName != "agent_control" {
		return nil, errors.New("agent_control database required")
	}
	cfg.ParseTime = true
	cfg.MultiStatements = false
	connector, err := mysql.NewConnector(cfg)
	if err != nil {
		return nil, err
	}
	db := sql.OpenDB(connector)
	db.SetMaxOpenConns(16)
	for _, stmt := range strings.Split(AgentControlSchemaSQL, ";") {
		if strings.TrimSpace(stmt) == "" {
			continue
		}
		if _, err = db.ExecContext(ctx, stmt); err != nil {
			db.Close()
			return nil, err
		}
	}
	return &MySQLStore{db}, nil
}
func duplicate(err error) bool {
	var e *mysql.MySQLError
	return errors.As(err, &e) && e.Number == 1062
}

const cols = "account_id,email,password_hash,password_salt,email_verified_at,max_active_runs,egress_mode,created_at"

func (s *MySQLStore) CreateAccount(ctx context.Context, a Account) error {
	_, err := s.db.ExecContext(ctx, "INSERT INTO agent_accounts ("+cols+") VALUES (?,?,?,?,?,?,?,?)", a.ID, a.Email, a.PasswordHash, a.PasswordSalt, a.EmailVerifiedAt, a.MaxActiveRuns, a.EgressMode, a.CreatedAt)
	if duplicate(err) {
		return ErrAccountExists
	}
	return err
}

type scanner interface{ Scan(...any) error }

func scanAccount(row scanner) (Account, error) {
	var a Account
	err := row.Scan(&a.ID, &a.Email, &a.PasswordHash, &a.PasswordSalt, &a.EmailVerifiedAt, &a.MaxActiveRuns, &a.EgressMode, &a.CreatedAt)
	if errors.Is(err, sql.ErrNoRows) {
		return Account{}, ErrAccountNotFound
	}
	return a, err
}
func (s *MySQLStore) GetAccountByID(ctx context.Context, id string) (Account, error) {
	return scanAccount(s.db.QueryRowContext(ctx, "SELECT "+cols+" FROM agent_accounts WHERE account_id=?", id))
}
func (s *MySQLStore) GetAccountByEmail(ctx context.Context, email string) (Account, error) {
	return scanAccount(s.db.QueryRowContext(ctx, "SELECT "+cols+" FROM agent_accounts WHERE email=?", email))
}
func (s *MySQLStore) ListAccounts(ctx context.Context) ([]Account, error) {
	rows, err := s.db.QueryContext(ctx, "SELECT "+cols+" FROM agent_accounts ORDER BY account_id")
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []Account{}
	for rows.Next() {
		a, err := scanAccount(rows)
		if err != nil {
			return nil, err
		}
		out = append(out, a)
	}
	return out, rows.Err()
}
func (s *MySQLStore) UpdateAccountPolicy(ctx context.Context, id string, limit int, mode sandbox.EgressMode) error {
	_, err := s.db.ExecContext(ctx, "UPDATE agent_accounts SET max_active_runs=IF(?>0,?,max_active_runs),egress_mode=IF(?='',egress_mode,?) WHERE account_id=?", limit, limit, mode, mode, id)
	if err != nil {
		return err
	}
	_, err = s.GetAccountByID(ctx, id)
	return err
}
func (s *MySQLStore) BindDevice(ctx context.Context, d BoundDevice) error {
	_, err := s.db.ExecContext(ctx, "INSERT INTO agent_bound_devices(account_id,device_id,ed25519_pub_key,bound_at,last_seen_at) VALUES(?,?,?,?,?) ON DUPLICATE KEY UPDATE ed25519_pub_key=?,last_seen_at=?", d.AccountID, d.DeviceID, d.PublicKey, d.BoundAt, d.LastSeenAt, d.PublicKey, d.LastSeenAt)
	return err
}
func (s *MySQLStore) GetBoundDevice(ctx context.Context, account, id string) (BoundDevice, error) {
	var d BoundDevice
	err := s.db.QueryRowContext(ctx, "SELECT account_id,device_id,ed25519_pub_key,bound_at,last_seen_at FROM agent_bound_devices WHERE account_id=? AND device_id=?", account, id).Scan(&d.AccountID, &d.DeviceID, &d.PublicKey, &d.BoundAt, &d.LastSeenAt)
	if errors.Is(err, sql.ErrNoRows) {
		return BoundDevice{}, ErrDeviceNotBound
	}
	return d, err
}
func (s *MySQLStore) ConsumeNonce(ctx context.Context, scope, nonce string, ttl time.Duration) error {
	key := sha256.Sum256([]byte(scope + "\x00" + nonce))
	if _, err := s.db.ExecContext(ctx, "DELETE FROM agent_nonces WHERE expires_at <= UTC_TIMESTAMP(6) LIMIT 500"); err != nil {
		return err
	}
	_, err := s.db.ExecContext(ctx, "INSERT INTO agent_nonces(digest,expires_at) VALUES(?,TIMESTAMPADD(MICROSECOND,?,UTC_TIMESTAMP(6)))", key[:], ttl.Microseconds())
	if duplicate(err) {
		return ErrReplayDetected
	}
	return err
}

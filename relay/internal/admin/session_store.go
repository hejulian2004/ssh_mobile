// Administrator session store interface.

package admin

import (
	"context"
	"errors"
	"time"
)

var (
	errSessionCapacity         = errors.New("admin session store at capacity")
	errSessionStoreUnavailable = errors.New("admin session store unavailable")
)

// SessionStore manages active administrator session tokens.
type SessionStore interface {
	// Create stores a new session token with the given TTL.
	Create(ctx context.Context, token string, ttl time.Duration) error
	// Exists checks if a session token is active and unexpired.
	Exists(ctx context.Context, token string) (bool, error)
	// Delete removes a session token (on logout).
	Delete(ctx context.Context, token string) error
	// Close releases any resources held by the session store.
	Close() error
}

// unavailableSessionStore fails every session operation closed so a misconfigured
// Redis session store never silently degrades to process-local memory.
type unavailableSessionStore struct{}

// Create rejects session creation when the configured store could not initialize.
func (unavailableSessionStore) Create(context.Context, string, time.Duration) error {
	return errSessionStoreUnavailable
}

// Exists rejects session verification when the configured store could not initialize.
func (unavailableSessionStore) Exists(context.Context, string) (bool, error) {
	return false, errSessionStoreUnavailable
}

// Delete reports unavailability when the configured store could not initialize.
func (unavailableSessionStore) Delete(context.Context, string) error {
	return errSessionStoreUnavailable
}

// Close is a no-op because no backend resources were acquired.
func (unavailableSessionStore) Close() error {
	return nil
}

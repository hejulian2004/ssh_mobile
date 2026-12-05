package agentgw

import (
	"crypto/ed25519"
	"crypto/hmac"
	"crypto/pbkdf2"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/base64"
	"encoding/hex"
	"errors"
	"fmt"
	"strconv"
	"strings"
	"time"
)

const (
	pbkdf2Iterations = 210000
	pbkdf2KeyLen     = 32
	tokenTTL         = 1 * time.Hour
	maxProofSkew     = 300 * time.Second
)

// HashPassword derives a salted PBKDF2-SHA256 hash.
func HashPassword(password string) (hashHex string, saltHex string, err error) {
	if len(password) < 8 {
		return "", "", errors.New("password must be at least 8 characters")
	}
	salt := make([]byte, 16)
	if _, err := rand.Read(salt); err != nil {
		return "", "", err
	}
	dk, err := pbkdf2.Key(sha256.New, password, salt, pbkdf2Iterations, pbkdf2KeyLen)
	if err != nil {
		return "", "", err
	}
	return hex.EncodeToString(dk), hex.EncodeToString(salt), nil
}

// VerifyPassword compares a candidate password in constant time.
func VerifyPassword(password, hashHex, saltHex string) bool {
	salt, err := hex.DecodeString(saltHex)
	if err != nil {
		return false
	}
	expected, err := hex.DecodeString(hashHex)
	if err != nil {
		return false
	}
	actual, err := pbkdf2.Key(sha256.New, password, salt, pbkdf2Iterations, pbkdf2KeyLen)
	if err != nil {
		return false
	}
	return subtle.ConstantTimeCompare(actual, expected) == 1
}

// IssueAccessToken signs a compact HMAC-SHA256 bearer token: `v1.<accountId>.<expUnix>.<sigB64>`.
func IssueAccessToken(secret []byte, accountID string, now time.Time) (string, time.Time) {
	exp := now.UTC().Add(tokenTTL)
	payload := fmt.Sprintf("v1.%s.%d", accountID, exp.Unix())
	mac := hmac.New(sha256.New, secret)
	mac.Write([]byte(payload))
	sig := base64.RawURLEncoding.EncodeToString(mac.Sum(nil))
	return payload + "." + sig, exp
}

// VerifyAccessToken validates signature and expiry, returning accountID.
func VerifyAccessToken(secret []byte, token string, now time.Time) (string, error) {
	parts := strings.Split(token, ".")
	if len(parts) != 4 || parts[0] != "v1" {
		return "", errors.New("malformed token")
	}
	payload := strings.Join(parts[:3], ".")
	mac := hmac.New(sha256.New, secret)
	mac.Write([]byte(payload))
	expected := mac.Sum(nil)
	got, err := base64.RawURLEncoding.DecodeString(parts[3])
	if err != nil || subtle.ConstantTimeCompare(expected, got) != 1 {
		return "", errors.New("invalid token signature")
	}
	expUnix, err := strconv.ParseInt(parts[2], 10, 64)
	if err != nil || now.UTC().Unix() > expUnix {
		return "", errors.New("token expired")
	}
	return parts[1], nil
}

// VerifyDeviceProof verifies the Ed25519 signature over `METHOD\nPATH\nTS\nNONCE`
// within ±300s clock skew.
func VerifyDeviceProof(pubKey []byte, method, path, tsRaw, nonce, proofB64 string, now time.Time) error {
	if len(pubKey) != ed25519.PublicKeySize {
		return errors.New("invalid device public key length")
	}
	ts, err := strconv.ParseInt(tsRaw, 10, 64)
	if err != nil {
		return errors.New("invalid timestamp")
	}
	diff := now.UTC().Sub(time.Unix(ts, 0).UTC())
	if diff < -maxProofSkew || diff > maxProofSkew {
		return errors.New("timestamp skew exceeded")
	}
	if len(nonce) < 8 || len(nonce) > 128 {
		return errors.New("invalid nonce")
	}
	sig, err := base64.RawURLEncoding.DecodeString(proofB64)
	if err != nil {
		sig, err = base64.StdEncoding.DecodeString(proofB64)
		if err != nil {
			return errors.New("invalid proof encoding")
		}
	}
	msg := fmt.Sprintf("%s\n%s\n%s\n%s", method, path, tsRaw, nonce)
	if !ed25519.Verify(ed25519.PublicKey(pubKey), []byte(msg), sig) {
		return errors.New("invalid device proof signature")
	}
	return nil
}

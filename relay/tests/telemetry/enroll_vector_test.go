// Golden-vector contract tests for POST /api/v1/telemetry/enroll and
// POST /api/v1/telemetry/enroll/rotate Ed25519 request signatures.

package telemetry_test

import (
	"crypto/ed25519"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"os"
	"path/filepath"
	"strconv"
	"testing"
)

type enrollVectorFile struct {
	Method             string `json:"method"`
	SignatureAlgorithm string `json:"signatureAlgorithm"`
	Encoding           string `json:"encoding"`
	TranscriptPattern  string `json:"transcriptPattern"`
	Vectors            []struct {
		SeedHex        string `json:"seedHex"`
		DeviceID       string `json:"deviceId"`
		TranscriptPath string `json:"transcriptPath"`
		PublicKey      string `json:"publicKey"`
		Timestamp      int64  `json:"timestamp"`
		Nonce          string `json:"nonce"`
		Transcript     string `json:"transcript"`
		Signature      string `json:"signature"`
	} `json:"vectors"`
}

// TestEnrollmentGoldenVectors verifies that contracts/telemetry/enroll_vectors.json
// matches Relay's exact Ed25519 proof transcript and unpadded base64url encoding.
func TestEnrollmentGoldenVectors(t *testing.T) {
	candidates := []string{
		"../../../contracts/telemetry/enroll_vectors.json",
		"../../contracts/telemetry/enroll_vectors.json",
		"contracts/telemetry/enroll_vectors.json",
	}

	var data []byte
	for _, p := range candidates {
		abs, err := filepath.Abs(p)
		if err == nil {
			if raw, readErr := os.ReadFile(abs); readErr == nil {
				data = raw
				break
			}
		}
	}
	if data == nil {
		t.Fatal("could not load enroll_vectors.json from any candidate path")
	}

	var vf enrollVectorFile
	if err := json.Unmarshal(data, &vf); err != nil {
		t.Fatalf("unmarshal enroll_vectors.json: %v", err)
	}
	if len(vf.Vectors) == 0 {
		t.Fatal("expected at least one vector in enroll_vectors.json")
	}

	for _, v := range vf.Vectors {
		t.Run(v.DeviceID, func(t *testing.T) {
			seed, err := hex.DecodeString(v.SeedHex)
			if err != nil || len(seed) != ed25519.SeedSize {
				t.Fatalf("invalid seedHex: %v", err)
			}
			privateKey := ed25519.NewKeyFromSeed(seed)
			publicKey := privateKey.Public().(ed25519.PublicKey)
			wantPub := base64.RawURLEncoding.EncodeToString(publicKey)
			if v.PublicKey != wantPub {
				t.Fatalf("publicKey = %s, want %s", v.PublicKey, wantPub)
			}

			wantTranscript := "POST\n" + v.TranscriptPath + "\n" + strconv.FormatInt(v.Timestamp, 10) + "\n" + v.Nonce
			if v.Transcript != wantTranscript {
				t.Fatalf("transcript = %q, want %q", v.Transcript, wantTranscript)
			}

			sig, err := base64.RawURLEncoding.DecodeString(v.Signature)
			if err != nil || len(sig) != ed25519.SignatureSize {
				t.Fatalf("invalid signature encoding: %v", err)
			}
			if !ed25519.Verify(publicKey, []byte(wantTranscript), sig) {
				t.Fatalf("ed25519 signature verification failed for %s", v.DeviceID)
			}

			tamperedPath := "POST\n" + v.TranscriptPath + "/tampered\n" + strconv.FormatInt(v.Timestamp, 10) + "\n" + v.Nonce
			if ed25519.Verify(publicKey, []byte(tamperedPath), sig) {
				t.Fatal("ed25519 signature unexpectedly verified tampered transcriptPath")
			}
			tamperedTime := "POST\n" + v.TranscriptPath + "\n" + strconv.FormatInt(v.Timestamp+1, 10) + "\n" + v.Nonce
			if ed25519.Verify(publicKey, []byte(tamperedTime), sig) {
				t.Fatal("ed25519 signature unexpectedly verified tampered timestamp")
			}
		})
	}
}

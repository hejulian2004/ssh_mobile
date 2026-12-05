package sandbox

import (
	"context"
	"errors"
	"fmt"
	"regexp"
	"time"
)

// EgressMode controls outbound network policy for a user's Sandbox.
type EgressMode string

const (
	EgressModeBlacklist EgressMode = "blacklist"
	EgressModeWhitelist EgressMode = "whitelist"
)

// Default per-account Sandbox resource bounds from ADR-038.
// DefaultAutoDeleteAfterDays is 0 (disabled): Sandboxes and workspace volumes
// are NOT automatically deleted unless an administrator explicitly configures
// a positive retention period.
const (
	DefaultCPUQuotaCores       = 1.0
	DefaultMemoryLimitMB       = 2048
	DefaultVolumeQuotaGB       = 10
	DefaultPidsLimit           = 256
	DefaultIdleStopAfter       = 15 * time.Minute
	DefaultAutoDeleteAfterDays = 0
)

// RetentionPolicy holds administrator-configurable Sandbox deletion settings.
// AutoDeleteAfterDays == 0 disables automatic deletion (default).
type RetentionPolicy struct {
	AutoDeleteAfterDays int `json:"auto_delete_after_days"`
}

var validAccountID = regexp.MustCompile(`^[A-Za-z0-9._-]{1,64}$`)

// SandboxSpec defines the immutable security and resource parameters for one
// account's Sandbox container.
type SandboxSpec struct {
	AccountID     string     `json:"account_id"`
	Image         string     `json:"image"`
	CPUQuotaCores float64    `json:"cpu_quota_cores"`
	MemoryLimitMB int        `json:"memory_limit_mb"`
	VolumeQuotaGB int        `json:"volume_quota_gb"`
	PidsLimit     int        `json:"pids_limit"`
	EgressMode    EgressMode `json:"egress_mode"`
	EgressNetwork string     `json:"egress_network"`
}

// Validate checks hard security and resource boundaries (fail closed).
func (s SandboxSpec) Validate() error {
	if !validAccountID.MatchString(s.AccountID) {
		return errors.New("invalid account_id")
	}
	if s.Image == "" {
		return errors.New("sandbox image is required")
	}
	if s.CPUQuotaCores <= 0 || s.CPUQuotaCores > 8 {
		return errors.New("cpu_quota_cores out of bounds")
	}
	if s.MemoryLimitMB < 256 || s.MemoryLimitMB > 16384 {
		return errors.New("memory_limit_mb out of bounds")
	}
	if s.PidsLimit < 32 || s.PidsLimit > 2048 {
		return errors.New("pids_limit out of bounds")
	}
	if s.EgressNetwork == "" || s.EgressNetwork == "host" {
		return errors.New("sandbox must attach to a dedicated egress bridge, never host network")
	}
	if s.EgressMode != EgressModeBlacklist && s.EgressMode != EgressModeWhitelist {
		return fmt.Errorf("unsupported egress mode: %q", s.EgressMode)
	}
	return nil
}

// BuildDockerRunscArgs builds hardened Docker CLI arguments for gVisor (runsc).
// Keeps every security boundary explicit and verifiable in unit tests.
func BuildDockerRunscArgs(spec SandboxSpec, sandboxID string) ([]string, error) {
	if err := spec.Validate(); err != nil {
		return nil, err
	}
	volumeName := "agent-ws-" + spec.AccountID
	return []string{
		"run", "-d",
		"--name", sandboxID,
		"--runtime=runsc",
		"--user", "10001:10001",
		"--read-only",
		"--cap-drop=ALL",
		"--security-opt=no-new-privileges:true",
		fmt.Sprintf("--cpus=%.2f", spec.CPUQuotaCores),
		fmt.Sprintf("--memory=%dm", spec.MemoryLimitMB),
		fmt.Sprintf("--pids-limit=%d", spec.PidsLimit),
		"--network", spec.EgressNetwork,
		"--tmpfs", "/tmp:rw,noexec,nosuid,size=256m",
		"-v", volumeName + ":/workspace:rw",
		"-e", "SANDBOX_ACCOUNT_ID=" + spec.AccountID,
		"-e", "SANDBOX_ID=" + sandboxID,
		"-e", "SANDBOX_EGRESS_MODE=" + string(spec.EgressMode),
		spec.Image,
	}, nil
}

// SandboxState describes the lifecycle state of a per-account Sandbox.
type SandboxState string

const (
	StateRunning   SandboxState = "running"
	StateStopped   SandboxState = "stopped"
	StateDestroyed SandboxState = "destroyed"
)

// SandboxInfo is the observable runtime status of one account's Sandbox.
type SandboxInfo struct {
	SandboxID    string       `json:"sandbox_id"`
	AccountID    string       `json:"account_id"`
	State        SandboxState `json:"state"`
	Endpoint     string       `json:"endpoint"`
	EgressMode   EgressMode   `json:"egress_mode"`
	ActiveRuns   int          `json:"active_runs"`
	LastActiveAt time.Time    `json:"last_active_at"`
	CreatedAt    time.Time    `json:"created_at"`
}

// SandboxDriver abstracts the container/microVM runtime so Firecracker or Kata
// can replace Docker+gVisor without changing gateway or protocol code.
type SandboxDriver interface {
	Ensure(ctx context.Context, spec SandboxSpec) (SandboxInfo, error)
	Stop(ctx context.Context, accountID string) error
	Destroy(ctx context.Context, accountID string, deleteVolume bool) error
	Status(ctx context.Context, accountID string) (SandboxInfo, bool, error)
}

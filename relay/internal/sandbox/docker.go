package sandbox

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/http/httputil"
	"net/url"
	"os/exec"
	"strconv"
	"strings"
	"sync"
	"time"
)

// DockerDriver runs only on the compute node. The published port is host-local.
type DockerDriver struct {
	Provider     string
	HostProvider bool
	MemoryMB     int
	mu           sync.Mutex
}

func (d *DockerDriver) runtimeOptions(spec *SandboxSpec, host string) ([]string, error) {
	if d.MemoryMB != 0 {
		if d.MemoryMB < 256 || d.MemoryMB > spec.MemoryLimitMB {
			return nil, errors.New("invalid sandbox memory cap")
		}
		spec.MemoryLimitMB = d.MemoryMB
	}
	if d.HostProvider {
		return []string{"--add-host", host + ":host-gateway"}, nil
	}
	return nil, nil
}

func docker(ctx context.Context, args ...string) (string, error) {
	ctx, cancel := context.WithTimeout(ctx, 45*time.Second)
	defer cancel()
	data, err := exec.CommandContext(ctx, "docker", args...).Output()
	if err != nil {
		return "", errors.New("container operation failed")
	}
	return strings.TrimSpace(string(data)), nil
}

type containerInfo struct {
	Config struct {
		Labels map[string]string
		Env    []string
	}
	State           struct{ Running bool }
	NetworkSettings struct {
		Ports map[string][]struct{ HostIp, HostPort string }
	}
}

func inspect(ctx context.Context, id string) (SandboxInfo, string, error) {
	var info SandboxInfo
	if !validAccountID.MatchString(id) {
		return info, "", errors.New("invalid account")
	}
	name := "sb-" + id
	raw, err := docker(ctx, "container", "inspect", name)
	if err != nil {
		return info, "", err
	}
	var result []containerInfo
	if json.Unmarshal([]byte(raw), &result) != nil || len(result) != 1 || result[0].Config.Labels["ssh-mobile.agent.account"] != id {
		return info, "", errors.New("container ownership mismatch")
	}
	c := result[0]
	info = SandboxInfo{AccountID: id, SandboxID: name, State: StateStopped, EgressMode: EgressMode(c.Config.Labels["ssh-mobile.agent.egress"])}
	var token string
	for _, e := range c.Config.Env {
		if v, ok := strings.CutPrefix(e, "SANDBOX_INTERNAL_TOKEN="); ok {
			token = v
		}
	}
	if c.State.Running {
		ports := c.NetworkSettings.Ports["8081/tcp"]
		if len(ports) != 1 || ports[0].HostIp != "127.0.0.1" || len(token) != 64 {
			return SandboxInfo{}, "", errors.New("invalid sandbox binding")
		}
		info.State = StateRunning
		info.Endpoint = "http://127.0.0.1:" + ports[0].HostPort
	}
	return info, token, nil
}

func (d *DockerDriver) Ensure(ctx context.Context, s SandboxSpec) (SandboxInfo, error) {
	if err := s.Validate(); err != nil {
		return SandboxInfo{}, err
	}
	provider, err := url.Parse(d.Provider)
	if err != nil || provider.Scheme != "https" || provider.Host == "" || provider.User != nil || provider.RawQuery != "" || provider.Fragment != "" {
		return SandboxInfo{}, errors.New("HTTPS provider required")
	}
	d.mu.Lock()
	defer d.mu.Unlock()
	name := "sb-" + s.AccountID
	existing, err := docker(ctx, "ps", "-a", "--filter", "name=^/"+name+"$", "--format", "{{.Names}}")
	if err != nil {
		return SandboxInfo{}, err
	}
	if existing == "" {
		extra, err := d.runtimeOptions(&s, provider.Hostname())
		if err != nil {
			return SandboxInfo{}, err
		}
		args, err := BuildDockerRunscArgs(s, name)
		if err != nil {
			return SandboxInfo{}, err
		}
		var key [32]byte
		if _, err = rand.Read(key[:]); err != nil {
			return SandboxInfo{}, err
		}
		args = append(args[:len(args)-1], extra...)
		args = append(args, "--label", "ssh-mobile.agent.account="+s.AccountID, "--label", "ssh-mobile.agent.egress="+string(s.EgressMode),
			"-p", "127.0.0.1::8081", "-e", "SANDBOX_PROVIDER_BASE_URL="+d.Provider, "-e", "SANDBOX_INTERNAL_TOKEN="+hex.EncodeToString(key[:]), s.Image)
		if _, err = docker(ctx, args...); err != nil {
			return SandboxInfo{}, err
		}
	} else {
		info, _, err := inspect(ctx, s.AccountID)
		if err != nil {
			return SandboxInfo{}, err
		}
		if info.EgressMode != s.EgressMode {
			return SandboxInfo{}, errors.New("sandbox requires policy reconciliation")
		}
		if info.State == StateStopped {
			if _, err = docker(ctx, "start", name); err != nil {
				return SandboxInfo{}, err
			}
		}
	}
	info, _, err := inspect(ctx, s.AccountID)
	if err != nil || info.State != StateRunning {
		return SandboxInfo{}, errors.New("sandbox not running")
	}
	client := http.Client{Timeout: time.Second}
	for range 40 {
		req, _ := http.NewRequestWithContext(ctx, http.MethodGet, info.Endpoint+"/healthz", nil)
		res, err := client.Do(req)
		if err == nil {
			res.Body.Close()
			if res.StatusCode == 200 {
				info.Endpoint = ""
				return info, nil
			}
		}
		select {
		case <-ctx.Done():
			return SandboxInfo{}, ctx.Err()
		case <-time.After(250 * time.Millisecond):
		}
	}
	return SandboxInfo{}, errors.New("sandbox not ready")
}
func (d *DockerDriver) Status(ctx context.Context, id string) (SandboxInfo, bool, error) {
	info, token, err := inspect(ctx, id)
	if err == nil && info.State == StateRunning {
		req, e := http.NewRequestWithContext(ctx, "GET", info.Endpoint+"/activity", nil)
		if e != nil {
			return SandboxInfo{}, false, e
		}
		req.Header.Set("Authorization", "Bearer "+token)
		res, e := (&http.Client{Timeout: 3 * time.Second}).Do(req)
		if e != nil {
			return SandboxInfo{}, false, e
		}
		defer res.Body.Close()
		data, e := io.ReadAll(io.LimitReader(res.Body, 16))
		n, parseErr := strconv.Atoi(string(data))
		if e != nil || parseErr != nil || res.StatusCode != 200 || n < 0 {
			return SandboxInfo{}, false, errors.New("invalid activity response")
		}
		info.ActiveRuns = n
	}
	info.Endpoint = ""
	return info, err == nil, err
}
func (d *DockerDriver) Stop(ctx context.Context, id string) error {
	d.mu.Lock()
	defer d.mu.Unlock()
	info, _, err := inspect(ctx, id)
	if err != nil {
		return err
	}
	_, err = docker(ctx, "stop", info.SandboxID)
	return err
}
func (d *DockerDriver) Destroy(ctx context.Context, id string, volume bool) error {
	d.mu.Lock()
	defer d.mu.Unlock()
	info, _, err := inspect(ctx, id)
	if err != nil {
		return err
	}
	if _, err = docker(ctx, "rm", "-f", info.SandboxID); err != nil {
		return err
	}
	if volume {
		_, err = docker(ctx, "volume", "rm", "agent-ws-"+id)
	}
	return err
}

// Proxy upgrades only to the container owned by id, never forwarding the node credential.
func (d *DockerDriver) Proxy(w http.ResponseWriter, r *http.Request, id string) {
	info, token, err := inspect(r.Context(), id)
	if err != nil || info.State != StateRunning || !strings.EqualFold(r.Header.Get("Upgrade"), "websocket") {
		http.Error(w, "unavailable", 503)
		return
	}
	target, _ := url.Parse(info.Endpoint + "/ws")
	proxy := httputil.ReverseProxy{Rewrite: func(p *httputil.ProxyRequest) {
		p.Out.URL = target
		p.Out.Host = target.Host
		p.Out.Header.Set("Authorization", "Bearer "+token)
	}}
	proxy.ServeHTTP(w, r)
}

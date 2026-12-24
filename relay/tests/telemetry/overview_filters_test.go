// Regression tests verifying MemoryStore and MySQLStore apply every
// QueryFilter dimension consistently during overview aggregation.

package telemetry_test

import (
	"context"
	"database/sql"
	"database/sql/driver"
	"errors"
	"fmt"
	"io"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/ssh-mobile/relay/internal/telemetry"
)

const overviewFilterDriverName = "telemetry-overview-filter-probe"

var (
	overviewFilterRegister sync.Once
	overviewFilterNextID   atomic.Uint64
	overviewFilterStates   sync.Map
)

type capturedQuery struct {
	sql  string
	args []driver.Value
}

type overviewFilterState struct {
	mu      sync.Mutex
	queries []capturedQuery
}

type overviewFilterDriver struct{}

// Open returns a probe connection bound to the test case's query recorder.
func (overviewFilterDriver) Open(name string) (driver.Conn, error) {
	value, ok := overviewFilterStates.Load(name)
	if !ok {
		return nil, fmt.Errorf("unknown overview filter DSN %q", name)
	}
	return &overviewFilterConn{state: value.(*overviewFilterState)}, nil
}

type overviewFilterConn struct {
	state *overviewFilterState
}

func (*overviewFilterConn) Prepare(string) (driver.Stmt, error) {
	return nil, errors.New("overview filter probe does not use prepared statements")
}

func (*overviewFilterConn) Close() error { return nil }

func (*overviewFilterConn) Begin() (driver.Tx, error) {
	return nil, errors.New("overview filter probe does not use transactions")
}

func (*overviewFilterConn) Ping(context.Context) error { return nil }

func (c *overviewFilterConn) ExecContext(context.Context, string, []driver.NamedValue) (driver.Result, error) {
	return nil, errors.New("overview filter probe does not execute statements")
}

// QueryContext records every SQL query and its bound arguments, then returns
// well-shaped empty/zero results so QueryOverview completes normally.
func (c *overviewFilterConn) QueryContext(_ context.Context, query string, args []driver.NamedValue) (driver.Rows, error) {
	values := make([]driver.Value, len(args))
	for i, arg := range args {
		values[i] = arg.Value
	}
	c.state.mu.Lock()
	c.state.queries = append(c.state.queries, capturedQuery{sql: query, args: values})
	c.state.mu.Unlock()

	lower := strings.ToLower(query)
	if (strings.Contains(lower, "count(*)") || strings.Contains(lower, "count(distinct")) && !strings.Contains(lower, "group by") && !strings.Contains(lower, "date_format") {
		return &overviewFilterRows{columns: []string{"COUNT(*)"}, data: [][]driver.Value{{int64(0)}}}, nil
	}
	if strings.Contains(lower, "select event_name, count(*)") {
		return &overviewFilterRows{columns: []string{"event_name", "cnt"}}, nil
	}
	if strings.Contains(lower, "date_format") {
		return &overviewFilterRows{columns: []string{"bucket", "cnt"}}, nil
	}
	return &overviewFilterRows{columns: []string{"val"}}, nil
}

type overviewFilterRows struct {
	columns []string
	data    [][]driver.Value
	index   int
}

func (r *overviewFilterRows) Columns() []string { return r.columns }
func (*overviewFilterRows) Close() error        { return nil }
func (r *overviewFilterRows) Next(dest []driver.Value) error {
	if r.index >= len(r.data) {
		return io.EOF
	}
	copy(dest, r.data[r.index])
	r.index++
	return nil
}

// TestMemoryOverviewAppliesAllFilterDimensions verifies that all eight
// non-time/channel filter dimensions and ReleaseChannel constrain MemoryStore
// overview totals while ignoring caller-supplied RecordType.
func TestMemoryOverviewAppliesAllFilterDimensions(t *testing.T) {
	catalog := telemetry.DefaultCatalog()
	store := telemetry.NewMemoryStore(catalog)
	now := time.Now().UTC()

	matching := telemetry.TelemetryEnvelope{
		EventID:        "match-1",
		RecordType:     telemetry.RecordTypeDiagnostic,
		EventName:      "ssh.session.failed",
		EventVersion:   1,
		DeviceID:       "dev-match",
		SessionID:      "sess-match",
		TraceID:        "trace-match",
		OccurredAt:     now,
		Feature:        "ssh",
		Severity:       telemetry.SeverityError,
		AppVersion:     "2.1.0",
		BuildNumber:    "210",
		Platform:       "windows",
		ReleaseChannel: "beta",
		Error: &telemetry.TelemetryError{
			ErrorCode:       "SSH_TIMEOUT",
			Category:        "ssh",
			TerminalFailure: true,
		},
	}
	other := overviewRecord(t, catalog, "other-1", "ssh.session.started", now)
	other.DeviceID = "dev-other"
	other.TraceID = "trace-other"
	other.AppVersion = "1.0.0"
	other.Platform = "android"
	other.ReleaseChannel = "stable"
	ingestOverviewRecords(t, store, matching, other)

	tests := []struct {
		name   string
		filter telemetry.QueryFilter
	}{
		{name: "deviceId", filter: telemetry.QueryFilter{DeviceID: "dev-match"}},
		{name: "traceId", filter: telemetry.QueryFilter{TraceID: "trace-match"}},
		{name: "eventName", filter: telemetry.QueryFilter{EventName: "ssh.session.failed"}},
		{name: "feature", filter: telemetry.QueryFilter{Feature: "ssh", DeviceID: "dev-match"}},
		{name: "severity", filter: telemetry.QueryFilter{Severity: telemetry.SeverityError}},
		{name: "errorCode", filter: telemetry.QueryFilter{ErrorCode: "SSH_TIMEOUT"}},
		{name: "appVersion", filter: telemetry.QueryFilter{AppVersion: "2.1.0"}},
		{name: "platform", filter: telemetry.QueryFilter{Platform: "windows"}},
		{name: "releaseChannel", filter: telemetry.QueryFilter{ReleaseChannel: "beta"}},
		{name: "recordTypeIgnored", filter: telemetry.QueryFilter{DeviceID: "dev-match", RecordType: telemetry.RecordTypeAnalytics}},
	}

	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			metrics, err := store.QueryOverview(context.Background(), tc.filter)
			if err != nil {
				t.Fatalf("QueryOverview(%s): %v", tc.name, err)
			}
			if metrics.TotalDiagnostics != 1 || metrics.TotalEvents != 0 || metrics.ErrorCount != 1 {
				t.Fatalf("QueryOverview(%s) = events=%d diagnostics=%d errors=%d, want 0/1/1",
					tc.name, metrics.TotalEvents, metrics.TotalDiagnostics, metrics.ErrorCount)
			}
		})
	}
}

// TestMySQLOverviewBindsAllFilterDimensions verifies that MySQLStore emits
// parameterized predicates for all QueryFilter dimensions and omits RecordType
// from the base overview WHERE clause.
func TestMySQLOverviewBindsAllFilterDimensions(t *testing.T) {
	overviewFilterRegister.Do(func() {
		sql.Register(overviewFilterDriverName, overviewFilterDriver{})
	})
	dsn := fmt.Sprintf("overview-filter-%d", overviewFilterNextID.Add(1))
	state := &overviewFilterState{}
	overviewFilterStates.Store(dsn, state)
	db, err := sql.Open(overviewFilterDriverName, dsn)
	if err != nil {
		t.Fatalf("open overview filter probe: %v", err)
	}
	store := telemetry.NewMySQLStore(db, telemetry.DefaultCatalog())
	defer func() {
		_ = store.Close()
		overviewFilterStates.Delete(dsn)
	}()

	start := time.Date(2026, 12, 1, 0, 0, 0, 0, time.UTC)
	end := time.Date(2026, 12, 2, 0, 0, 0, 0, time.UTC)
	filter := telemetry.QueryFilter{
		StartTime:      start,
		EndTime:        end,
		DeviceID:       "dev-1",
		TraceID:        "trace-1",
		EventName:      "ssh.session.failed",
		Feature:        "ssh",
		Severity:       telemetry.SeverityError,
		ErrorCode:      "SSH_TIMEOUT",
		AppVersion:     "2.1.0",
		Platform:       "windows",
		ReleaseChannel: "beta",
		RecordType:     telemetry.RecordTypeAnalytics,
	}

	if _, err := store.QueryOverview(context.Background(), filter); err != nil {
		t.Fatalf("MySQL QueryOverview: %v", err)
	}

	state.mu.Lock()
	defer state.mu.Unlock()
	if len(state.queries) == 0 {
		t.Fatal("expected MySQL QueryOverview to issue SQL queries")
	}

	first := state.queries[0]
	for _, clause := range []string{
		"device_id = ?",
		"trace_id = ?",
		"event_name = ?",
		"feature = ?",
		"severity = ?",
		"error_code = ?",
		"app_version = ?",
		"platform = ?",
		"release_channel = ?",
		"received_at >= ?",
		"received_at <= ?",
	} {
		if !strings.Contains(first.sql, clause) {
			t.Errorf("overview SQL missing %q: %s", clause, first.sql)
		}
	}
	if strings.Contains(first.sql, "record_type = ?") {
		t.Errorf("overview base WHERE must not bind caller RecordType: %s", first.sql)
	}
	if len(first.args) != 11 {
		t.Fatalf("overview SQL arg count = %d, want 11: %#v", len(first.args), first.args)
	}
}

package agentgw

import (
	"context"
	"testing"
)

func TestRejectUnscopedDatabase(t *testing.T) {
	for _, dsn := range []string{"", "user@tcp(localhost:3306)/relay", "invalid"} {
		if db, err := OpenMySQL(context.Background(), dsn); err == nil || db != nil {
			t.Fatal("expected dedicated database")
		}
	}
}

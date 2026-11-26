package core

import (
	"errors"
	"testing"
)

func TestHandleMeowTailscaleStatusRejectsEmptyName(t *testing.T) {
	for _, name := range []string{"", "   "} {
		_, err := handleMeowTailscaleStatus(MeowTailscaleStatusParams{Name: name})
		var methodErr *MethodError
		if !errors.As(err, &methodErr) || methodErr.Code != "invalid_arguments" {
			t.Errorf("name %q: err = %v, want invalid_arguments", name, err)
		}
	}
}

func TestHandleMeowTailscaleStatusReturnsNilForUnknownOutbound(t *testing.T) {
	status, err := handleMeowTailscaleStatus(MeowTailscaleStatusParams{
		Name:    "nonexistent-tailscale-outbound",
		Timeout: 1000,
	})
	if err != nil {
		t.Fatalf("err = %v, want nil", err)
	}
	if status != nil {
		t.Fatalf("status = %+v, want nil", status)
	}
}

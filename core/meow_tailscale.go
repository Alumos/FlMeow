package core

import (
	"context"
	"strings"
	"time"

	"github.com/metacubex/mihomo/adapter/outbound"
)

const defaultTailscaleStatusTimeout = 5 * time.Second

func handleMeowTailscaleStatus(params MeowTailscaleStatusParams) (*outbound.TailscaleStatus, error) {
	name := strings.TrimSpace(params.Name)
	if name == "" {
		return nil, &MethodError{
			Code:    "invalid_arguments",
			Message: "missing outbound name",
		}
	}
	timeout := timeoutFromMillis(params.Timeout, defaultTailscaleStatusTimeout)
	ctx, cancel := context.WithTimeout(context.Background(), timeout)
	defer cancel()
	return outbound.TailscaleStatusByName(ctx, name)
}

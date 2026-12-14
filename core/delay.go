package core

import (
	"context"
	"math"
	"net"
	"slices"
	"strconv"
	"sync/atomic"
	"time"

	"github.com/metacubex/mihomo/common/utils"
	"github.com/metacubex/mihomo/component/dialer"
	"github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/tunnel"
)

const (
	delayTestConcurrency    = 50
	defaultTestURL          = "https://www.gstatic.com/generate_204"
	tcpTestURL              = "tcp://"
	defaultDelayTestTimeout = 5 * time.Second
)

var (
	delayTestSlots     = make(slots, delayTestConcurrency)
	anyDelayTestStatus utils.IntRanges[uint16]

	testURL                 atomic.Pointer[string]
	missingDelayTestProxyAt atomic.Int64
	dialTCP                 = func(ctx context.Context, addr string, opts ...dialer.Option) (net.Conn, error) {
		return dialer.DialContext(ctx, "tcp", addr, opts...)
	}
)

func setTestURL(url string) {
	if url == "" {
		return
	}
	constant.DefaultTestURL = url
	testURL.Store(&url)
}

func currentTestURL() string {
	if url := testURL.Load(); url != nil && *url != "" {
		return *url
	}
	return defaultTestURL
}

const (
	delayTimedOut int32 = -1
	delayFailed   int32 = -2
)

func delayValue(delay uint16, timedOut bool) int32 {
	switch {
	case delay > 0:
		return int32(delay)
	case timedOut:
		return delayTimedOut
	default:
		return delayFailed
	}
}

// A name the tunnel does not know is what an apply that fell back to the
// default config looks like: every node of the profile fails its test. Say so
// once a second, not once per node, so the log names the real failure.
func reportMissingDelayTestProxy(name string) {
	now := time.Now().UnixNano()
	last := missingDelayTestProxyAt.Load()
	if last != 0 && now-last < int64(time.Second) {
		return
	}
	if !missingDelayTestProxyAt.CompareAndSwap(last, now) {
		return
	}
	logError("delay test: %q is not part of the applied config", name)
}

// A nil answer means the test never got a slot, which says nothing about the proxy.
func handleTestDelay(params *TestDelayParams) *Delay {
	url := params.TestUrl
	if url == "" {
		url = currentTestURL()
	}
	result := &Delay{Name: params.ProxyName, Url: url, Value: delayFailed}

	proxy := lookupProxy(params.ProxyName)
	if proxy == nil {
		reportMissingDelayTestProxy(params.ProxyName)
		return result
	}

	timeout, configured := configuredTestTimeout(proxy.Name(), url)
	if !configured {
		timeout = timeoutFromMillis(params.Timeout, defaultDelayTestTimeout)
	}
	if !delayTestSlots.acquireWithin(context.Background(), timeout) {
		return nil
	}
	defer delayTestSlots.release()

	ctx, cancel := context.WithTimeout(context.Background(), timeout)
	defer cancel()
	var (
		delay uint16
		err   error
	)
	if url == tcpTestURL {
		delay, err = testTCPDelay(ctx, proxy)
	} else {
		delay, err = proxy.URLTest(ctx, url, anyDelayTestStatus)
	}
	if err != nil {
		delay = 0
	}
	result.Value = delayValue(delay, ctx.Err() != nil)
	return result
}

func testTCPDelay(ctx context.Context, proxy constant.Proxy) (uint16, error) {
	target := unwrapDelayProxy(proxy)
	addr, opts, ok := tcpPingTarget(target)
	if !ok {
		return proxy.URLTest(ctx, currentTestURL(), anyDelayTestStatus)
	}
	start := time.Now()
	conn, err := dialTCP(ctx, addr, opts...)
	if err != nil {
		return 0, err
	}
	_ = conn.Close()
	elapsed := time.Since(start) / time.Millisecond
	if elapsed <= 0 {
		return 1, nil
	}
	if elapsed > math.MaxUint16 {
		return math.MaxUint16, nil
	}
	return uint16(elapsed), nil
}

func unwrapDelayProxy(proxy constant.Proxy) constant.Proxy {
	current := proxy
	for range 16 {
		if current == nil || !isProxyGroupType(current.Type()) {
			return current
		}
		current = current.Unwrap(nil, false)
	}
	return nil
}

func tcpPingTarget(proxy constant.Proxy) (string, []dialer.Option, bool) {
	if proxy == nil || !supportsTCPPing(proxy.Type()) {
		return "", nil, false
	}
	info := proxy.ProxyInfo()
	if info.DialerProxy != "" {
		return "", nil, false
	}
	addr := proxy.Addr()
	host, portStr, err := net.SplitHostPort(addr)
	if err != nil || host == "" {
		return "", nil, false
	}
	port, err := strconv.Atoi(portStr)
	if err != nil || port < 1 || port > 65535 {
		return "", nil, false
	}
	opts := make([]dialer.Option, 0, 2)
	if info.Interface != "" {
		opts = append(opts, dialer.WithInterface(info.Interface))
	}
	if info.RoutingMark != 0 {
		opts = append(opts, dialer.WithRoutingMark(info.RoutingMark))
	}
	return addr, opts, true
}

func supportsTCPPing(adapterType constant.AdapterType) bool {
	switch adapterType {
	case constant.Shadowsocks,
		constant.ShadowsocksR,
		constant.Snell,
		constant.Socks5,
		constant.Http,
		constant.Vmess,
		constant.Vless,
		constant.Trojan,
		constant.Ssh,
		constant.Mieru,
		constant.AnyTLS,
		constant.Sudoku,
		constant.TrustTunnel,
		constant.GostRelay,
		constant.Miu:
		return true
	default:
		return false
	}
}

type testTimeoutProvider interface {
	TestTimeout(url string) (time.Duration, bool)
}

// The longest stands, so no scheduled check passes a node the manual test fails.
func configuredTestTimeout(name, url string) (time.Duration, bool) {
	var longest time.Duration
	for _, pd := range tunnel.ProvidersSnapshot() {
		timed, ok := pd.(testTimeoutProvider)
		if !ok {
			continue
		}
		timeout, ok := timed.TestTimeout(url)
		if !ok || timeout <= longest {
			continue
		}
		if slices.ContainsFunc(pd.Proxies(), func(p constant.Proxy) bool { return p.Name() == name }) {
			longest = timeout
		}
	}
	return longest, longest > 0
}

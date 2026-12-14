package core

import (
	"context"
	"errors"
	"net"
	"testing"

	"github.com/metacubex/mihomo/common/utils"
	"github.com/metacubex/mihomo/component/dialer"
	"github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/tunnel"
)

type stubTCPDelayProxy struct {
	constant.Proxy
	name       string
	typ        constant.AdapterType
	addr       string
	info       constant.ProxyInfo
	unwrap     constant.Proxy
	httpDelay  uint16
	httpErr    error
	httpCalled bool
	httpURL    string
}

func (p *stubTCPDelayProxy) Name() string {
	return p.name
}

func (p *stubTCPDelayProxy) Type() constant.AdapterType {
	return p.typ
}

func (p *stubTCPDelayProxy) Addr() string {
	return p.addr
}

func (p *stubTCPDelayProxy) ProxyInfo() constant.ProxyInfo {
	return p.info
}

func (p *stubTCPDelayProxy) Unwrap(_ *constant.Metadata, _ bool) constant.Proxy {
	return p.unwrap
}

func (p *stubTCPDelayProxy) URLTest(
	_ context.Context,
	url string,
	_ utils.IntRanges[uint16],
) (uint16, error) {
	p.httpCalled = true
	p.httpURL = url
	return p.httpDelay, p.httpErr
}

func withStubDialTCP(
	t *testing.T,
	fn func(ctx context.Context, addr string, opts ...dialer.Option) (net.Conn, error),
) {
	t.Helper()
	prev := dialTCP
	dialTCP = fn
	t.Cleanup(func() { dialTCP = prev })
}

func TestHandleTestDelayTCPPingSuccess(t *testing.T) {
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatalf("listen: %v", err)
	}
	defer listener.Close()

	go func() {
		conn, err := listener.Accept()
		if err == nil {
			_ = conn.Close()
		}
	}()

	var dialedAddr string
	var dialedOptCount int
	withStubDialTCP(t, func(ctx context.Context, addr string, opts ...dialer.Option) (net.Conn, error) {
		dialedAddr = addr
		dialedOptCount = len(opts)
		var d net.Dialer
		return d.DialContext(ctx, "tcp", addr)
	})

	node := &stubTCPDelayProxy{
		Proxy: namedProxy("miu-hk"),
		name:  "miu-hk",
		typ:   constant.Miu,
		addr:  listener.Addr().String(),
		info:  constant.ProxyInfo{Interface: "en0", RoutingMark: 42},
	}
	tunnel.UpdateProxies(map[string]constant.Proxy{"miu-hk": node}, nil)
	t.Cleanup(func() { tunnel.UpdateProxies(nil, nil) })

	res := handleTestDelay(&TestDelayParams{
		ProxyName: "miu-hk",
		TestUrl:   tcpTestURL,
		Timeout:   2000,
	})
	if res == nil {
		t.Fatal("handleTestDelay returned nil")
	}
	if res.Url != tcpTestURL {
		t.Errorf("Url = %q, want %q", res.Url, tcpTestURL)
	}
	if res.Value <= 0 {
		t.Errorf("Value = %d, want > 0", res.Value)
	}
	if node.httpCalled {
		t.Error("URLTest was called for a TCP-capable proxy")
	}
	if dialedAddr != listener.Addr().String() {
		t.Errorf("dialedAddr = %q, want %q", dialedAddr, listener.Addr().String())
	}
	if dialedOptCount != 2 {
		t.Errorf("dialedOptCount = %d, want 2", dialedOptCount)
	}
}

func TestHandleTestDelayTCPPingFallsBackToHTTP(t *testing.T) {
	prevURL := currentTestURL()
	setTestURL("https://fallback.example/204")
	t.Cleanup(func() { setTestURL(prevURL) })

	withStubDialTCP(t, func(context.Context, string, ...dialer.Option) (net.Conn, error) {
		t.Fatal("dialTCP should not be called for fallback proxies")
		return nil, nil
	})

	cases := []struct {
		name  string
		proxy *stubTCPDelayProxy
	}{
		{
			name: "udp-hysteria2",
			proxy: &stubTCPDelayProxy{
				Proxy:     namedProxy("hy2"),
				name:      "hy2",
				typ:       constant.Hysteria2,
				addr:      "1.2.3.4:443",
				httpDelay: 123,
			},
		},
		{
			name: "chained-dialer-proxy",
			proxy: &stubTCPDelayProxy{
				Proxy:     namedProxy("chained"),
				name:      "chained",
				typ:       constant.Vless,
				addr:      "1.2.3.4:443",
				info:      constant.ProxyInfo{DialerProxy: "relay"},
				httpDelay: 210,
			},
		},
		{
			name: "port-range-addr",
			proxy: &stubTCPDelayProxy{
				Proxy:     namedProxy("mieru-range"),
				name:      "mieru-range",
				typ:       constant.Mieru,
				addr:      "1.2.3.4:1000-2000",
				httpDelay: 88,
			},
		},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			tunnel.UpdateProxies(map[string]constant.Proxy{tc.proxy.name: tc.proxy}, nil)
			t.Cleanup(func() { tunnel.UpdateProxies(nil, nil) })

			res := handleTestDelay(&TestDelayParams{
				ProxyName: tc.proxy.name,
				TestUrl:   tcpTestURL,
				Timeout:   2000,
			})
			if res == nil {
				t.Fatal("handleTestDelay returned nil")
			}
			if res.Url != tcpTestURL {
				t.Errorf("Url = %q, want %q", res.Url, tcpTestURL)
			}
			if res.Value != int32(tc.proxy.httpDelay) {
				t.Errorf("Value = %d, want %d", res.Value, tc.proxy.httpDelay)
			}
			if !tc.proxy.httpCalled || tc.proxy.httpURL != "https://fallback.example/204" {
				t.Errorf("HTTP fallback = (%v, %q), want (true, %q)", tc.proxy.httpCalled, tc.proxy.httpURL, "https://fallback.example/204")
			}
		})
	}
}

func TestHandleTestDelayTCPPingTimeoutAndFailure(t *testing.T) {
	node := &stubTCPDelayProxy{
		Proxy: namedProxy("ss-node"),
		name:  "ss-node",
		typ:   constant.Shadowsocks,
		addr:  "127.0.0.1:443",
	}
	tunnel.UpdateProxies(map[string]constant.Proxy{"ss-node": node}, nil)
	t.Cleanup(func() { tunnel.UpdateProxies(nil, nil) })

	withStubDialTCP(t, func(ctx context.Context, _ string, _ ...dialer.Option) (net.Conn, error) {
		<-ctx.Done()
		return nil, ctx.Err()
	})
	timedOut := handleTestDelay(&TestDelayParams{
		ProxyName: "ss-node",
		TestUrl:   tcpTestURL,
		Timeout:   50,
	})
	if timedOut == nil || timedOut.Value != delayTimedOut || timedOut.Url != tcpTestURL {
		t.Errorf("timeout result = %+v, want Value=%d Url=%q", timedOut, delayTimedOut, tcpTestURL)
	}

	withStubDialTCP(t, func(context.Context, string, ...dialer.Option) (net.Conn, error) {
		return nil, errors.New("connection refused")
	})
	failed := handleTestDelay(&TestDelayParams{
		ProxyName: "ss-node",
		TestUrl:   tcpTestURL,
		Timeout:   500,
	})
	if failed == nil || failed.Value != delayFailed || failed.Url != tcpTestURL {
		t.Errorf("failure result = %+v, want Value=%d Url=%q", failed, delayFailed, tcpTestURL)
	}
}

func TestUnwrapDelayProxyResolvesGroup(t *testing.T) {
	leaf := &stubTCPDelayProxy{
		Proxy: namedProxy("leaf"),
		name:  "leaf",
		typ:   constant.Trojan,
		addr:  "1.1.1.1:443",
	}
	group := &stubTCPDelayProxy{
		Proxy:  namedProxy("group"),
		name:   "group",
		typ:    constant.Selector,
		unwrap: leaf,
	}
	got := unwrapDelayProxy(group)
	if got != leaf {
		t.Fatalf("unwrapDelayProxy(group) = %v, want leaf", got)
	}
	addr, _, ok := tcpPingTarget(got)
	if !ok || addr != "1.1.1.1:443" {
		t.Errorf("tcpPingTarget(leaf) = (%q, %v), want (1.1.1.1:443, true)", addr, ok)
	}
}

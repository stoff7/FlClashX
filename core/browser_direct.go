package main

import (
	"crypto/rand"
	"encoding/hex"
	"errors"
	"net"
	"runtime"
	"sync"

	"github.com/metacubex/mihomo/adapter/inbound"
	"github.com/metacubex/mihomo/component/auth"
	authstore "github.com/metacubex/mihomo/listener/auth"
	httpproxy "github.com/metacubex/mihomo/listener/http"
	"github.com/metacubex/mihomo/tunnel"
)

const browserDirectUser = "flclashx"

// browserDirect is managed under runLock, like the other core listeners.
var browserDirect *browserDirectProxy

type browserDirectProxy struct {
	listener net.Listener
	password string
	mu       sync.Mutex
	clients  map[net.Conn]struct{}
	closed   bool
}

func startBrowserDirect() (map[string]string, error) {
	runLock.Lock()
	defer runLock.Unlock()
	if (runtime.GOOS != "darwin" && runtime.GOOS != "windows") || !isRunning || currentConfig == nil {
		return nil, errors.New("browser DIRECT requires a running desktop tunnel")
	}
	if browserDirect == nil {
		var random [24]byte
		if _, err := rand.Read(random[:]); err != nil {
			return nil, err
		}
		listener, err := net.Listen("tcp4", "127.0.0.1:0")
		if err != nil {
			return nil, err
		}
		browserDirect = &browserDirectProxy{
			listener: listener,
			password: hex.EncodeToString(random[:]),
			clients:  make(map[net.Conn]struct{}),
		}
		go browserDirect.serve()
	}
	return map[string]string{
		"address":  browserDirect.listener.Addr().String(),
		"username": browserDirectUser,
		"password": browserDirect.password,
	}, nil
}

func stopBrowserDirect() {
	if browserDirect != nil {
		browserDirect.close()
		browserDirect = nil
	}
}

func (p *browserDirectProxy) serve() {
	store := authstore.NewAuthStore(auth.NewAuthenticator([]auth.AuthUser{
		{User: browserDirectUser, Pass: p.password},
	}))
	for {
		conn, err := p.listener.Accept()
		if err != nil {
			return
		}
		p.mu.Lock()
		if p.closed {
			p.mu.Unlock()
			_ = conn.Close()
			return
		}
		p.clients[conn] = struct{}{}
		p.mu.Unlock()
		go p.handle(conn, store)
	}
}

func (p *browserDirectProxy) handle(conn net.Conn, store auth.AuthStore) {
	defer func() {
		_ = conn.Close()
		p.mu.Lock()
		delete(p.clients, conn)
		p.mu.Unlock()
	}()
	httpproxy.HandleConn(conn, tunnel.Tunnel, store,
		inbound.WithInName("FlClashX Vivaldi DIRECT"),
		inbound.WithSpecialProxy("DIRECT"),
	)
}

func (p *browserDirectProxy) close() {
	p.mu.Lock()
	defer p.mu.Unlock()
	p.closed = true
	_ = p.listener.Close()
	for conn := range p.clients {
		_ = conn.Close()
	}
}

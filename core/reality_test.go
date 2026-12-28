package main

import (
	"testing"

	"github.com/metacubex/mihomo/config"
)

func TestEnableDefaultRealityMLKEM(t *testing.T) {
	raw := &config.RawConfig{
		Proxy: []map[string]any{
			{
				"name": "default-reality",
				"type": "vless",
				"reality-opts": map[string]any{
					"public-key": "test",
				},
			},
			{
				"name": "explicit-false",
				"type": "vless",
				"reality-opts": map[string]any{
					"public-key":             "test",
					"support-x25519mlkem768": false,
				},
			},
			{
				"name": "non-reality",
				"type": "socks5",
			},
		},
	}

	enableDefaultRealityMLKEM(raw)

	defaultOpts := raw.Proxy[0]["reality-opts"].(map[string]any)
	if got := defaultOpts["support-x25519mlkem768"]; got != true {
		t.Fatalf("expected default support-x25519mlkem768=true, got %v", got)
	}

	falseOpts := raw.Proxy[1]["reality-opts"].(map[string]any)
	if got := falseOpts["support-x25519mlkem768"]; got != false {
		t.Fatalf("expected explicit support-x25519mlkem768=false to be preserved, got %v", got)
	}

	if _, exists := raw.Proxy[2]["reality-opts"]; exists {
		t.Fatalf("expected non-reality proxy to remain without reality-opts")
	}
}

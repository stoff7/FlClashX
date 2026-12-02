//go:build flclash_routes

package main

import (
	"slices"
	"time"

	C "github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/tunnel"
)

func init() {
	routeJournal.enabled = true
	tunnel.RouteJournalHook = captureRoute
}

func captureRoute(metadata *C.Metadata, rule C.Rule, connection C.Connection, selected C.ProxyAdapter, dialError error) {
	entry := routeEntry{
		Time:        time.Now(),
		Destination: metadata.RemoteAddress(),
		Transport:   metadata.NetWork.String(),
		Inbound:     metadata.InName,
		Process:     metadata.Process,
		Outcome:     "OK",
		Route:       "UNKNOWN",
	}
	if entry.Inbound == "" {
		entry.Inbound = metadata.Type.String()
	}
	if metadata.DstIP.IsValid() {
		entry.IP = metadata.DstIP.String()
	}
	if rule != nil {
		entry.Rule = rule.RuleType().String()
		if payload := rule.Payload(); payload != "" {
			entry.Rule += ": " + payload
		}
	}
	if selected != nil {
		entry.Selected = selected.Name()
	}
	var terminal string
	if connection != nil {
		chain := connection.Chains()
		terminal = chain.Last()
		entry.Chain = slices.Clone(chain)
		slices.Reverse(entry.Chain)
	}
	switch {
	case terminal == "REJECT" || terminal == "REJECT-DROP" ||
		(selected != nil && (selected.Type() == C.Reject || selected.Type() == C.RejectDrop)):
		entry.Route, entry.Outcome = "REJECT", "BLOCKED"
	case dialError != nil:
		entry.Outcome = "FAILED"
	case terminal == "DIRECT" || terminal == "COMPATIBLE" || (selected != nil && selected.Type() == C.Direct):
		entry.Route = "DIRECT"
	case terminal != "":
		entry.Route = "PROXY"
	}
	addRouteEntry(entry)
}

package main

import (
	"sync"
	"time"
)

type routeEntry struct {
	Time        time.Time `json:"time"`
	Destination string    `json:"destination"`
	IP          string    `json:"ip,omitempty"`
	Transport   string    `json:"transport"`
	Inbound     string    `json:"inbound,omitempty"`
	Process     string    `json:"process,omitempty"`
	Rule        string    `json:"rule,omitempty"`
	Selected    string    `json:"selected,omitempty"`
	Chain       []string  `json:"chain,omitempty"`
	Route       string    `json:"route"`
	Outcome     string    `json:"outcome"`
}

const routeJournalLimit = 2000

var routeJournal struct {
	sync.Mutex
	enabled bool
	entries [routeJournalLimit]routeEntry
	next    int
	count   int
	version int64
	dropped int64
}

func addRouteEntry(entry routeEntry) {
	routeJournal.Lock()
	defer routeJournal.Unlock()
	routeJournal.entries[routeJournal.next] = entry
	routeJournal.next = (routeJournal.next + 1) % routeJournalLimit
	routeJournal.version++
	if routeJournal.count < routeJournalLimit {
		routeJournal.count++
	} else {
		routeJournal.dropped++
	}
}

func routeJournalSnapshot(since float64, clear bool) map[string]any {
	routeJournal.Lock()
	defer routeJournal.Unlock()
	if clear {
		routeJournal.entries = [routeJournalLimit]routeEntry{}
		routeJournal.next, routeJournal.count, routeJournal.dropped = 0, 0, 0
		routeJournal.version++
	}
	result := map[string]any{
		"available": routeJournal.enabled,
		"version":   routeJournal.version,
		"dropped":   routeJournal.dropped,
	}
	if since != float64(routeJournal.version) || clear {
		entries := make([]routeEntry, 0, routeJournal.count)
		for i := 1; i <= routeJournal.count; i++ {
			entries = append(entries, routeJournal.entries[(routeJournal.next+routeJournalLimit-i)%routeJournalLimit])
		}
		result["entries"] = entries
	}
	return result
}

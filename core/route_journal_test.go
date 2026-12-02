package main

import (
	"fmt"
	"testing"
)

func TestRouteJournalKeepsNewestEntriesAndClears(t *testing.T) {
	routeJournalSnapshot(-1, true)
	t.Cleanup(func() { routeJournalSnapshot(-1, true) })
	for i := 0; i <= routeJournalLimit; i++ {
		addRouteEntry(routeEntry{Destination: fmt.Sprint(i)})
	}
	snapshot := routeJournalSnapshot(-1, false)
	entries := snapshot["entries"].([]routeEntry)
	if len(entries) != routeJournalLimit || entries[0].Destination != fmt.Sprint(routeJournalLimit) ||
		entries[len(entries)-1].Destination != "1" || snapshot["dropped"] != int64(1) {
		t.Fatal("expected a bounded newest-first journal with one overwritten entry")
	}
	unchanged := routeJournalSnapshot(float64(snapshot["version"].(int64)), false)
	if _, ok := unchanged["entries"]; ok {
		t.Fatal("unchanged snapshots should omit entries")
	}
	cleared := routeJournalSnapshot(-1, true)
	if len(cleared["entries"].([]routeEntry)) != 0 || cleared["dropped"] != int64(0) {
		t.Fatal("expected an empty journal after clearing")
	}
}

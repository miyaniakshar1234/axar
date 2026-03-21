// ============================================================================
// AXAR Go Event Sourcing — Event store with projections and replay
// From PRD.md: "Append-only event log for audit and state reconstruction"
// the character of your code. the character of you.
// ============================================================================

package telemetry

import (
	"fmt"
	"strings"
	"sync"
	"time"
)

// ============================================================================
// Event Types
// ============================================================================

type EventCategory int

const (
	EvtCommand   EventCategory = iota
	EvtDomain
	EvtIntegration
	EvtSystem
	EvtSnapshot
)

func (c EventCategory) String() string {
	names := [...]string{"command", "domain", "integration", "system", "snapshot"}
	if int(c) < len(names) { return names[c] }
	return "unknown"
}

// ============================================================================
// Event
// ============================================================================

type Event struct {
	ID          string
	StreamID    string
	Category    EventCategory
	Type        string
	Version     int
	Payload     map[string]interface{}
	Metadata    map[string]string
	Timestamp   time.Time
	CausationID string
	CorrelationID string
}

func NewEvent(streamID, eventType string, category EventCategory, payload map[string]interface{}) *Event {
	return &Event{
		StreamID:  streamID,
		Category:  category,
		Type:      eventType,
		Payload:   payload,
		Metadata:  make(map[string]string),
		Timestamp: time.Now(),
	}
}

func (e *Event) WithMeta(key, value string) *Event {
	e.Metadata[key] = value
	return e
}

func (e *Event) Age() time.Duration {
	return time.Since(e.Timestamp)
}

// ============================================================================
// Event Stream
// ============================================================================

type EventStream struct {
	ID     string
	Events []*Event
	Version int
}

func NewEventStream(id string) *EventStream {
	return &EventStream{
		ID:     id,
		Events: make([]*Event, 0),
	}
}

func (s *EventStream) Append(event *Event) {
	s.Version++
	event.Version = s.Version
	event.ID = fmt.Sprintf("%s-%d", s.ID, s.Version)
	s.Events = append(s.Events, event)
}

func (s *EventStream) Since(version int) []*Event {
	if version >= len(s.Events) { return nil }
	return s.Events[version:]
}

func (s *EventStream) Last() *Event {
	if len(s.Events) == 0 { return nil }
	return s.Events[len(s.Events)-1]
}

func (s *EventStream) Count() int {
	return len(s.Events)
}

func (s *EventStream) FilterByType(eventType string) []*Event {
	result := make([]*Event, 0)
	for _, e := range s.Events {
		if e.Type == eventType {
			result = append(result, e)
		}
	}
	return result
}

func (s *EventStream) FilterByCategory(cat EventCategory) []*Event {
	result := make([]*Event, 0)
	for _, e := range s.Events {
		if e.Category == cat {
			result = append(result, e)
		}
	}
	return result
}

// ============================================================================
// Event Store
// ============================================================================

type EventStore struct {
	mu       sync.RWMutex
	streams  map[string]*EventStream
	global   []*Event
	handlers map[string][]EventHandler
	totalEvents int64
	created  time.Time
}

type EventHandler func(*Event)

func NewEventStore() *EventStore {
	return &EventStore{
		streams:  make(map[string]*EventStream),
		global:   make([]*Event, 0),
		handlers: make(map[string][]EventHandler),
		created:  time.Now(),
	}
}

func (es *EventStore) Append(event *Event) {
	es.mu.Lock()
	defer es.mu.Unlock()

	stream, exists := es.streams[event.StreamID]
	if !exists {
		stream = NewEventStream(event.StreamID)
		es.streams[event.StreamID] = stream
	}

	stream.Append(event)
	es.global = append(es.global, event)
	es.totalEvents++

	// Dispatch to handlers
	if handlers, ok := es.handlers[event.Type]; ok {
		for _, h := range handlers {
			h(event)
		}
	}
	if handlers, ok := es.handlers["*"]; ok {
		for _, h := range handlers {
			h(event)
		}
	}
}

func (es *EventStore) Subscribe(eventType string, handler EventHandler) {
	es.mu.Lock()
	defer es.mu.Unlock()
	es.handlers[eventType] = append(es.handlers[eventType], handler)
}

func (es *EventStore) SubscribeAll(handler EventHandler) {
	es.Subscribe("*", handler)
}

func (es *EventStore) GetStream(streamID string) *EventStream {
	es.mu.RLock()
	defer es.mu.RUnlock()
	return es.streams[streamID]
}

func (es *EventStore) AllEvents() []*Event {
	es.mu.RLock()
	defer es.mu.RUnlock()
	return es.global
}

func (es *EventStore) EventsSince(t time.Time) []*Event {
	es.mu.RLock()
	defer es.mu.RUnlock()
	result := make([]*Event, 0)
	for _, e := range es.global {
		if e.Timestamp.After(t) {
			result = append(result, e)
		}
	}
	return result
}

func (es *EventStore) StreamIDs() []string {
	es.mu.RLock()
	defer es.mu.RUnlock()
	ids := make([]string, 0, len(es.streams))
	for id := range es.streams {
		ids = append(ids, id)
	}
	return ids
}

// ============================================================================
// Projection
// ============================================================================

type Projection struct {
	Name    string
	State   map[string]interface{}
	Version int
	Handler func(state map[string]interface{}, event *Event)
}

func NewProjection(name string, handler func(map[string]interface{}, *Event)) *Projection {
	return &Projection{
		Name:    name,
		State:   make(map[string]interface{}),
		Handler: handler,
	}
}

func (p *Projection) Apply(event *Event) {
	p.Handler(p.State, event)
	p.Version++
}

func (p *Projection) Replay(events []*Event) {
	p.State = make(map[string]interface{})
	p.Version = 0
	for _, e := range events {
		p.Apply(e)
	}
}

func (p *Projection) Get(key string) interface{} {
	return p.State[key]
}

func (p *Projection) Reset() {
	p.State = make(map[string]interface{})
	p.Version = 0
}

// ============================================================================
// Stats & Report
// ============================================================================

type EventStoreStats struct {
	Streams     int
	TotalEvents int64
	Categories  map[string]int
	Types       map[string]int
	Uptime      time.Duration
}

func (es *EventStore) Stats() EventStoreStats {
	es.mu.RLock()
	defer es.mu.RUnlock()

	stats := EventStoreStats{
		Streams:     len(es.streams),
		TotalEvents: es.totalEvents,
		Categories:  make(map[string]int),
		Types:       make(map[string]int),
		Uptime:      time.Since(es.created),
	}

	for _, e := range es.global {
		stats.Categories[e.Category.String()]++
		stats.Types[e.Type]++
	}

	return stats
}

func FormatEventStoreReport(es *EventStore) string {
	stats := es.Stats()
	var sb strings.Builder
	sb.WriteString(strings.Repeat("═", 50) + "\n")
	sb.WriteString("       AXAR EVENT SOURCING REPORT\n")
	sb.WriteString(strings.Repeat("═", 50) + "\n\n")

	sb.WriteString(fmt.Sprintf("  Streams:      %d\n", stats.Streams))
	sb.WriteString(fmt.Sprintf("  Total Events: %d\n", stats.TotalEvents))
	sb.WriteString(fmt.Sprintf("  Uptime:       %s\n\n", stats.Uptime.Round(time.Second)))

	sb.WriteString("  Categories:\n")
	for cat, count := range stats.Categories {
		sb.WriteString(fmt.Sprintf("    %-15s %d\n", cat, count))
	}

	sb.WriteString("\n  Event Types:\n")
	for t, count := range stats.Types {
		sb.WriteString(fmt.Sprintf("    %-20s %d\n", t, count))
	}

	sb.WriteString("\n  Streams:\n")
	es.mu.RLock()
	for id, stream := range es.streams {
		sb.WriteString(fmt.Sprintf("    %-20s v%d (%d events)\n", id, stream.Version, stream.Count()))
	}
	es.mu.RUnlock()

	sb.WriteString("\n" + strings.Repeat("═", 50) + "\n")
	return sb.String()
}

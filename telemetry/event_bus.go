// ============================================================================
// AXAR Go Event Bus — In-process event publish/subscribe
// From PRD.md: "Event-driven communication for telemetry components"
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
// Event Priority
// ============================================================================

type EventPriority int

const (
	PrioLow    EventPriority = 0
	PrioNormal EventPriority = 1
	PrioHigh   EventPriority = 2
	PrioCritical EventPriority = 3
)

func (p EventPriority) String() string {
	names := [...]string{"low", "normal", "high", "critical"}
	if int(p) < len(names) { return names[p] }
	return "unknown"
}

func (p EventPriority) Emoji() string {
	emojis := [...]string{"⬜", "🔵", "🟠", "🔴"}
	if int(p) < len(emojis) { return emojis[p] }
	return "❓"
}

// ============================================================================
// Event
// ============================================================================

type BusEvent struct {
	Topic    string
	Payload  interface{}
	Priority EventPriority
	Source   string
	Time     time.Time
	ID       int64
}

// ============================================================================
// Subscriber
// ============================================================================

type BusSubscriber struct {
	ID       int64
	Topic    string
	Handler  func(BusEvent)
	Priority EventPriority
	Active   bool
}

// ============================================================================
// Event Bus
// ============================================================================

type EventBus struct {
	mu          sync.RWMutex
	subscribers map[string][]*BusSubscriber
	subCounter  int64
	evtCounter  int64
	published   int64
	delivered   int64
	dropped     int64
	history     []BusEvent
	maxHistory  int
	created     time.Time
}

func NewEventBus() *EventBus {
	return &EventBus{
		subscribers: make(map[string][]*BusSubscriber),
		history:     make([]BusEvent, 0),
		maxHistory:  1000,
		created:     time.Now(),
	}
}

func (eb *EventBus) Subscribe(topic string, handler func(BusEvent), priority EventPriority) int64 {
	eb.mu.Lock()
	defer eb.mu.Unlock()
	eb.subCounter++
	sub := &BusSubscriber{
		ID:       eb.subCounter,
		Topic:    topic,
		Handler:  handler,
		Priority: priority,
		Active:   true,
	}
	eb.subscribers[topic] = append(eb.subscribers[topic], sub)
	return sub.ID
}

func (eb *EventBus) Unsubscribe(id int64) bool {
	eb.mu.Lock()
	defer eb.mu.Unlock()
	for topic, subs := range eb.subscribers {
		for i, s := range subs {
			if s.ID == id {
				eb.subscribers[topic] = append(subs[:i], subs[i+1:]...)
				return true
			}
		}
	}
	return false
}

func (eb *EventBus) Publish(topic string, payload interface{}, priority EventPriority, source string) {
	eb.mu.Lock()
	eb.evtCounter++
	eb.published++
	event := BusEvent{
		Topic:    topic,
		Payload:  payload,
		Priority: priority,
		Source:   source,
		Time:     time.Now(),
		ID:       eb.evtCounter,
	}
	if len(eb.history) < eb.maxHistory {
		eb.history = append(eb.history, event)
	}
	subs := make([]*BusSubscriber, 0)
	if topicSubs, ok := eb.subscribers[topic]; ok {
		for _, s := range topicSubs {
			if s.Active { subs = append(subs, s) }
		}
	}
	// Wildcard subscribers
	if wildcardSubs, ok := eb.subscribers["*"]; ok {
		for _, s := range wildcardSubs {
			if s.Active { subs = append(subs, s) }
		}
	}
	eb.mu.Unlock()

	for _, s := range subs {
		func() {
			defer func() {
				if r := recover(); r != nil {
					eb.mu.Lock()
					eb.dropped++
					eb.mu.Unlock()
				}
			}()
			s.Handler(event)
			eb.mu.Lock()
			eb.delivered++
			eb.mu.Unlock()
		}()
	}
}

func (eb *EventBus) TopicCount() int {
	eb.mu.RLock()
	defer eb.mu.RUnlock()
	return len(eb.subscribers)
}

func (eb *EventBus) SubscriberCount() int {
	eb.mu.RLock()
	defer eb.mu.RUnlock()
	total := 0
	for _, subs := range eb.subscribers { total += len(subs) }
	return total
}

func (eb *EventBus) Topics() []string {
	eb.mu.RLock()
	defer eb.mu.RUnlock()
	topics := make([]string, 0, len(eb.subscribers))
	for t := range eb.subscribers { topics = append(topics, t) }
	return topics
}

func (eb *EventBus) History(limit int) []BusEvent {
	eb.mu.RLock()
	defer eb.mu.RUnlock()
	if limit <= 0 || limit > len(eb.history) { limit = len(eb.history) }
	start := len(eb.history) - limit
	if start < 0 { start = 0 }
	return eb.history[start:]
}

type EventBusStats struct {
	Topics      int
	Subscribers int
	Published   int64
	Delivered   int64
	Dropped     int64
	HistorySize int
	Uptime      time.Duration
}

func (eb *EventBus) Stats() EventBusStats {
	eb.mu.RLock()
	defer eb.mu.RUnlock()
	subCount := 0
	for _, subs := range eb.subscribers { subCount += len(subs) }
	return EventBusStats{
		Topics:      len(eb.subscribers),
		Subscribers: subCount,
		Published:   eb.published,
		Delivered:   eb.delivered,
		Dropped:     eb.dropped,
		HistorySize: len(eb.history),
		Uptime:      time.Since(eb.created),
	}
}

func FormatEventBusReport(eb *EventBus) string {
	st := eb.Stats()
	var sb strings.Builder
	sb.WriteString(strings.Repeat("═", 50) + "\n")
	sb.WriteString("       AXAR EVENT BUS REPORT\n")
	sb.WriteString(strings.Repeat("═", 50) + "\n\n")
	sb.WriteString(fmt.Sprintf("  Topics:       %d\n", st.Topics))
	sb.WriteString(fmt.Sprintf("  Subscribers:  %d\n", st.Subscribers))
	sb.WriteString(fmt.Sprintf("  Published:    %d\n", st.Published))
	sb.WriteString(fmt.Sprintf("  Delivered:    %d\n", st.Delivered))
	sb.WriteString(fmt.Sprintf("  Dropped:      %d\n", st.Dropped))
	sb.WriteString(fmt.Sprintf("  History:      %d\n\n", st.HistorySize))

	eb.mu.RLock()
	for topic, subs := range eb.subscribers {
		sb.WriteString(fmt.Sprintf("  📡 %-25s  %d subscribers\n", topic, len(subs)))
	}
	eb.mu.RUnlock()

	sb.WriteString("\n" + strings.Repeat("═", 50) + "\n")
	return sb.String()
}

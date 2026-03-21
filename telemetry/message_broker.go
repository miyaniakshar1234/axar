// ============================================================================
// AXAR Go Message Broker — Pub/Sub messaging with queues and topics
// From PRD.md: "Asynchronous inter-component communication"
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
// Message Priority
// ============================================================================

type MsgPriority int

const (
	PriorityLow    MsgPriority = iota
	PriorityNormal
	PriorityHigh
	PriorityCritical
)

func (p MsgPriority) String() string {
	names := [...]string{"low", "normal", "high", "critical"}
	if int(p) < len(names) { return names[p] }
	return "unknown"
}

// ============================================================================
// Message
// ============================================================================

type Message struct {
	ID            string
	Topic         string
	Payload       map[string]interface{}
	Priority      MsgPriority
	Headers       map[string]string
	Timestamp     time.Time
	DeliveryCount int
	Acknowledged  bool
	ReplyTo       string
	CorrelationID string
	TTL           time.Duration
	Size          int
}

func NewMessage(topic string, payload map[string]interface{}) *Message {
	return &Message{
		ID:        fmt.Sprintf("msg-%d", time.Now().UnixNano()),
		Topic:     topic,
		Payload:   payload,
		Priority:  PriorityNormal,
		Headers:   make(map[string]string),
		Timestamp: time.Now(),
	}
}

func (m *Message) WithPriority(p MsgPriority) *Message { m.Priority = p; return m }
func (m *Message) WithHeader(k, v string) *Message { m.Headers[k] = v; return m }
func (m *Message) WithTTL(d time.Duration) *Message { m.TTL = d; return m }
func (m *Message) WithReplyTo(topic string) *Message { m.ReplyTo = topic; return m }
func (m *Message) WithCorrelation(id string) *Message { m.CorrelationID = id; return m }

func (m *Message) IsExpired() bool {
	if m.TTL == 0 { return false }
	return time.Since(m.Timestamp) > m.TTL
}

func (m *Message) Age() time.Duration { return time.Since(m.Timestamp) }
func (m *Message) Ack() { m.Acknowledged = true; m.DeliveryCount++ }

// ============================================================================
// Subscriber
// ============================================================================

type SubscriberFn func(*Message)

type Subscriber struct {
	ID       string
	Topic    string
	Handler  SubscriberFn
	Filter   func(*Message) bool
	Active   bool
	Received int64
	Created  time.Time
}

func NewSubscriber(id, topic string, handler SubscriberFn) *Subscriber {
	return &Subscriber{
		ID: id, Topic: topic, Handler: handler,
		Active: true, Created: time.Now(),
	}
}

func (s *Subscriber) WithFilter(fn func(*Message) bool) *Subscriber {
	s.Filter = fn
	return s
}

// ============================================================================
// Topic
// ============================================================================

type Topic struct {
	Name        string
	Subscribers []*Subscriber
	Retained    *Message
	MessageCount int64
	Created     time.Time
}

func NewTopic(name string) *Topic {
	return &Topic{
		Name:        name,
		Subscribers: make([]*Subscriber, 0),
		Created:     time.Now(),
	}
}

func (t *Topic) Subscribe(sub *Subscriber) {
	t.Subscribers = append(t.Subscribers, sub)
}

func (t *Topic) Unsubscribe(subID string) bool {
	for i, s := range t.Subscribers {
		if s.ID == subID {
			t.Subscribers = append(t.Subscribers[:i], t.Subscribers[i+1:]...)
			return true
		}
	}
	return false
}

func (t *Topic) Publish(msg *Message) int {
	t.MessageCount++
	delivered := 0
	for _, sub := range t.Subscribers {
		if !sub.Active { continue }
		if sub.Filter != nil && !sub.Filter(msg) { continue }
		sub.Handler(msg)
		sub.Received++
		delivered++
	}
	return delivered
}

// ============================================================================
// Message Queue
// ============================================================================

type MessageQueue struct {
	Name     string
	Messages []*Message
	MaxSize  int
	Produced int64
	Consumed int64
	Dropped  int64
	Created  time.Time
}

func NewMessageQueue(name string, maxSize int) *MessageQueue {
	return &MessageQueue{
		Name:     name,
		Messages: make([]*Message, 0),
		MaxSize:  maxSize,
		Created:  time.Now(),
	}
}

func (q *MessageQueue) Enqueue(msg *Message) bool {
	if len(q.Messages) >= q.MaxSize {
		q.Dropped++
		return false
	}
	q.Messages = append(q.Messages, msg)
	q.Produced++
	return true
}

func (q *MessageQueue) Dequeue() *Message {
	if len(q.Messages) == 0 { return nil }
	msg := q.Messages[0]
	q.Messages = q.Messages[1:]
	q.Consumed++
	return msg
}

func (q *MessageQueue) Peek() *Message {
	if len(q.Messages) == 0 { return nil }
	return q.Messages[0]
}

func (q *MessageQueue) Size() int { return len(q.Messages) }
func (q *MessageQueue) IsEmpty() bool { return len(q.Messages) == 0 }

func (q *MessageQueue) PurgeExpired() int {
	purged := 0
	remaining := make([]*Message, 0)
	for _, m := range q.Messages {
		if m.IsExpired() {
			purged++
		} else {
			remaining = append(remaining, m)
		}
	}
	q.Messages = remaining
	return purged
}

// ============================================================================
// Message Broker
// ============================================================================

type MessageBroker struct {
	mu      sync.RWMutex
	topics  map[string]*Topic
	queues  map[string]*MessageQueue
	nextSub int
	created time.Time

	TotalPublished  int64
	TotalDelivered  int64
	TotalQueued     int64
	TotalConsumed   int64
}

func NewMessageBroker() *MessageBroker {
	return &MessageBroker{
		topics:  make(map[string]*Topic),
		queues:  make(map[string]*MessageQueue),
		created: time.Now(),
	}
}

func (b *MessageBroker) CreateTopic(name string) *Topic {
	b.mu.Lock()
	defer b.mu.Unlock()
	if t, exists := b.topics[name]; exists { return t }
	t := NewTopic(name)
	b.topics[name] = t
	return t
}

func (b *MessageBroker) CreateQueue(name string, maxSize int) *MessageQueue {
	b.mu.Lock()
	defer b.mu.Unlock()
	if q, exists := b.queues[name]; exists { return q }
	q := NewMessageQueue(name, maxSize)
	b.queues[name] = q
	return q
}

func (b *MessageBroker) Publish(topicName string, msg *Message) int {
	b.mu.Lock()
	defer b.mu.Unlock()
	b.TotalPublished++

	topic, exists := b.topics[topicName]
	if !exists {
		topic = NewTopic(topicName)
		b.topics[topicName] = topic
	}

	delivered := topic.Publish(msg)
	b.TotalDelivered += int64(delivered)
	return delivered
}

func (b *MessageBroker) Subscribe(topicName, subID string, handler SubscriberFn) *Subscriber {
	b.mu.Lock()
	defer b.mu.Unlock()

	topic, exists := b.topics[topicName]
	if !exists {
		topic = NewTopic(topicName)
		b.topics[topicName] = topic
	}

	sub := NewSubscriber(subID, topicName, handler)
	topic.Subscribe(sub)
	return sub
}

func (b *MessageBroker) Unsubscribe(topicName, subID string) bool {
	b.mu.Lock()
	defer b.mu.Unlock()
	topic, exists := b.topics[topicName]
	if !exists { return false }
	return topic.Unsubscribe(subID)
}

func (b *MessageBroker) Enqueue(queueName string, msg *Message) bool {
	b.mu.Lock()
	defer b.mu.Unlock()
	q, exists := b.queues[queueName]
	if !exists { return false }
	ok := q.Enqueue(msg)
	if ok { b.TotalQueued++ }
	return ok
}

func (b *MessageBroker) Dequeue(queueName string) *Message {
	b.mu.Lock()
	defer b.mu.Unlock()
	q, exists := b.queues[queueName]
	if !exists { return nil }
	msg := q.Dequeue()
	if msg != nil { b.TotalConsumed++ }
	return msg
}

func (b *MessageBroker) TopicNames() []string {
	b.mu.RLock()
	defer b.mu.RUnlock()
	names := make([]string, 0, len(b.topics))
	for n := range b.topics { names = append(names, n) }
	return names
}

func (b *MessageBroker) QueueNames() []string {
	b.mu.RLock()
	defer b.mu.RUnlock()
	names := make([]string, 0, len(b.queues))
	for n := range b.queues { names = append(names, n) }
	return names
}

type BrokerStats struct {
	Topics         int
	Queues         int
	Subscribers    int
	TotalPublished int64
	TotalDelivered int64
	TotalQueued    int64
	TotalConsumed  int64
	Uptime         time.Duration
}

func (b *MessageBroker) Stats() BrokerStats {
	b.mu.RLock()
	defer b.mu.RUnlock()

	subs := 0
	for _, t := range b.topics {
		subs += len(t.Subscribers)
	}

	return BrokerStats{
		Topics: len(b.topics), Queues: len(b.queues),
		Subscribers: subs,
		TotalPublished: b.TotalPublished, TotalDelivered: b.TotalDelivered,
		TotalQueued: b.TotalQueued, TotalConsumed: b.TotalConsumed,
		Uptime: time.Since(b.created),
	}
}

func FormatBrokerReport(b *MessageBroker) string {
	st := b.Stats()
	var sb strings.Builder
	sb.WriteString(strings.Repeat("═", 50) + "\n")
	sb.WriteString("       AXAR MESSAGE BROKER REPORT\n")
	sb.WriteString(strings.Repeat("═", 50) + "\n\n")
	sb.WriteString(fmt.Sprintf("  Topics:      %d\n", st.Topics))
	sb.WriteString(fmt.Sprintf("  Queues:      %d\n", st.Queues))
	sb.WriteString(fmt.Sprintf("  Subscribers: %d\n", st.Subscribers))
	sb.WriteString(fmt.Sprintf("  Published:   %d\n", st.TotalPublished))
	sb.WriteString(fmt.Sprintf("  Delivered:   %d\n", st.TotalDelivered))
	sb.WriteString(fmt.Sprintf("  Queued:      %d\n", st.TotalQueued))
	sb.WriteString(fmt.Sprintf("  Consumed:    %d\n", st.TotalConsumed))
	sb.WriteString(fmt.Sprintf("  Uptime:      %s\n\n", st.Uptime.Round(time.Second)))

	b.mu.RLock()
	for name, t := range b.topics {
		sb.WriteString(fmt.Sprintf("  📢 %-20s subs=%d msgs=%d\n", name, len(t.Subscribers), t.MessageCount))
	}
	for name, q := range b.queues {
		sb.WriteString(fmt.Sprintf("  📬 %-20s size=%d produced=%d consumed=%d\n", name, q.Size(), q.Produced, q.Consumed))
	}
	b.mu.RUnlock()

	sb.WriteString("\n" + strings.Repeat("═", 50) + "\n")
	return sb.String()
}

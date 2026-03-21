// ============================================================================
// AXAR Go WebSocket Hub — Real-time event broadcasting
// From ProjectBrief.md: "Real-time telemetry via WebSocket"
// the character of your code. the character of you.
// ============================================================================

package server

import (
	"context"
	"encoding/json"
	"fmt"
	"log/slog"
	"math"
	"sort"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

// ============================================================================
// Message Types
// ============================================================================

// MessageType identifies the kind of WebSocket message
type MessageType string

const (
	MsgScanProgress   MessageType = "scan_progress"
	MsgScanComplete   MessageType = "scan_complete"
	MsgProjectFound   MessageType = "project_found"
	MsgHealthUpdate   MessageType = "health_update"
	MsgBackupProgress MessageType = "backup_progress"
	MsgBackupComplete MessageType = "backup_complete"
	MsgTelemetryPing  MessageType = "telemetry_ping"
	MsgVersionCheck   MessageType = "version_check"
	MsgSecurityAlert  MessageType = "security_alert"
	MsgSpaceReclaimed MessageType = "space_reclaimed"
	MsgDagProgress    MessageType = "dag_progress"
	MsgError          MessageType = "error"
	MsgNotification   MessageType = "notification"
	MsgHeartbeat      MessageType = "heartbeat"
	MsgSubscribe      MessageType = "subscribe"
	MsgUnsubscribe    MessageType = "unsubscribe"
)

// Message is the standard WebSocket message envelope
type Message struct {
	Type      MessageType    `json:"type"`
	ID        string         `json:"id"`
	Timestamp int64          `json:"timestamp"`
	Data      any            `json:"data,omitempty"`
	Channel   string         `json:"channel,omitempty"`
	Sender    string         `json:"sender,omitempty"`
	Sequence  uint64         `json:"sequence,omitempty"`
}

// NewMessage creates a new message with a timestamp
func NewMessage(msgType MessageType, data any) Message {
	return Message{
		Type:      msgType,
		ID:        generateID(),
		Timestamp: time.Now().UnixMilli(),
		Data:      data,
	}
}

// ============================================================================
// Client
// ============================================================================

// Client represents a connected WebSocket client
type HubClient struct {
	ID            string
	ConnectedAt   time.Time
	LastPing      time.Time
	Subscriptions map[string]bool
	SendCh        chan Message
	mu            sync.RWMutex
	messagesSent  atomic.Uint64
	messagesRecv  atomic.Uint64
	bytesOut      atomic.Uint64
}

// NewClient creates a new client with a send buffer
func NewClient(id string, bufferSize int) *HubClient {
	return &HubClient{
		ID:            id,
		ConnectedAt:   time.Now(),
		LastPing:      time.Now(),
		Subscriptions: make(map[string]bool),
		SendCh:        make(chan Message, bufferSize),
	}
}

// Subscribe adds a channel subscription
func (c *HubClient) Subscribe(channel string) {
	c.mu.Lock()
	c.Subscriptions[channel] = true
	c.mu.Unlock()
}

// Unsubscribe removes a channel subscription
func (c *HubClient) Unsubscribe(channel string) {
	c.mu.Lock()
	delete(c.Subscriptions, channel)
	c.mu.Unlock()
}

// IsSubscribed checks if client is subscribed to a channel
func (c *HubClient) IsSubscribed(channel string) bool {
	c.mu.RLock()
	defer c.mu.RUnlock()
	return c.Subscriptions[channel]
}

// Send attempts to send a message to the client
func (c *HubClient) Send(msg Message) bool {
	select {
	case c.SendCh <- msg:
		c.messagesSent.Add(1)
		return true
	default:
		return false // Buffer full
	}
}

// Stats returns client statistics
func (c *HubClient) Stats() ClientStats {
	c.mu.RLock()
	subs := make([]string, 0, len(c.Subscriptions))
	for ch := range c.Subscriptions {
		subs = append(subs, ch)
	}
	c.mu.RUnlock()
	sort.Strings(subs)

	return ClientStats{
		ID:            c.ID,
		ConnectedAt:   c.ConnectedAt,
		LastPing:      c.LastPing,
		Subscriptions: subs,
		MessagesSent:  c.messagesSent.Load(),
		MessagesRecv:  c.messagesRecv.Load(),
		Uptime:        time.Since(c.ConnectedAt),
	}
}

// ClientStats holds read-only client statistics
type ClientStats struct {
	ID            string        `json:"id"`
	ConnectedAt   time.Time     `json:"connected_at"`
	LastPing      time.Time     `json:"last_ping"`
	Subscriptions []string      `json:"subscriptions"`
	MessagesSent  uint64        `json:"messages_sent"`
	MessagesRecv  uint64        `json:"messages_recv"`
	Uptime        time.Duration `json:"uptime"`
}

// ============================================================================
// Hub
// ============================================================================

// Hub manages all WebSocket clients and message broadcasting
type Hub struct {
	clients    map[string]*HubClient
	channels   map[string]map[string]bool // channel -> {clientID: true}
	mu         sync.RWMutex
	broadcast  chan Message
	register   chan *HubClient
	unregister chan string
	logger     *slog.Logger

	// Stats
	totalMessages  atomic.Uint64
	totalBroadcast atomic.Uint64
	totalClients   atomic.Int64
	peakClients    atomic.Int64
	startTime      time.Time

	// Config
	maxClients    int
	bufferSize    int
	heartbeatSec  int
}

// HubConfig configures the hub
type HubConfig struct {
	MaxClients   int
	BufferSize   int
	HeartbeatSec int
}

// DefaultHubConfig returns production defaults
func DefaultHubConfig() HubConfig {
	return HubConfig{
		MaxClients:   1000,
		BufferSize:   256,
		HeartbeatSec: 30,
	}
}

// NewHub creates a new WebSocket hub
func NewHub(config HubConfig, logger *slog.Logger) *Hub {
	if logger == nil {
		logger = slog.Default()
	}
	return &Hub{
		clients:      make(map[string]*HubClient),
		channels:     make(map[string]map[string]bool),
		broadcast:    make(chan Message, 1024),
		register:     make(chan *HubClient, 64),
		unregister:   make(chan string, 64),
		logger:       logger,
		maxClients:   config.MaxClients,
		bufferSize:   config.BufferSize,
		heartbeatSec: config.HeartbeatSec,
		startTime:    time.Now(),
	}
}

// Run starts the hub's main event loop
func (h *Hub) Run(ctx context.Context) {
	heartbeat := time.NewTicker(time.Duration(h.heartbeatSec) * time.Second)
	defer heartbeat.Stop()

	for {
		select {
		case <-ctx.Done():
			h.shutdown()
			return

		case client := <-h.register:
			h.handleRegister(client)

		case clientID := <-h.unregister:
			h.handleUnregister(clientID)

		case msg := <-h.broadcast:
			h.handleBroadcast(msg)

		case <-heartbeat.C:
			h.sendHeartbeats()
		}
	}
}

// Register adds a new client to the hub
func (h *Hub) Register(client *HubClient) error {
	if h.totalClients.Load() >= int64(h.maxClients) {
		return fmt.Errorf("hub full: max %d clients reached", h.maxClients)
	}
	h.register <- client
	return nil
}

// Unregister removes a client from the hub
func (h *Hub) Unregister(clientID string) {
	h.unregister <- clientID
}

// Broadcast sends a message to all clients on the specified channel
func (h *Hub) Broadcast(msg Message) {
	h.broadcast <- msg
}

// BroadcastToChannel sends a message only to clients subscribed to a channel
func (h *Hub) BroadcastToChannel(channel string, msg Message) {
	msg.Channel = channel
	h.broadcast <- msg
}

// DirectMessage sends a message to a specific client
func (h *Hub) DirectMessage(clientID string, msg Message) bool {
	h.mu.RLock()
	client, ok := h.clients[clientID]
	h.mu.RUnlock()

	if !ok {
		return false
	}
	return client.Send(msg)
}

// SubscribeClient subscribes a client to a channel
func (h *Hub) SubscribeClient(clientID, channel string) bool {
	h.mu.Lock()
	defer h.mu.Unlock()

	client, ok := h.clients[clientID]
	if !ok {
		return false
	}

	client.Subscribe(channel)

	if h.channels[channel] == nil {
		h.channels[channel] = make(map[string]bool)
	}
	h.channels[channel][clientID] = true

	h.logger.Info("client subscribed",
		"client_id", clientID,
		"channel", channel)
	return true
}

// UnsubscribeClient removes a client from a channel
func (h *Hub) UnsubscribeClient(clientID, channel string) bool {
	h.mu.Lock()
	defer h.mu.Unlock()

	client, ok := h.clients[clientID]
	if !ok {
		return false
	}

	client.Unsubscribe(channel)
	if h.channels[channel] != nil {
		delete(h.channels[channel], clientID)
		if len(h.channels[channel]) == 0 {
			delete(h.channels, channel)
		}
	}
	return true
}

// ClientCount returns current number of connected clients
func (h *Hub) ClientCount() int {
	return int(h.totalClients.Load())
}

// ChannelCount returns number of active channels
func (h *Hub) ChannelCount() int {
	h.mu.RLock()
	defer h.mu.RUnlock()
	return len(h.channels)
}

// HubStats returns aggregate statistics
func (h *Hub) HubStats() HubStatsReport {
	h.mu.RLock()
	channelStats := make(map[string]int)
	for ch, clients := range h.channels {
		channelStats[ch] = len(clients)
	}
	h.mu.RUnlock()

	return HubStatsReport{
		TotalClients:    int(h.totalClients.Load()),
		PeakClients:     int(h.peakClients.Load()),
		TotalMessages:   h.totalMessages.Load(),
		TotalBroadcasts: h.totalBroadcast.Load(),
		ActiveChannels:  len(channelStats),
		ChannelClients:  channelStats,
		Uptime:          time.Since(h.startTime),
	}
}

// HubStatsReport contains hub-level statistics
type HubStatsReport struct {
	TotalClients    int            `json:"total_clients"`
	PeakClients     int            `json:"peak_clients"`
	TotalMessages   uint64         `json:"total_messages"`
	TotalBroadcasts uint64         `json:"total_broadcasts"`
	ActiveChannels  int            `json:"active_channels"`
	ChannelClients  map[string]int `json:"channel_clients"`
	Uptime          time.Duration  `json:"uptime"`
}

// ============================================================================
// Internal handlers
// ============================================================================

func (h *Hub) handleRegister(client *HubClient) {
	h.mu.Lock()
	h.clients[client.ID] = client
	h.mu.Unlock()

	current := h.totalClients.Add(1)
	for {
		peak := h.peakClients.Load()
		if current <= peak || h.peakClients.CompareAndSwap(peak, current) {
			break
		}
	}

	h.logger.Info("client registered",
		"client_id", client.ID,
		"total_clients", current)
}

func (h *Hub) handleUnregister(clientID string) {
	h.mu.Lock()
	client, ok := h.clients[clientID]
	if ok {
		delete(h.clients, clientID)
		// Remove from all channels
		for ch, members := range h.channels {
			delete(members, clientID)
			if len(members) == 0 {
				delete(h.channels, ch)
			}
		}
		close(client.SendCh)
	}
	h.mu.Unlock()

	if ok {
		h.totalClients.Add(-1)
		h.logger.Info("client unregistered", "client_id", clientID)
	}
}

func (h *Hub) handleBroadcast(msg Message) {
	h.totalBroadcast.Add(1)
	h.totalMessages.Add(1)

	h.mu.RLock()
	defer h.mu.RUnlock()

	if msg.Channel != "" {
		// Channel-specific broadcast
		members, ok := h.channels[msg.Channel]
		if !ok {
			return
		}
		for clientID := range members {
			if client, ok := h.clients[clientID]; ok {
				client.Send(msg)
			}
		}
	} else {
		// Global broadcast
		for _, client := range h.clients {
			client.Send(msg)
		}
	}
}

func (h *Hub) sendHeartbeats() {
	msg := NewMessage(MsgHeartbeat, map[string]any{
		"server_time": time.Now().UnixMilli(),
		"clients":     h.totalClients.Load(),
	})

	h.mu.RLock()
	for _, client := range h.clients {
		client.Send(msg)
	}
	h.mu.RUnlock()
}

func (h *Hub) shutdown() {
	h.mu.Lock()
	for id, client := range h.clients {
		close(client.SendCh)
		delete(h.clients, id)
	}
	h.channels = make(map[string]map[string]bool)
	h.mu.Unlock()

	h.logger.Info("hub shutdown complete")
}

// ============================================================================
// Event Bus — Typed event publishing
// ============================================================================

// EventBus provides a typed event publishing layer over the hub
type EventBus struct {
	hub        *Hub
	middleware []EventMiddleware
}

// EventMiddleware can transform or filter events before broadcast
type EventMiddleware func(Message) (Message, bool)

// NewEventBus creates an event bus backed by the hub
func NewEventBus(hub *Hub) *EventBus {
	return &EventBus{
		hub:        hub,
		middleware: make([]EventMiddleware, 0),
	}
}

// Use adds middleware to the event pipeline
func (eb *EventBus) Use(mw EventMiddleware) {
	eb.middleware = append(eb.middleware, mw)
}

// Publish sends an event through middleware and then broadcasts
func (eb *EventBus) Publish(event Message) bool {
	msg := event
	for _, mw := range eb.middleware {
		var ok bool
		msg, ok = mw(msg)
		if !ok {
			return false // Filtered
		}
	}
	eb.hub.Broadcast(msg)
	return true
}

// PublishToChannel sends an event to a specific channel
func (eb *EventBus) PublishToChannel(channel string, event Message) bool {
	msg := event
	for _, mw := range eb.middleware {
		var ok bool
		msg, ok = mw(msg)
		if !ok {
			return false
		}
	}
	eb.hub.BroadcastToChannel(channel, msg)
	return true
}

// ============================================================================
// Rate Limiter
// ============================================================================

// RateLimiter implements a token bucket rate limiter per client
type RateLimiter struct {
	mu      sync.Mutex
	buckets map[string]*tokenBucket
	rate    float64 // tokens per second
	burst   int     // max burst size
}

type tokenBucket struct {
	tokens    float64
	lastFill  time.Time
}

// NewRateLimiter creates a rate limiter
func NewRateLimiter(ratePerSecond float64, burstSize int) *RateLimiter {
	return &RateLimiter{
		buckets: make(map[string]*tokenBucket),
		rate:    ratePerSecond,
		burst:   burstSize,
	}
}

// Allow checks if a client is within rate limits
func (rl *RateLimiter) Allow(clientID string) bool {
	rl.mu.Lock()
	defer rl.mu.Unlock()

	bucket, ok := rl.buckets[clientID]
	if !ok {
		bucket = &tokenBucket{
			tokens:   float64(rl.burst),
			lastFill: time.Now(),
		}
		rl.buckets[clientID] = bucket
	}

	// Refill tokens
	now := time.Now()
	elapsed := now.Sub(bucket.lastFill).Seconds()
	bucket.tokens = math.Min(float64(rl.burst), bucket.tokens+elapsed*rl.rate)
	bucket.lastFill = now

	if bucket.tokens >= 1 {
		bucket.tokens--
		return true
	}
	return false
}

// Cleanup removes stale buckets
func (rl *RateLimiter) Cleanup(maxAge time.Duration) int {
	rl.mu.Lock()
	defer rl.mu.Unlock()

	now := time.Now()
	removed := 0
	for id, bucket := range rl.buckets {
		if now.Sub(bucket.lastFill) > maxAge {
			delete(rl.buckets, id)
			removed++
		}
	}
	return removed
}

// ============================================================================
// Message Serialization
// ============================================================================

// Serialize converts a message to JSON bytes
func (m Message) Serialize() ([]byte, error) {
	return json.Marshal(m)
}

// DeserializeMessage parses JSON bytes into a Message
func DeserializeMessage(data []byte) (Message, error) {
	var msg Message
	err := json.Unmarshal(data, &msg)
	return msg, err
}

// ============================================================================
// Utility
// ============================================================================

var _idCounter atomic.Uint64

func generateID() string {
	n := _idCounter.Add(1)
	return fmt.Sprintf("msg_%d_%d", time.Now().UnixMilli(), n)
}

// FormatReport generates a human-readable hub status report
func FormatReport(stats HubStatsReport) string {
	var sb strings.Builder
	sb.WriteString("═══ WebSocket Hub Status ═══\n")
	sb.WriteString(fmt.Sprintf("Clients: %d (peak: %d)\n", stats.TotalClients, stats.PeakClients))
	sb.WriteString(fmt.Sprintf("Messages: %d sent, %d broadcasts\n", stats.TotalMessages, stats.TotalBroadcasts))
	sb.WriteString(fmt.Sprintf("Channels: %d active\n", stats.ActiveChannels))
	sb.WriteString(fmt.Sprintf("Uptime: %s\n", stats.Uptime.Round(time.Second)))

	if len(stats.ChannelClients) > 0 {
		sb.WriteString("\nChannel Subscribers:\n")
		for ch, count := range stats.ChannelClients {
			sb.WriteString(fmt.Sprintf("  %-20s %d\n", ch, count))
		}
	}

	return sb.String()
}

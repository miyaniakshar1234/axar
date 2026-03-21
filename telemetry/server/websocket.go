package server

import (
	"encoding/json"
	"log"
	"net/http"
	"sync"
	"time"

	"github.com/gorilla/websocket"
)

// Implementing CommandDesign.md WebSockets bounds for live TUI & React dashboard injections

var upgrader = websocket.Upgrader{
	CheckOrigin: func(r *http.Request) bool {
		return true // Allow cross-origin for local daemon
	},
}

type Client struct {
	Conn     *websocket.Conn
	Send     chan []byte
	Pool     *WebSocketPool
	ClientID string
}

type WebSocketPool struct {
	Clients    map[*Client]bool
	Broadcast  chan []byte
	Register   chan *Client
	Unregister chan *Client
	mu         sync.RWMutex
}

func NewWebSocketPool() *WebSocketPool {
	return &WebSocketPool{
		Clients:    make(map[*Client]bool),
		Broadcast:  make(chan []byte, 1024),
		Register:   make(chan *Client),
		Unregister: make(chan *Client),
	}
}

func (pool *WebSocketPool) Start() {
	for {
		select {
		case client := <-pool.Register:
			pool.mu.Lock()
			pool.Clients[client] = true
			pool.mu.Unlock()
			log.Printf("New WS Client Connected: %s\n", client.ClientID)

		case client := <-pool.Unregister:
			pool.mu.Lock()
			if _, ok := pool.Clients[client]; ok {
				delete(pool.Clients, client)
				close(client.Send)
			}
			pool.mu.Unlock()
			log.Printf("WS Client Disconnected: %s\n", client.ClientID)

		case message := <-pool.Broadcast:
			pool.mu.RLock()
			for client := range pool.Clients {
				select {
				case client.Send <- message:
				default:
					close(client.Send)
					delete(pool.Clients, client)
				}
			}
			pool.mu.RUnlock()
		}
	}
}

func (c *Client) ReadPump() {
	defer func() {
		c.Pool.Unregister <- c
		c.Conn.Close()
	}()
	c.Conn.SetReadLimit(512)
	c.Conn.SetReadDeadline(time.Now().Add(60 * time.Second))
	c.Conn.SetPongHandler(func(string) error { c.Conn.SetReadDeadline(time.Now().Add(60 * time.Second)); return nil })
	for {
		_, _, err := c.Conn.ReadMessage()
		if err != nil {
			if websocket.IsUnexpectedCloseError(err, websocket.CloseGoingAway, websocket.CloseAbnormalClosure) {
				log.Printf("error: %v", err)
			}
			break
		}
	}
}

func (c *Client) WritePump() {
	ticker := time.NewTicker(54 * time.Second)
	defer func() {
		ticker.Stop()
		c.Conn.Close()
	}()
	for {
		select {
		case message, ok := <-c.Send:
			c.Conn.SetWriteDeadline(time.Now().Add(10 * time.Second))
			if !ok {
				c.Conn.WriteMessage(websocket.CloseMessage, []byte{})
				return
			}

			w, err := c.Conn.NextWriter(websocket.TextMessage)
			if err != nil {
				return
			}
			w.Write(message)

			// Add queued messages
			n := len(c.Send)
			for i := 0; i < n; i++ {
				w.Write([]byte{'\n'})
				w.Write(<-c.Send)
			}

			if err := w.Close(); err != nil {
				return
			}
		case <-ticker.C:
			c.Conn.SetWriteDeadline(time.Now().Add(10 * time.Second))
			if err := c.Conn.WriteMessage(websocket.PingMessage, nil); err != nil {
				return
			}
		}
	}
}

func ServeWebSocket(pool *WebSocketPool, w http.ResponseWriter, r *http.Request) {
	conn, err := upgrader.Upgrade(w, r, nil)
	if err != nil {
		log.Println(err)
		return
	}
	client := &Client{
		Conn:     conn,
		Send:     make(chan []byte, 256),
		Pool:     pool,
		ClientID: r.RemoteAddr,
	}
	client.Pool.Register <- client

	go client.WritePump()
	go client.ReadPump()
}

// PushPulse generates a live system pulse to all connected TUI nodes
func (pool *WebSocketPool) PushPulse(data interface{}) {
	payload, err := json.Marshal(data)
	if err == nil {
		pool.Broadcast <- payload
	}
}

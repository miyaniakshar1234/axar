package ipc

import (
    "net"
    "os"
    "os/signal"
    "syscall"
    "log/slog"
    "io"

    "github.com/vmihailenco/msgpack/v5"
)

// SocketServer handles IPC communication with the Rust core daemon
type SocketServer struct {
    socketPath string
    logger     *slog.Logger
}

func NewSocketServer(path string, logger *slog.Logger) *SocketServer {
    return &SocketServer{
        socketPath: path,
        logger:     logger,
    }
}

func (s *SocketServer) Start() error {
    if err := os.RemoveAll(s.socketPath); err != nil {
        s.logger.Error("Failed to remove old socket file", "err", err)
    }

    listener, err := net.Listen("unix", s.socketPath)
    if err != nil {
        return err
    }

    s.logger.Info("IPC Socket Server listening", "path", s.socketPath)

    // Handle graceful shutdown
    c := make(chan os.Signal, 1)
    signal.Notify(c, os.Interrupt, syscall.SIGTERM)
    go func() {
        <-c
        s.logger.Info("Shutting down IPC Socket")
        listener.Close()
        os.Exit(0)
    }()

    for {
        conn, err := listener.Accept()
        if err != nil {
            s.logger.Error("Socket accept failed", "err", err)
            continue
        }
        go s.handleConnection(conn)
    }
}

func (s *SocketServer) handleConnection(conn net.Conn) {
    defer conn.Close()
    
    decoder := msgpack.NewDecoder(conn)
    for {
        var payload MessagePayload
        if err := decoder.Decode(&payload); err != nil {
            if err == io.EOF {
                break
            }
            s.logger.Error("Failed to decode MessagePack payload", "err", err)
            break
        }
        
        s.processMessage(payload)
    }
}

func (s *SocketServer) processMessage(payload MessagePayload) {
    // Process the exact 26 types from Rust
    s.logger.Info("Received IPC Message", "type", payload.Message.Type, "seq", payload.SequenceID)
    
    switch payload.Message.Type {
    case "Shutdown":
        s.logger.Info("Received graceful shutdown command from Rust ProcessOrchestrator")
        os.Exit(0)
    case "TelemetryPing":
        // Handle Telemetry Ping metric
    case "HealthCheckReport":
        // Send active pings
    }
}

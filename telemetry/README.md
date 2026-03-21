# AXAR Go Telemetry Server

Real-time telemetry, metrics collection, and WebSocket-based developer analytics server.

## Structure

```
telemetry/
├── cmd/server/       # Application entry point
└── internal/
    ├── engine/       # Analytics, metrics, scanner services
    │   ├── analytics/
    │   ├── metrics/
    │   └── scanner/
    ├── http/         # HTTP layer: API, handlers, middleware, WebSocket
    │   ├── api/
    │   ├── handlers/
    │   ├── middleware/
    │   └── server/
    ├── bus/          # Event bus, message broker, distributed locks
    ├── config/       # Configuration management
    ├── db/           # Database connection pooling
    ├── health/       # Health monitoring & aggregation
    ├── ipc/          # Inter-process communication with Rust
    ├── logger/       # Structured log aggregation
    ├── mesh/         # Service mesh & registry
    ├── models/       # Telemetry data models
    ├── plugin/       # Plugin system
    ├── resilience/   # Circuit breakers, rate limiters
    ├── scheduler/    # Task orchestration
    └── services/     # Core business services
```

## Building

```bash
go build -o axar-telemetry ./cmd/server/
```

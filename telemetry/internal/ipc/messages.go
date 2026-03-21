package ipc

// MessagePayload represents the exact envelope produced by Rust
type MessagePayload struct {
    SourceID   string      `msgpack:"source_id"`
    SequenceID uint64      `msgpack:"sequence_id"`
    Message    MessageType `msgpack:"message"`
}

// MessageType acts as a discriminated union equivalent mapping to Rust Enums
type MessageType struct {
    Type    string         `msgpack:"type"`
    Payload map[string]any `msgpack:"payload"` // Raw fields of the struct variants
}

// The following fields correspond to the keys in the maps from the 26 enum variants:
// - Handshake
// - Heartbeat
// - Shutdown
// - ConfigSync
// - StatusUpdate
// - SpaceScannerStart
// - SpaceScannerProgress
// - SpaceScannerDone
// - ProjectDetected
// - DependencyAnalysis
// - AstExtractionRequest
// - AstExtractionResponse
// - EmbeddingRequest
// - EmbeddingResponse
// - InsightRequest
// - TelemetryPing
// - TelemetryBatch
// - HeatmapQuery
// - HeatmapResponse
// - HealthCheckReport
// - SharedMemoryMap
// - FileWatchEvent
// - TerminalLog
// - BackupProgress
// - TaskDagState
// - ErrorCondition

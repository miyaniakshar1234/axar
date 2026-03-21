// ============================================================================
// AXAR Inter-Process Communication Layer
// Rust ↔ Go (telemetry) and Rust ↔ Python (ML) via MessagePack-over-stdin
// From CompleteStack.md: "IPC mechanisms"
// the character of your code. the character of you.
// ============================================================================

use std::collections::HashMap;
use std::io::{self, Read, Write};
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::sync::mpsc;
use std::time::{Duration, Instant};

// ============================================================================
// IPC Protocol
// ============================================================================

/// IPC message header: 4-byte length prefix (big-endian) + MessagePack payload
/// This is a zero-dependency framing protocol for subprocess communication.
const HEADER_SIZE: usize = 4;
const MAX_MESSAGE_SIZE: usize = 10 * 1024 * 1024; // 10 MB max message

/// Envelope wrapping all IPC messages between Rust host and child processes
#[derive(Debug, Clone)]
pub struct IpcMessage {
    /// Message type identifier
    pub msg_type: MessageType,
    /// Request ID for correlation
    pub request_id: u64,
    /// Payload data
    pub payload: IpcPayload,
    /// Timestamp when message was created
    pub timestamp_ms: u64,
}

/// All supported message types in the IPC protocol
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum MessageType {
    // ── General ──
    Ping,
    Pong,
    Shutdown,
    Ready,
    Error,

    // ── Rust → Go (Telemetry Server) ──
    TelemetryPing,           // Send usage ping
    TelemetryBatch,          // Send batch of pings
    TelemetryQuery,          // Request telemetry data
    TelemetryResponse,       // Response with telemetry data
    HeatmapRequest,          // Request heatmap data
    HeatmapResponse,         // Response with heatmap grid

    // ── Rust → Python (ML Engine) ──
    EmbeddingRequest,        // Generate embeddings for code
    EmbeddingResponse,       // Embedding vectors
    SimilarityRequest,       // Find similar code
    SimilarityResponse,      // Similarity results
    SummaryRequest,          // Generate code summary
    SummaryResponse,         // Summary text
    PatternAnalysis,         // Run pattern detection
    PatternResult,           // Pattern analysis results
    InsightRequest,          // Generate developer insight
    InsightResponse,         // Insight data
    AskQuestion,             // Natural language question
    AskAnswer,               // Answer to question

    // ── Child → Rust (status updates) ──
    ProgressUpdate,          // Progress percentage
    LogMessage,              // Log entry from child
    MetricUpdate,            // Metric value update
}

impl MessageType {
    pub fn id(&self) -> u8 {
        match self {
            Self::Ping => 0, Self::Pong => 1, Self::Shutdown => 2,
            Self::Ready => 3, Self::Error => 4,
            Self::TelemetryPing => 10, Self::TelemetryBatch => 11,
            Self::TelemetryQuery => 12, Self::TelemetryResponse => 13,
            Self::HeatmapRequest => 14, Self::HeatmapResponse => 15,
            Self::EmbeddingRequest => 20, Self::EmbeddingResponse => 21,
            Self::SimilarityRequest => 22, Self::SimilarityResponse => 23,
            Self::SummaryRequest => 24, Self::SummaryResponse => 25,
            Self::PatternAnalysis => 26, Self::PatternResult => 27,
            Self::InsightRequest => 28, Self::InsightResponse => 29,
            Self::AskQuestion => 30, Self::AskAnswer => 31,
            Self::ProgressUpdate => 40, Self::LogMessage => 41,
            Self::MetricUpdate => 42,
        }
    }

    pub fn from_id(id: u8) -> Option<Self> {
        match id {
            0 => Some(Self::Ping), 1 => Some(Self::Pong),
            2 => Some(Self::Shutdown), 3 => Some(Self::Ready),
            4 => Some(Self::Error),
            10 => Some(Self::TelemetryPing), 11 => Some(Self::TelemetryBatch),
            12 => Some(Self::TelemetryQuery), 13 => Some(Self::TelemetryResponse),
            14 => Some(Self::HeatmapRequest), 15 => Some(Self::HeatmapResponse),
            20 => Some(Self::EmbeddingRequest), 21 => Some(Self::EmbeddingResponse),
            22 => Some(Self::SimilarityRequest), 23 => Some(Self::SimilarityResponse),
            24 => Some(Self::SummaryRequest), 25 => Some(Self::SummaryResponse),
            26 => Some(Self::PatternAnalysis), 27 => Some(Self::PatternResult),
            28 => Some(Self::InsightRequest), 29 => Some(Self::InsightResponse),
            30 => Some(Self::AskQuestion), 31 => Some(Self::AskAnswer),
            40 => Some(Self::ProgressUpdate), 41 => Some(Self::LogMessage),
            42 => Some(Self::MetricUpdate),
            _ => None,
        }
    }

    pub fn is_response(&self) -> bool {
        matches!(self,
            Self::Pong | Self::Ready | Self::Error |
            Self::TelemetryResponse | Self::HeatmapResponse |
            Self::EmbeddingResponse | Self::SimilarityResponse |
            Self::SummaryResponse | Self::PatternResult |
            Self::InsightResponse | Self::AskAnswer
        )
    }
}

/// IPC payload variants
#[derive(Debug, Clone)]
pub enum IpcPayload {
    Empty,
    Text(String),
    Json(String),
    Binary(Vec<u8>),
    Error { code: i32, message: String },
    Progress { percent: f64, message: String },
    Metric { name: String, value: f64, tags: HashMap<String, String> },
    Embedding { vectors: Vec<Vec<f32>>, labels: Vec<String> },
    Similarity { results: Vec<SimilarityResult> },
    Heatmap { grid: Vec<Vec<f64>>, labels_x: Vec<String>, labels_y: Vec<String> },
}

#[derive(Debug, Clone)]
pub struct SimilarityResult {
    pub item_id: String,
    pub label: String,
    pub score: f64,
    pub snippet: Option<String>,
}

// ============================================================================
// IPC errors
// ============================================================================

#[derive(Debug)]
pub enum IpcError {
    IoError(io::Error),
    MessageTooLarge(usize),
    InvalidHeader,
    InvalidMessageType(u8),
    DeserializationError(String),
    SerializationError(String),
    Timeout(Duration),
    ProcessNotRunning,
    ProcessExited(i32),
    ChannelClosed,
}

impl std::fmt::Display for IpcError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::IoError(e) => write!(f, "IPC I/O error: {e}"),
            Self::MessageTooLarge(size) => write!(f, "IPC message too large: {size} bytes"),
            Self::InvalidHeader => write!(f, "Invalid IPC message header"),
            Self::InvalidMessageType(id) => write!(f, "Unknown IPC message type: {id}"),
            Self::DeserializationError(msg) => write!(f, "IPC deserialization error: {msg}"),
            Self::SerializationError(msg) => write!(f, "IPC serialization error: {msg}"),
            Self::Timeout(d) => write!(f, "IPC timeout after {:.1}s", d.as_secs_f64()),
            Self::ProcessNotRunning => write!(f, "Child process is not running"),
            Self::ProcessExited(code) => write!(f, "Child process exited with code {code}"),
            Self::ChannelClosed => write!(f, "IPC channel closed"),
        }
    }
}

impl std::error::Error for IpcError {}

pub type IpcResult<T> = Result<T, IpcError>;

// ============================================================================
// Child Process Manager
// ============================================================================

/// Manager for a child process with IPC channels
pub struct ChildProcess {
    pub name: String,
    pub process_type: ProcessType,
    pub pid: Option<u32>,
    pub state: ProcessState,
    pub started_at: Option<Instant>,
    pub command: String,
    pub args: Vec<String>,
    pub env_vars: HashMap<String, String>,
    pub working_dir: Option<PathBuf>,
    pub request_counter: u64,
    pub messages_sent: u64,
    pub messages_received: u64,
    pub bytes_sent: u64,
    pub bytes_received: u64,
    pub last_heartbeat: Option<Instant>,
    pub heartbeat_interval: Duration,
    pub restart_count: u32,
    pub max_restarts: u32,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ProcessType {
    GoTelemetry,
    PythonMl,
    ZigScanner,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ProcessState {
    NotStarted,
    Starting,
    Ready,
    Busy,
    Unhealthy,
    Stopping,
    Stopped,
    Crashed,
}

impl ChildProcess {
    /// Create a new child process configuration for the Go telemetry server
    pub fn go_telemetry() -> Self {
        Self {
            name: "go-telemetry".into(),
            process_type: ProcessType::GoTelemetry,
            pid: None,
            state: ProcessState::NotStarted,
            started_at: None,
            command: "go".into(),
            args: vec!["run".into(), "./telemetry/main.go".into()],
            env_vars: HashMap::from([
                ("AXAR_IPC_MODE".into(), "msgpack".into()),
                ("AXAR_TELEMETRY_PORT".into(), "7331".into()),
            ]),
            working_dir: None,
            request_counter: 0,
            messages_sent: 0,
            messages_received: 0,
            bytes_sent: 0,
            bytes_received: 0,
            last_heartbeat: None,
            heartbeat_interval: Duration::from_secs(30),
            restart_count: 0,
            max_restarts: 3,
        }
    }

    /// Create a new child process configuration for the Python ML engine
    pub fn python_ml() -> Self {
        Self {
            name: "python-ml".into(),
            process_type: ProcessType::PythonMl,
            pid: None,
            state: ProcessState::NotStarted,
            started_at: None,
            command: "python".into(),
            args: vec!["-m".into(), "axar_ml".into(), "--ipc".into(), "msgpack".into()],
            env_vars: HashMap::from([
                ("AXAR_IPC_MODE".into(), "msgpack".into()),
                ("AXAR_ML_MODEL".into(), "local".into()),
                ("TOKENIZERS_PARALLELISM".into(), "false".into()),
            ]),
            working_dir: None,
            request_counter: 0,
            messages_sent: 0,
            messages_received: 0,
            bytes_sent: 0,
            bytes_received: 0,
            last_heartbeat: None,
            heartbeat_interval: Duration::from_secs(60),
            restart_count: 0,
            max_restarts: 2,
        }
    }

    /// Get the next request ID
    pub fn next_request_id(&mut self) -> u64 {
        self.request_counter += 1;
        self.request_counter
    }

    /// Update stats after sending a message
    pub fn record_sent(&mut self, bytes: u64) {
        self.messages_sent += 1;
        self.bytes_sent += bytes;
    }

    /// Update stats after receiving a message
    pub fn record_received(&mut self, bytes: u64) {
        self.messages_received += 1;
        self.bytes_received += bytes;
        self.last_heartbeat = Some(Instant::now());
    }

    /// Check if process is healthy based on heartbeat
    pub fn is_healthy(&self) -> bool {
        if self.state != ProcessState::Ready && self.state != ProcessState::Busy {
            return false;
        }
        if let Some(last) = self.last_heartbeat {
            last.elapsed() < self.heartbeat_interval * 3
        } else {
            // No heartbeat yet, check if recently started
            self.started_at
                .map(|s| s.elapsed() < Duration::from_secs(30))
                .unwrap_or(false)
        }
    }

    /// Check if can be restarted
    pub fn can_restart(&self) -> bool {
        self.restart_count < self.max_restarts
    }

    /// Status summary string
    pub fn status_summary(&self) -> String {
        format!(
            "{}: {:?} (pid={}, sent={}, recv={}, restarts={})",
            self.name,
            self.state,
            self.pid.map(|p| p.to_string()).unwrap_or("?".into()),
            self.messages_sent,
            self.messages_received,
            self.restart_count,
        )
    }
}

// ============================================================================
// IPC Channel — abstraction over the MessagePack-over-stdin protocol
// ============================================================================

/// Bidirectional IPC channel for communicating with a child process
pub struct IpcChannel {
    pub child: ChildProcess,
    pub response_timeout: Duration,
    pub pending_requests: HashMap<u64, PendingRequest>,
}

#[derive(Debug)]
pub struct PendingRequest {
    pub request_id: u64,
    pub sent_at: Instant,
    pub msg_type: MessageType,
}

impl IpcChannel {
    /// Create a new IPC channel for a child process
    pub fn new(child: ChildProcess) -> Self {
        Self {
            child,
            response_timeout: Duration::from_secs(30),
            pending_requests: HashMap::new(),
        }
    }

    /// Serialize a message to the wire format
    /// Format: [4-byte length][1-byte msg_type][8-byte request_id][payload bytes]
    pub fn serialize_message(msg: &IpcMessage) -> IpcResult<Vec<u8>> {
        let mut payload_bytes = serialize_payload(&msg.payload)?;
        let msg_meta_size = 1 + 8 + 8; // msg_type + request_id + timestamp
        let total_size = msg_meta_size + payload_bytes.len();

        if total_size > MAX_MESSAGE_SIZE {
            return Err(IpcError::MessageTooLarge(total_size));
        }

        let mut buf = Vec::with_capacity(HEADER_SIZE + total_size);
        // Length header (big-endian u32)
        buf.extend_from_slice(&(total_size as u32).to_be_bytes());
        // Message type
        buf.push(msg.msg_type.id());
        // Request ID (big-endian u64)
        buf.extend_from_slice(&msg.request_id.to_be_bytes());
        // Timestamp (big-endian u64)
        buf.extend_from_slice(&msg.timestamp_ms.to_be_bytes());
        // Payload
        buf.append(&mut payload_bytes);

        Ok(buf)
    }

    /// Deserialize a message from bytes (after reading header + body)
    pub fn deserialize_message(data: &[u8]) -> IpcResult<IpcMessage> {
        if data.len() < 17 {
            return Err(IpcError::InvalidHeader);
        }

        let msg_type_id = data[0];
        let msg_type = MessageType::from_id(msg_type_id)
            .ok_or(IpcError::InvalidMessageType(msg_type_id))?;

        let request_id = u64::from_be_bytes(data[1..9].try_into()
            .map_err(|_| IpcError::InvalidHeader)?);
        let timestamp_ms = u64::from_be_bytes(data[9..17].try_into()
            .map_err(|_| IpcError::InvalidHeader)?);

        let payload = deserialize_payload(&data[17..], &msg_type)?;

        Ok(IpcMessage {
            msg_type,
            request_id,
            payload,
            timestamp_ms,
        })
    }

    /// Track a pending request
    pub fn track_request(&mut self, msg: &IpcMessage) {
        self.pending_requests.insert(msg.request_id, PendingRequest {
            request_id: msg.request_id,
            sent_at: Instant::now(),
            msg_type: msg.msg_type.clone(),
        });
    }

    /// Complete a pending request
    pub fn complete_request(&mut self, request_id: u64) -> Option<PendingRequest> {
        self.pending_requests.remove(&request_id)
    }

    /// Check for timed-out requests
    pub fn check_timeouts(&mut self) -> Vec<PendingRequest> {
        let timeout = self.response_timeout;
        let timed_out: Vec<u64> = self.pending_requests.iter()
            .filter(|(_, req)| req.sent_at.elapsed() > timeout)
            .map(|(id, _)| *id)
            .collect();

        timed_out.iter()
            .filter_map(|id| self.pending_requests.remove(id))
            .collect()
    }
}

// ============================================================================
// Serialization helpers (simplified MessagePack-like encoding)
// ============================================================================

fn serialize_payload(payload: &IpcPayload) -> IpcResult<Vec<u8>> {
    match payload {
        IpcPayload::Empty => Ok(vec![0]),
        IpcPayload::Text(s) => {
            let bytes = s.as_bytes();
            let mut buf = vec![1];
            buf.extend_from_slice(&(bytes.len() as u32).to_be_bytes());
            buf.extend_from_slice(bytes);
            Ok(buf)
        }
        IpcPayload::Json(s) => {
            let bytes = s.as_bytes();
            let mut buf = vec![2];
            buf.extend_from_slice(&(bytes.len() as u32).to_be_bytes());
            buf.extend_from_slice(bytes);
            Ok(buf)
        }
        IpcPayload::Binary(data) => {
            let mut buf = vec![3];
            buf.extend_from_slice(&(data.len() as u32).to_be_bytes());
            buf.extend_from_slice(data);
            Ok(buf)
        }
        IpcPayload::Error { code, message } => {
            let mut buf = vec![4];
            buf.extend_from_slice(&(*code as i32).to_be_bytes());
            let bytes = message.as_bytes();
            buf.extend_from_slice(&(bytes.len() as u32).to_be_bytes());
            buf.extend_from_slice(bytes);
            Ok(buf)
        }
        IpcPayload::Progress { percent, message } => {
            let mut buf = vec![5];
            buf.extend_from_slice(&percent.to_be_bytes());
            let bytes = message.as_bytes();
            buf.extend_from_slice(&(bytes.len() as u32).to_be_bytes());
            buf.extend_from_slice(bytes);
            Ok(buf)
        }
        IpcPayload::Metric { name, value, tags } => {
            let json = format!("{{\"name\":\"{}\",\"value\":{},\"tag_count\":{}}}", name, value, tags.len());
            let bytes = json.as_bytes();
            let mut buf = vec![6];
            buf.extend_from_slice(&(bytes.len() as u32).to_be_bytes());
            buf.extend_from_slice(bytes);
            Ok(buf)
        }
        IpcPayload::Embedding { vectors, labels } => {
            let json = format!("{{\"vector_count\":{},\"label_count\":{}}}", vectors.len(), labels.len());
            let bytes = json.as_bytes();
            let mut buf = vec![7];
            buf.extend_from_slice(&(bytes.len() as u32).to_be_bytes());
            buf.extend_from_slice(bytes);
            Ok(buf)
        }
        IpcPayload::Similarity { results } => {
            let json = format!("{{\"result_count\":{}}}", results.len());
            let bytes = json.as_bytes();
            let mut buf = vec![8];
            buf.extend_from_slice(&(bytes.len() as u32).to_be_bytes());
            buf.extend_from_slice(bytes);
            Ok(buf)
        }
        IpcPayload::Heatmap { grid, labels_x, labels_y } => {
            let json = format!("{{\"rows\":{},\"cols\":{},\"x_labels\":{},\"y_labels\":{}}}",
                grid.len(), grid.first().map(|r| r.len()).unwrap_or(0),
                labels_x.len(), labels_y.len());
            let bytes = json.as_bytes();
            let mut buf = vec![9];
            buf.extend_from_slice(&(bytes.len() as u32).to_be_bytes());
            buf.extend_from_slice(bytes);
            Ok(buf)
        }
    }
}

fn deserialize_payload(data: &[u8], _msg_type: &MessageType) -> IpcResult<IpcPayload> {
    if data.is_empty() {
        return Ok(IpcPayload::Empty);
    }

    let payload_type = data[0];
    let rest = &data[1..];

    match payload_type {
        0 => Ok(IpcPayload::Empty),
        1 | 2 => {
            if rest.len() < 4 { return Err(IpcError::InvalidHeader); }
            let len = u32::from_be_bytes(rest[..4].try_into().unwrap()) as usize;
            if rest.len() < 4 + len { return Err(IpcError::InvalidHeader); }
            let text = String::from_utf8_lossy(&rest[4..4+len]).to_string();
            if payload_type == 1 { Ok(IpcPayload::Text(text)) }
            else { Ok(IpcPayload::Json(text)) }
        }
        3 => {
            if rest.len() < 4 { return Err(IpcError::InvalidHeader); }
            let len = u32::from_be_bytes(rest[..4].try_into().unwrap()) as usize;
            if rest.len() < 4 + len { return Err(IpcError::InvalidHeader); }
            Ok(IpcPayload::Binary(rest[4..4+len].to_vec()))
        }
        4 => {
            if rest.len() < 8 { return Err(IpcError::InvalidHeader); }
            let code = i32::from_be_bytes(rest[..4].try_into().unwrap());
            let msg_len = u32::from_be_bytes(rest[4..8].try_into().unwrap()) as usize;
            let message = if rest.len() >= 8 + msg_len {
                String::from_utf8_lossy(&rest[8..8+msg_len]).to_string()
            } else { "unknown error".into() };
            Ok(IpcPayload::Error { code, message })
        }
        _ => Ok(IpcPayload::Empty),
    }
}

// ============================================================================
// Process orchestration
// ============================================================================

/// Orchestrates all child processes
pub struct ProcessOrchestrator {
    pub processes: Vec<IpcChannel>,
    pub startup_order: Vec<ProcessType>,
    pub shutdown_timeout: Duration,
}

impl ProcessOrchestrator {
    pub fn new() -> Self {
        Self {
            processes: Vec::new(),
            startup_order: vec![ProcessType::GoTelemetry, ProcessType::PythonMl],
            shutdown_timeout: Duration::from_secs(5),
        }
    }

    /// Register a child process
    pub fn register(&mut self, child: ChildProcess) {
        self.processes.push(IpcChannel::new(child));
    }

    /// Get a mutable reference to a specific process channel
    pub fn get_channel(&mut self, process_type: &ProcessType) -> Option<&mut IpcChannel> {
        self.processes.iter_mut()
            .find(|ch| ch.child.process_type == *process_type)
    }

    /// Check health of all processes
    pub fn health_check(&self) -> Vec<(String, bool)> {
        self.processes.iter()
            .map(|ch| (ch.child.name.clone(), ch.child.is_healthy()))
            .collect()
    }

    /// Get summary of all processes
    pub fn status_summary(&self) -> Vec<String> {
        self.processes.iter()
            .map(|ch| ch.child.status_summary())
            .collect()
    }
}

// ============================================================================
// Tests
// ============================================================================

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_message_type_roundtrip() {
        for id in 0..=42 {
            if let Some(mt) = MessageType::from_id(id) {
                assert_eq!(mt.id(), id);
            }
        }
    }

    #[test]
    fn test_go_telemetry_defaults() {
        let child = ChildProcess::go_telemetry();
        assert_eq!(child.name, "go-telemetry");
        assert_eq!(child.process_type, ProcessType::GoTelemetry);
        assert_eq!(child.state, ProcessState::NotStarted);
    }

    #[test]
    fn test_python_ml_defaults() {
        let child = ChildProcess::python_ml();
        assert_eq!(child.name, "python-ml");
        assert_eq!(child.process_type, ProcessType::PythonMl);
    }

    #[test]
    fn test_serialize_empty_payload() {
        let msg = IpcMessage {
            msg_type: MessageType::Ping,
            request_id: 1,
            payload: IpcPayload::Empty,
            timestamp_ms: 0,
        };
        let bytes = IpcChannel::serialize_message(&msg).unwrap();
        assert!(!bytes.is_empty());
        assert_eq!(bytes[4], 0); // Ping type ID
    }

    #[test]
    fn test_serialize_text_payload() {
        let msg = IpcMessage {
            msg_type: MessageType::SummaryRequest,
            request_id: 42,
            payload: IpcPayload::Text("Hello from Rust".into()),
            timestamp_ms: 1000,
        };
        let bytes = IpcChannel::serialize_message(&msg).unwrap();
        assert!(bytes.len() > HEADER_SIZE + 17);
    }

    #[test]
    fn test_process_health_no_heartbeat() {
        let child = ChildProcess::go_telemetry();
        assert!(!child.is_healthy());
    }

    #[test]
    fn test_request_counter() {
        let mut child = ChildProcess::go_telemetry();
        assert_eq!(child.next_request_id(), 1);
        assert_eq!(child.next_request_id(), 2);
        assert_eq!(child.next_request_id(), 3);
    }

    #[test]
    fn test_orchestrator_register() {
        let mut orch = ProcessOrchestrator::new();
        orch.register(ChildProcess::go_telemetry());
        orch.register(ChildProcess::python_ml());
        assert_eq!(orch.processes.len(), 2);
    }

    #[test]
    fn test_orchestrator_health_check() {
        let mut orch = ProcessOrchestrator::new();
        orch.register(ChildProcess::go_telemetry());
        let health = orch.health_check();
        assert_eq!(health.len(), 1);
        assert_eq!(health[0].0, "go-telemetry");
        assert!(!health[0].1); // Not healthy yet (not started)
    }
}

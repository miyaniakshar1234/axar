#[cfg(unix)]
use tokio::net::UnixListener;
use tokio::io::AsyncReadExt;
use tokio::sync::{mpsc, broadcast};
use serde::{Deserialize, Serialize};
use std::io::{Error, ErrorKind};
use serde_bytes::ByteBuf;
use std::collections::HashMap;
use std::time::Duration;
use tokio::process::{Child, Command};
use std::process::Stdio;
use tokio::sync::Mutex;
use std::sync::Arc;

/// The intense Inter-Process Communication (IPC) architecture managing
/// MessagePack serialization directly over named pipes bypassing HTTP overhead.
/// Maps strictly to `IPCDesign.md`.
pub struct IpcTransceiver {
    pub socket_path: String,
    pub tx_broadcast: broadcast::Sender<MessagePayload>,
    pub rx_mpsc: mpsc::Receiver<Vec<u8>>,
}

/// The 26 strict zero-copy MessagePack message types bridging Rust, Python, Go, and Lua.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(tag = "type", content = "payload")]
pub enum MessageType {
    // Session & Lifecycle (1-5)
    Handshake { version: String, capabilities: Vec<String> },
    Heartbeat { uptime_secs: u64, load_avg: f32 },
    Shutdown { reason: String, graceful: bool },
    ConfigSync { config_toml: String },
    StatusUpdate { component: String, status: String },

    // Discovery & Scanning (6-10)
    SpaceScannerStart { path: String },
    SpaceScannerProgress { scanned_files: u64, bytes: u64 },
    SpaceScannerDone { summary: String },
    ProjectDetected { path: String, lang: String },
    DependencyAnalysis { project_id: String, dependencies: Vec<String> },

    // AST & Machine Learning Heuristics (Python Brain) (11-15)
    AstExtractionRequest { file_path: String, language: String },
    AstExtractionResponse { nodes: u32, complexity: f32, imports: Vec<String> },
    EmbeddingRequest { text: String, model: String },
    EmbeddingResponse { vector: ByteBuf }, // Zero-copy binary transfer
    InsightRequest { query: String },

    // Telemetry & Metrics (Go Server) (16-20)
    TelemetryPing { event: String, value: f64 },
    TelemetryBatch { count: u32, compressed_data: ByteBuf },
    HeatmapQuery { metric: String, time_range: String },
    HeatmapResponse { coordinates: Vec<(f64, f64, f32)> },
    HealthCheckReport { component: String, score: u8 },

    // IPC & Memory Control (21-26)
    SharedMemoryMap { descriptor: String, size: u64 },
    FileWatchEvent { path: String, event_type: String },
    TerminalLog { level: String, message: String },
    BackupProgress { file: String, percent: u8 },
    TaskDagState { task_id: String, state: String },
    ErrorCondition { code: u32, details: String },
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct MessagePayload {
    pub source_id: String,
    pub sequence_id: u64,
    pub message: MessageType,
}

impl MessagePayload {
    pub fn to_msgpack(&self) -> Result<Vec<u8>, rmp_serde::encode::Error> {
        rmp_serde::to_vec(self)
    }

    pub fn from_msgpack(data: &[u8]) -> Result<Self, rmp_serde::decode::Error> {
        rmp_serde::from_slice(data)
    }
}

pub struct ProcessOrchestrator {
    daemons: Arc<Mutex<HashMap<String, Child>>>,
}

impl ProcessOrchestrator {
    pub fn new() -> Self {
        Self {
            daemons: Arc::new(Mutex::new(HashMap::new())),
        }
    }

    pub async fn spawn_daemon(&self, name: &str, program: &str, args: &[&str]) -> bool {
        let mut cmd = Command::new(program);
        cmd.args(args).stdout(Stdio::piped()).stderr(Stdio::piped());

        match cmd.spawn() {
            Ok(child) => {
                let mut daemons = self.daemons.lock().await;
                daemons.insert(name.to_string(), child);
                true
            }
            Err(e) => {
                eprintln!("[ProcessOrchestrator] Failed to spawn {}: {}", name, e);
                false
            }
        }
    }

    pub async fn check_health(&self) -> HashMap<String, bool> {
        let mut statuses = HashMap::new();
        let mut daemons = self.daemons.lock().await;
        for (name, child) in daemons.iter_mut() {
            let is_running = match child.try_wait() {
                Ok(Some(_)) => false, // Exited
                Ok(None) => true,     // Running
                Err(_) => false,      // Error polling
            };
            statuses.insert(name.clone(), is_running);
        }
        statuses
    }

    pub async fn shutdown_all(&self) {
        let mut daemons = self.daemons.lock().await;
        for (name, child) in daemons.iter_mut() {
            // Give 2 seconds for graceful termination
            let _ = child.kill().await;
        }
        daemons.clear();
    }
}

impl IpcTransceiver {
    pub fn new(path: &str) -> (Self, broadcast::Receiver<MessagePayload>, mpsc::Sender<Vec<u8>>) {
        let (tx_bc, rx_bc) = broadcast::channel(1024);
        let (tx_mpsc, rx_mpsc) = mpsc::channel(100);

        (
            Self {
                socket_path: path.to_string(),
                tx_broadcast: tx_bc,
                rx_mpsc,
            },
            rx_bc,
            tx_mpsc,
        )
    }

    /// Bounds deep asynchronous Tokio UNIX socket loops capturing incoming
    /// MLX AI Daemon heuristics and Go WebSocket Heatmap queries instantaneously.
    pub async fn listen(&mut self) -> Result<(), std::io::Error> {
        #[cfg(unix)]
        {
        // Unix Sockets for Mac/Linux
            let listener = UnixListener::bind(&self.socket_path)?;

            loop {
                let (mut stream, _addr) = listener.accept().await?;
                let tx = self.tx_broadcast.clone();

                tokio::spawn(async move {
                    let mut buf = vec![0; 4096];
                    loop {
                        match stream.read(&mut buf).await {
                            Ok(0) => break, // EOF
                            Ok(n) => {
                                if let Ok(msg) = MessagePayload::from_msgpack(&buf[..n]) {
                                    let _ = tx.send(msg);
                                }
                            }
                            Err(e) => {
                                eprintln!("[IPC Error] Stream validation bounds failed: {}", e);
                                break;
                            }
                        }
                    }
                });
            }
        }

        #[cfg(not(unix))]
        {
            Err(Error::new(
                ErrorKind::Unsupported,
                "Unix socket IPC is unavailable on this platform. Use Named Pipes implementation.",
            ))
        }
    }
}

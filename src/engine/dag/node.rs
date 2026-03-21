use std::hash::{Hash, Hasher};

/// Represents the exhaustive 28 phases of the AXAR architecture 
/// as defined strictly within `Parallelengine.md`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum TaskId {
    // Stage 1: Absolute Core I/O
    FsCrawling,
    GitIgnorance,
    LockfileParsing,
    
    // Stage 2: Memory Bridges (Zig -> Rust)
    MmapInitialization,
    ZigAstInference,
    BoundaryResolution,

    // Stage 3: Rust Analytics (CPU bound)
    CyclicDebtMapping,
    SecurityVaultHash,
    HeuristicWeights,

    // Stage 4: Python AI Daemon Bridge
    VenvsDiscovery,
    TensorPickleCheck,
    TorchSocketInit,
    EmbeddingGen,

    // Stage 5: Go Telemetry Push
    PulseHeatmapInit,
    WebsocketDist,

    // Stage 6: Database State Logic
    SqlTriggerAudit,
    PragmaEnforcement,

    // Stage 7: Lua Extensibility Hooks
    MluaJailInit,
    PluginDebtScanner,
    PluginLintCrawler,
    PluginAutoFormat,

    // Stage 8: Orchestration Outputs
    DeveloperIdentityRender,
    TuiDrawLoop,
    DashboardStateSync,
    BackupDeltaCalc,
    
    // Terminator Tasks
    CacheFlush,
    IpcTeardown,
    GracefulExit,
}

#[derive(Debug, Clone, PartialEq)]
pub enum NodeState {
    Pending,
    Running,
    Completed,
    Failed(String),
}

/// A node within the global execution graph. Contains its precise
/// Rayon requirements and historical memory telemetry limits.
#[derive(Debug, Clone)]
pub struct DagNode {
    pub id: TaskId,
    pub name: String,
    pub description: String,
    pub state: NodeState,
    pub is_cpu_bound: bool, // True for Rayon block, False for Tokio block
    pub estimated_ram_mb: usize,
}

impl DagNode {
    pub fn new(id: TaskId, name: &str, description: &str, is_cpu_bound: bool, ram: usize) -> Self {
        Self {
            id,
            name: name.to_string(),
            description: description.to_string(),
            state: NodeState::Pending,
            is_cpu_bound,
            estimated_ram_mb: ram,
        }
    }
}

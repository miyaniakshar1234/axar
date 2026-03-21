use ratatui::{
    layout::Rect,
    prelude::Frame,
    widgets::{Block, Borders, Paragraph},
};
use crate::ui::theme::AxarTheme;

/// The omnipresent core application state tracking thousands of independent metrics.
/// This single struct acts as the atomic synchronization bounds across the entire
/// 28-Task DAG architecture (`Parallelengine.md`) merging signals from Python, Go, Zig.
pub struct AppState {
    /// True if the user has requested the engine to safely shutdown operations.
    pub should_quit: bool,
    /// Theme constraints strictly loaded from Visual Design.
    pub theme: AxarTheme,

    // --- Developer DNA ---
    pub developer_name: String,
    pub lines_written: u64,
    pub technical_debt_score: f64,
    pub polyglot_percentage_rust: f64,
    pub polyglot_percentage_python: f64,
    pub polyglot_percentage_go: f64,
    pub polyglot_percentage_zig: f64,
    pub polyglot_percentage_lua: f64,
    pub polyglot_percentage_sql: f64,

    // --- Subsystems ---
    pub active_tab: TabState,
    pub dag_nodes_total: usize,
    pub dag_nodes_completed: usize,
    pub dag_nodes_failed: usize,
    pub telemetry_cpu_utilization: Vec<f64>,
    pub telemetry_ram_utilization: Vec<f64>,
    pub last_ipc_message_preview: String,
    pub logs: Vec<String>,
}

#[derive(Debug, Default, Clone, Copy, PartialEq, Eq)]
pub enum TabState {
    #[default]
    DeveloperCard,
    DagMonitor,
    TelemetryHeatmap,
    LuaExtensions,
    Settings,
}

impl Default for AppState {
    fn default() -> Self {
        Self {
            should_quit: false,
            theme: AxarTheme::cinematic(),
            developer_name: "Connecting...".to_string(),
            lines_written: 0,
            technical_debt_score: 0.0,
            polyglot_percentage_rust: 0.0,
            polyglot_percentage_python: 0.0,
            polyglot_percentage_go: 0.0,
            polyglot_percentage_zig: 0.0,
            polyglot_percentage_lua: 0.0,
            polyglot_percentage_sql: 0.0,
            active_tab: TabState::default(),
            dag_nodes_total: 28,
            dag_nodes_completed: 0,
            dag_nodes_failed: 0,
            telemetry_cpu_utilization: vec![0.0; 100],
            telemetry_ram_utilization: vec![0.0; 100],
            last_ipc_message_preview: "".to_string(),
            logs: Vec::new(),
        }
    }
}

impl AppState {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn on_tick(&mut self) {
        // Here we simulate the internal clock progression that eventually hooks
        // into the async Tokio broadcast receivers pushing CPU bounds.
        self.telemetry_cpu_utilization.remove(0);
        self.telemetry_cpu_utilization.push(0.0); // Would be an actual metric

        self.telemetry_ram_utilization.remove(0);
        self.telemetry_ram_utilization.push(0.0); // Would be an actual metric
    }

    pub fn next_tab(&mut self) {
        self.active_tab = match self.active_tab {
            TabState::DeveloperCard => TabState::DagMonitor,
            TabState::DagMonitor => TabState::TelemetryHeatmap,
            TabState::TelemetryHeatmap => TabState::LuaExtensions,
            TabState::LuaExtensions => TabState::Settings,
            TabState::Settings => TabState::DeveloperCard,
        };
    }

    pub fn previous_tab(&mut self) {
        self.active_tab = match self.active_tab {
            TabState::DeveloperCard => TabState::Settings,
            TabState::DagMonitor => TabState::DeveloperCard,
            TabState::TelemetryHeatmap => TabState::DagMonitor,
            TabState::LuaExtensions => TabState::TelemetryHeatmap,
            TabState::Settings => TabState::LuaExtensions,
        };
    }

    pub fn push_log(&mut self, log: String) {
        if self.logs.len() > 1000 {
            self.logs.remove(0);
        }
        self.logs.push(log);
    }
}

pub fn draw(f: &mut Frame, area: Rect, app: &mut AppState) {
    let title = format!(
        "AXAR | tab: {:?} | dag: {}/{}",
        app.active_tab,
        app.dag_nodes_completed,
        app.dag_nodes_total
    );
    let block = Block::default().borders(Borders::ALL).title(title);
    let body = Paragraph::new("Press TAB to switch tabs, q to quit.").block(block);
    f.render_widget(body, area);
}

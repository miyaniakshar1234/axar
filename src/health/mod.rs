// ============================================================================
// AXAR Rust Health Scorer — System-wide health assessment engine
// From PRD.md: "Comprehensive health monitoring with scoring"
// the character of your code. the character of you.
// ============================================================================

use std::collections::HashMap;
use std::fmt;
use std::time::Instant;

// ============================================================================
// Health Status
// ============================================================================

#[derive(Debug, Clone, PartialEq)]
pub enum HealthStatus {
    Healthy,
    Degraded,
    Unhealthy,
    Critical,
    Unknown,
}

impl HealthStatus {
    pub fn emoji(&self) -> &str {
        match self {
            Self::Healthy => "🟢",
            Self::Degraded => "🟡",
            Self::Unhealthy => "🟠",
            Self::Critical => "🔴",
            Self::Unknown => "⚪",
        }
    }

    pub fn from_score(score: f64) -> Self {
        if score >= 90.0 { Self::Healthy }
        else if score >= 70.0 { Self::Degraded }
        else if score >= 50.0 { Self::Unhealthy }
        else if score > 0.0 { Self::Critical }
        else { Self::Unknown }
    }
}

impl fmt::Display for HealthStatus {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Healthy => write!(f, "HEALTHY"),
            Self::Degraded => write!(f, "DEGRADED"),
            Self::Unhealthy => write!(f, "UNHEALTHY"),
            Self::Critical => write!(f, "CRITICAL"),
            Self::Unknown => write!(f, "UNKNOWN"),
        }
    }
}

// ============================================================================
// Health Component
// ============================================================================

#[derive(Debug, Clone, PartialEq)]
pub enum ComponentCategory {
    Storage,
    Network,
    Compute,
    Memory,
    Security,
    Integration,
    Plugin,
    Scanner,
    Telemetry,
    Database,
}

impl fmt::Display for ComponentCategory {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Storage => write!(f, "Storage"),
            Self::Network => write!(f, "Network"),
            Self::Compute => write!(f, "Compute"),
            Self::Memory => write!(f, "Memory"),
            Self::Security => write!(f, "Security"),
            Self::Integration => write!(f, "Integration"),
            Self::Plugin => write!(f, "Plugin"),
            Self::Scanner => write!(f, "Scanner"),
            Self::Telemetry => write!(f, "Telemetry"),
            Self::Database => write!(f, "Database"),
        }
    }
}

#[derive(Debug, Clone)]
pub struct HealthCheck {
    pub name: String,
    pub category: ComponentCategory,
    pub score: f64,
    pub status: HealthStatus,
    pub message: String,
    pub details: HashMap<String, String>,
    pub last_checked: Instant,
    pub check_count: u64,
    pub consecutive_failures: u32,
    pub weight: f64,
}

impl HealthCheck {
    pub fn new(name: &str, category: ComponentCategory) -> Self {
        Self {
            name: name.to_string(),
            category,
            score: 100.0,
            status: HealthStatus::Unknown,
            message: String::new(),
            details: HashMap::new(),
            last_checked: Instant::now(),
            check_count: 0,
            consecutive_failures: 0,
            weight: 1.0,
        }
    }

    pub fn with_weight(mut self, weight: f64) -> Self {
        self.weight = weight;
        self
    }

    pub fn update(&mut self, score: f64, message: &str) {
        self.score = score.clamp(0.0, 100.0);
        self.status = HealthStatus::from_score(self.score);
        self.message = message.to_string();
        self.last_checked = Instant::now();
        self.check_count += 1;
        if self.score < 50.0 {
            self.consecutive_failures += 1;
        } else {
            self.consecutive_failures = 0;
        }
    }

    pub fn set_detail(&mut self, key: &str, value: &str) {
        self.details.insert(key.to_string(), value.to_string());
    }

    pub fn is_critical(&self) -> bool {
        self.consecutive_failures >= 3 || self.score < 20.0
    }

    pub fn age_secs(&self) -> u64 {
        self.last_checked.elapsed().as_secs()
    }
}

// ============================================================================
// Health Scorer — Aggregated health engine
// ============================================================================

pub struct HealthScorer {
    checks: Vec<HealthCheck>,
    history: Vec<HealthSnapshot>,
    max_history: usize,
    thresholds: HealthThresholds,
    alerts: Vec<HealthAlert>,
    max_alerts: usize,
}

#[derive(Debug, Clone)]
pub struct HealthThresholds {
    pub critical_score: f64,
    pub degraded_score: f64,
    pub max_consecutive_failures: u32,
    pub stale_check_secs: u64,
}

impl Default for HealthThresholds {
    fn default() -> Self {
        Self {
            critical_score: 30.0,
            degraded_score: 70.0,
            max_consecutive_failures: 5,
            stale_check_secs: 300,
        }
    }
}

#[derive(Debug, Clone)]
pub struct HealthSnapshot {
    pub overall_score: f64,
    pub status: HealthStatus,
    pub component_count: usize,
    pub critical_count: usize,
    pub timestamp: Instant,
}

#[derive(Debug, Clone)]
pub struct HealthAlert {
    pub component: String,
    pub category: ComponentCategory,
    pub severity: HealthStatus,
    pub message: String,
    pub score: f64,
    pub timestamp: Instant,
}

impl HealthScorer {
    pub fn new() -> Self {
        Self {
            checks: Vec::new(),
            history: Vec::new(),
            max_history: 100,
            thresholds: HealthThresholds::default(),
            alerts: Vec::new(),
            max_alerts: 50,
        }
    }

    pub fn with_thresholds(mut self, thresholds: HealthThresholds) -> Self {
        self.thresholds = thresholds;
        self
    }

    pub fn register(&mut self, check: HealthCheck) {
        // Don't duplicate
        if !self.checks.iter().any(|c| c.name == check.name) {
            self.checks.push(check);
        }
    }

    pub fn update(&mut self, name: &str, score: f64, message: &str) {
        let mut alert_to_add = None;
        if let Some(check) = self.checks.iter_mut().find(|c| c.name == name) {
            check.update(score, message);

            // Generate alert if critical
            if check.is_critical() {
                alert_to_add = Some(HealthAlert {
                    component: check.name.clone(),
                    category: check.category.clone(),
                    severity: check.status.clone(),
                    message: format!("{}: {}", check.name, message),
                    score,
                    timestamp: Instant::now(),
                });
            }
        }
        
        if let Some(alert) = alert_to_add {
            self.add_alert(alert);
        }
    }

    fn add_alert(&mut self, alert: HealthAlert) {
        if self.alerts.len() >= self.max_alerts {
            self.alerts.remove(0);
        }
        self.alerts.push(alert);
    }

    pub fn overall_score(&self) -> f64 {
        if self.checks.is_empty() {
            return 0.0;
        }
        let total_weight: f64 = self.checks.iter().map(|c| c.weight).sum();
        if total_weight == 0.0 {
            return 0.0;
        }
        let weighted_sum: f64 = self.checks.iter().map(|c| c.score * c.weight).sum();
        weighted_sum / total_weight
    }

    pub fn overall_status(&self) -> HealthStatus {
        HealthStatus::from_score(self.overall_score())
    }

    pub fn snapshot(&mut self) {
        let snap = HealthSnapshot {
            overall_score: self.overall_score(),
            status: self.overall_status(),
            component_count: self.checks.len(),
            critical_count: self.checks.iter().filter(|c| c.is_critical()).count(),
            timestamp: Instant::now(),
        };
        if self.history.len() >= self.max_history {
            self.history.remove(0);
        }
        self.history.push(snap);
    }

    pub fn get_check(&self, name: &str) -> Option<&HealthCheck> {
        self.checks.iter().find(|c| c.name == name)
    }

    pub fn checks_by_category(&self, cat: &ComponentCategory) -> Vec<&HealthCheck> {
        self.checks.iter().filter(|c| &c.category == cat).collect()
    }

    pub fn critical_checks(&self) -> Vec<&HealthCheck> {
        self.checks.iter().filter(|c| c.is_critical()).collect()
    }

    pub fn stale_checks(&self) -> Vec<&HealthCheck> {
        self.checks
            .iter()
            .filter(|c| c.age_secs() > self.thresholds.stale_check_secs)
            .collect()
    }

    pub fn alerts(&self) -> &[HealthAlert] {
        &self.alerts
    }

    pub fn recent_alerts(&self, n: usize) -> &[HealthAlert] {
        let start = self.alerts.len().saturating_sub(n);
        &self.alerts[start..]
    }

    pub fn trend(&self) -> Option<f64> {
        if self.history.len() < 2 {
            return None;
        }
        let recent = &self.history[self.history.len() - 1];
        let previous = &self.history[self.history.len() - 2];
        Some(recent.overall_score - previous.overall_score)
    }

    pub fn check_count(&self) -> usize {
        self.checks.len()
    }

    pub fn suggestions(&self) -> Vec<String> {
        let mut suggestions = Vec::new();
        for check in &self.checks {
            if check.score < self.thresholds.critical_score {
                suggestions.push(format!(
                    "🔴 {} is critical ({:.0}/100) — {}",
                    check.name, check.score, check.message
                ));
            } else if check.score < self.thresholds.degraded_score {
                suggestions.push(format!(
                    "🟡 {} is degraded ({:.0}/100) — {}",
                    check.name, check.score, check.message
                ));
            }
            if check.consecutive_failures >= self.thresholds.max_consecutive_failures {
                suggestions.push(format!(
                    "⚠️  {} has failed {} times consecutively",
                    check.name, check.consecutive_failures
                ));
            }
        }
        let stale = self.stale_checks();
        if !stale.is_empty() {
            suggestions.push(format!(
                "⏰ {} checks are stale (not checked in {}s+)",
                stale.len(),
                self.thresholds.stale_check_secs
            ));
        }
        suggestions
    }
}

// ============================================================================
// Report
// ============================================================================

pub fn format_health_report(scorer: &HealthScorer) -> String {
    let mut lines = Vec::new();
    lines.push("═══════════════════════════════════════════════".to_string());
    lines.push("           AXAR HEALTH SCORER REPORT".to_string());
    lines.push("═══════════════════════════════════════════════".to_string());
    lines.push(String::new());

    let status = scorer.overall_status();
    lines.push(format!(
        "  Overall:     {} {:.0}/100 {}",
        status.emoji(),
        scorer.overall_score(),
        status
    ));
    lines.push(format!("  Components:  {}", scorer.check_count()));
    lines.push(format!("  Critical:    {}", scorer.critical_checks().len()));
    if let Some(trend) = scorer.trend() {
        let arrow = if trend > 0.0 { "↑" } else if trend < 0.0 { "↓" } else { "→" };
        lines.push(format!("  Trend:       {} {:.1}", arrow, trend));
    }
    lines.push(String::new());

    // Components
    lines.push("  ── Components ────────────────────────────".to_string());
    for check in &scorer.checks {
        let bar_len = (check.score / 5.0) as usize;
        let bar = "█".repeat(bar_len);
        let pad = "░".repeat(20 - bar_len);
        lines.push(format!(
            "  {} {:<16} {}{} {:.0}",
            check.status.emoji(),
            check.name,
            bar,
            pad,
            check.score
        ));
    }
    lines.push(String::new());

    // Suggestions
    let suggestions = scorer.suggestions();
    if !suggestions.is_empty() {
        lines.push("  ── Suggestions ───────────────────────────".to_string());
        for s in &suggestions {
            lines.push(format!("  {}", s));
        }
        lines.push(String::new());
    }

    // Recent alerts
    let recent = scorer.recent_alerts(5);
    if !recent.is_empty() {
        lines.push("  ── Recent Alerts ─────────────────────────".to_string());
        for alert in recent {
            lines.push(format!(
                "  {} [{:.0}] {}: {}",
                alert.severity.emoji(),
                alert.score,
                alert.component,
                alert.message
            ));
        }
        lines.push(String::new());
    }

    lines.push("═══════════════════════════════════════════════".to_string());
    lines.join("\n")
}

// ============================================================================
// Tests
// ============================================================================

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_health_status_from_score() {
        assert_eq!(HealthStatus::from_score(95.0), HealthStatus::Healthy);
        assert_eq!(HealthStatus::from_score(75.0), HealthStatus::Degraded);
        assert_eq!(HealthStatus::from_score(55.0), HealthStatus::Unhealthy);
        assert_eq!(HealthStatus::from_score(25.0), HealthStatus::Critical);
        assert_eq!(HealthStatus::from_score(0.0), HealthStatus::Unknown);
    }

    #[test]
    fn test_health_check_update() {
        let mut check = HealthCheck::new("disk", ComponentCategory::Storage);
        check.update(85.0, "Disk usage at 15%");
        assert_eq!(check.score, 85.0);
        assert_eq!(check.status, HealthStatus::Degraded);
        assert_eq!(check.check_count, 1);
        assert_eq!(check.consecutive_failures, 0);
    }

    #[test]
    fn test_consecutive_failures() {
        let mut check = HealthCheck::new("net", ComponentCategory::Network);
        check.update(30.0, "fail 1");
        check.update(20.0, "fail 2");
        check.update(10.0, "fail 3");
        assert_eq!(check.consecutive_failures, 3);
        assert!(check.is_critical());

        check.update(80.0, "recovered");
        assert_eq!(check.consecutive_failures, 0);
    }

    #[test]
    fn test_scorer_overall() {
        let mut scorer = HealthScorer::new();
        let mut c1 = HealthCheck::new("a", ComponentCategory::Compute).with_weight(2.0);
        c1.update(80.0, "ok");
        let mut c2 = HealthCheck::new("b", ComponentCategory::Memory).with_weight(1.0);
        c2.update(60.0, "low");
        scorer.register(c1);
        scorer.register(c2);

        // Weighted: (80*2 + 60*1) / 3 = 73.33
        let score = scorer.overall_score();
        assert!((score - 73.33).abs() < 0.1);
    }

    #[test]
    fn test_scorer_snapshot_trend() {
        let mut scorer = HealthScorer::new();
        let mut c = HealthCheck::new("x", ComponentCategory::Scanner);
        c.update(50.0, "low");
        scorer.register(c);
        scorer.snapshot();

        scorer.update("x", 80.0, "improved");
        scorer.snapshot();

        let trend = scorer.trend().unwrap();
        assert!(trend > 0.0);
    }

    #[test]
    fn test_scorer_alerts() {
        let mut scorer = HealthScorer::new();
        let c = HealthCheck::new("db", ComponentCategory::Database);
        scorer.register(c);

        scorer.update("db", 15.0, "connection lost");
        scorer.update("db", 10.0, "still down");
        scorer.update("db", 5.0, "critical");

        assert!(!scorer.alerts().is_empty());
    }

    #[test]
    fn test_scorer_suggestions() {
        let mut scorer = HealthScorer::new();
        let mut c = HealthCheck::new("sec", ComponentCategory::Security);
        c.update(25.0, "vulnerabilities found");
        scorer.register(c);

        let suggestions = scorer.suggestions();
        assert!(!suggestions.is_empty());
        assert!(suggestions[0].contains("critical"));
    }

    #[test]
    fn test_health_report() {
        let mut scorer = HealthScorer::new();
        let mut c = HealthCheck::new("test", ComponentCategory::Integration);
        c.update(90.0, "all good");
        scorer.register(c);

        let report = format_health_report(&scorer);
        assert!(report.contains("HEALTH SCORER"));
        assert!(report.contains("test"));
    }

    #[test]
    fn test_checks_by_category() {
        let mut scorer = HealthScorer::new();
        let mut c1 = HealthCheck::new("disk1", ComponentCategory::Storage);
        c1.update(80.0, "ok");
        let mut c2 = HealthCheck::new("disk2", ComponentCategory::Storage);
        c2.update(60.0, "half");
        let mut c3 = HealthCheck::new("cpu", ComponentCategory::Compute);
        c3.update(95.0, "great");
        scorer.register(c1);
        scorer.register(c2);
        scorer.register(c3);

        let storage = scorer.checks_by_category(&ComponentCategory::Storage);
        assert_eq!(storage.len(), 2);
    }
}

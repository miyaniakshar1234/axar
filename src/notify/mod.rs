// ============================================================================
// AXAR Rust Notification System — Event dispatch and notification formatting
// From PRD.md: "Notification system for scan results, backup status, alerts"
// the character of your code. the character of you.
// ============================================================================

use std::collections::HashMap;
use std::fmt;
use std::sync::{Arc, Mutex, RwLock};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

// ============================================================================
// Notification Level
// ============================================================================

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum NotificationLevel {
    Trace,
    Debug,
    Info,
    Success,
    Warning,
    Error,
    Critical,
}

impl NotificationLevel {
    pub fn emoji(&self) -> &str {
        match self {
            NotificationLevel::Trace => "🔍",
            NotificationLevel::Debug => "🐛",
            NotificationLevel::Info => "ℹ️",
            NotificationLevel::Success => "✅",
            NotificationLevel::Warning => "⚠️",
            NotificationLevel::Error => "❌",
            NotificationLevel::Critical => "🔥",
        }
    }

    pub fn color_code(&self) -> &str {
        match self {
            NotificationLevel::Trace => "#7D8590",
            NotificationLevel::Debug => "#7D8590",
            NotificationLevel::Info => "#58A6FF",
            NotificationLevel::Success => "#3FB950",
            NotificationLevel::Warning => "#D29922",
            NotificationLevel::Error => "#F85149",
            NotificationLevel::Critical => "#DA3633",
        }
    }

    pub fn severity(&self) -> u8 {
        match self {
            NotificationLevel::Trace => 0,
            NotificationLevel::Debug => 1,
            NotificationLevel::Info => 2,
            NotificationLevel::Success => 3,
            NotificationLevel::Warning => 4,
            NotificationLevel::Error => 5,
            NotificationLevel::Critical => 6,
        }
    }

    pub fn from_str(s: &str) -> Option<Self> {
        match s.to_lowercase().as_str() {
            "trace" => Some(NotificationLevel::Trace),
            "debug" => Some(NotificationLevel::Debug),
            "info" => Some(NotificationLevel::Info),
            "success" => Some(NotificationLevel::Success),
            "warning" | "warn" => Some(NotificationLevel::Warning),
            "error" | "err" => Some(NotificationLevel::Error),
            "critical" | "crit" | "fatal" => Some(NotificationLevel::Critical),
            _ => None,
        }
    }
}

impl fmt::Display for NotificationLevel {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            NotificationLevel::Trace => write!(f, "TRACE"),
            NotificationLevel::Debug => write!(f, "DEBUG"),
            NotificationLevel::Info => write!(f, "INFO"),
            NotificationLevel::Success => write!(f, "SUCCESS"),
            NotificationLevel::Warning => write!(f, "WARNING"),
            NotificationLevel::Error => write!(f, "ERROR"),
            NotificationLevel::Critical => write!(f, "CRITICAL"),
        }
    }
}

// ============================================================================
// Notification Category
// ============================================================================

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum NotificationCategory {
    Scan,
    Backup,
    Health,
    Security,
    Space,
    Runtime,
    Config,
    System,
    Plugin,
    Performance,
}

impl fmt::Display for NotificationCategory {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            NotificationCategory::Scan => write!(f, "scan"),
            NotificationCategory::Backup => write!(f, "backup"),
            NotificationCategory::Health => write!(f, "health"),
            NotificationCategory::Security => write!(f, "security"),
            NotificationCategory::Space => write!(f, "space"),
            NotificationCategory::Runtime => write!(f, "runtime"),
            NotificationCategory::Config => write!(f, "config"),
            NotificationCategory::System => write!(f, "system"),
            NotificationCategory::Plugin => write!(f, "plugin"),
            NotificationCategory::Performance => write!(f, "performance"),
        }
    }
}

// ============================================================================
// Notification
// ============================================================================

#[derive(Debug, Clone)]
pub struct Notification {
    pub id: u64,
    pub level: NotificationLevel,
    pub category: NotificationCategory,
    pub title: String,
    pub message: String,
    pub details: HashMap<String, String>,
    pub timestamp: u64,
    pub read: bool,
    pub dismissed: bool,
    pub source: String,
    pub actions: Vec<NotificationAction>,
}

#[derive(Debug, Clone)]
pub struct NotificationAction {
    pub label: String,
    pub action_type: ActionType,
    pub payload: String,
}

#[derive(Debug, Clone, PartialEq)]
pub enum ActionType {
    OpenFile,
    RunCommand,
    NavigateTo,
    Dismiss,
    Retry,
    Custom,
}

impl Notification {
    pub fn new(level: NotificationLevel, category: NotificationCategory, title: &str, message: &str) -> Self {
        static COUNTER: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(1);
        Notification {
            id: COUNTER.fetch_add(1, std::sync::atomic::Ordering::Relaxed),
            level,
            category,
            title: title.to_string(),
            message: message.to_string(),
            details: HashMap::new(),
            timestamp: SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .map(|d| d.as_secs())
                .unwrap_or(0),
            read: false,
            dismissed: false,
            source: String::new(),
            actions: Vec::new(),
        }
    }

    pub fn with_detail(mut self, key: &str, value: &str) -> Self {
        self.details.insert(key.to_string(), value.to_string());
        self
    }

    pub fn with_source(mut self, source: &str) -> Self {
        self.source = source.to_string();
        self
    }

    pub fn with_action(mut self, label: &str, action_type: ActionType, payload: &str) -> Self {
        self.actions.push(NotificationAction {
            label: label.to_string(),
            action_type,
            payload: payload.to_string(),
        });
        self
    }

    pub fn format_terminal(&self) -> String {
        let level_str = format!("[{}]", self.level);
        let time_str = format_timestamp(self.timestamp);
        format!(
            "{} {} {} — {} {}",
            self.level.emoji(),
            level_str,
            time_str,
            self.title,
            self.message,
        )
    }

    pub fn format_json(&self) -> String {
        let mut details_json = String::from("{");
        for (i, (k, v)) in self.details.iter().enumerate() {
            if i > 0 {
                details_json.push_str(", ");
            }
            details_json.push_str(&format!("\"{}\": \"{}\"", k, v));
        }
        details_json.push('}');

        format!(
            r#"{{"id": {}, "level": "{}", "category": "{}", "title": "{}", "message": "{}", "details": {}, "timestamp": {}}}"#,
            self.id, self.level, self.category, self.title, self.message, details_json, self.timestamp,
        )
    }

    pub fn age_seconds(&self) -> u64 {
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_secs())
            .unwrap_or(0);
        now.saturating_sub(self.timestamp)
    }
}

fn format_timestamp(ts: u64) -> String {
    let secs = ts % 60;
    let mins = (ts / 60) % 60;
    let hours = (ts / 3600) % 24;
    format!("{:02}:{:02}:{:02}", hours, mins, secs)
}

// ============================================================================
// Notification Store — Thread-safe storage and retrieval
// ============================================================================

pub struct NotificationStore {
    notifications: RwLock<Vec<Notification>>,
    max_size: usize,
    unread_count: Arc<Mutex<usize>>,
}

impl NotificationStore {
    pub fn new(max_size: usize) -> Self {
        NotificationStore {
            notifications: RwLock::new(Vec::new()),
            max_size,
            unread_count: Arc::new(Mutex::new(0)),
        }
    }

    pub fn add(&self, notification: Notification) -> u64 {
        let id = notification.id;
        let mut notifs = self.notifications.write().unwrap();
        notifs.push(notification);

        // Trim oldest if exceeding max
        while notifs.len() > self.max_size {
            notifs.remove(0);
        }

        let mut count = self.unread_count.lock().unwrap();
        *count += 1;

        id
    }

    pub fn get(&self, id: u64) -> Option<Notification> {
        self.notifications
            .read()
            .unwrap()
            .iter()
            .find(|n| n.id == id)
            .cloned()
    }

    pub fn all(&self) -> Vec<Notification> {
        self.notifications.read().unwrap().clone()
    }

    pub fn by_level(&self, level: NotificationLevel) -> Vec<Notification> {
        self.notifications
            .read()
            .unwrap()
            .iter()
            .filter(|n| n.level == level)
            .cloned()
            .collect()
    }

    pub fn by_category(&self, category: NotificationCategory) -> Vec<Notification> {
        self.notifications
            .read()
            .unwrap()
            .iter()
            .filter(|n| n.category == category)
            .cloned()
            .collect()
    }

    pub fn unread(&self) -> Vec<Notification> {
        self.notifications
            .read()
            .unwrap()
            .iter()
            .filter(|n| !n.read && !n.dismissed)
            .cloned()
            .collect()
    }

    pub fn mark_read(&self, id: u64) -> bool {
        let mut notifs = self.notifications.write().unwrap();
        if let Some(n) = notifs.iter_mut().find(|n| n.id == id) {
            if !n.read {
                n.read = true;
                let mut count = self.unread_count.lock().unwrap();
                *count = count.saturating_sub(1);
            }
            return true;
        }
        false
    }

    pub fn dismiss(&self, id: u64) -> bool {
        let mut notifs = self.notifications.write().unwrap();
        if let Some(n) = notifs.iter_mut().find(|n| n.id == id) {
            n.dismissed = true;
            if !n.read {
                n.read = true;
                let mut count = self.unread_count.lock().unwrap();
                *count = count.saturating_sub(1);
            }
            return true;
        }
        false
    }

    pub fn mark_all_read(&self) {
        let mut notifs = self.notifications.write().unwrap();
        for n in notifs.iter_mut() {
            n.read = true;
        }
        let mut count = self.unread_count.lock().unwrap();
        *count = 0;
    }

    pub fn clear(&self) {
        self.notifications.write().unwrap().clear();
        let mut count = self.unread_count.lock().unwrap();
        *count = 0;
    }

    pub fn count(&self) -> usize {
        self.notifications.read().unwrap().len()
    }

    pub fn unread_count(&self) -> usize {
        *self.unread_count.lock().unwrap()
    }

    pub fn recent(&self, limit: usize) -> Vec<Notification> {
        let notifs = self.notifications.read().unwrap();
        let start = notifs.len().saturating_sub(limit);
        notifs[start..].to_vec()
    }

    pub fn search(&self, query: &str) -> Vec<Notification> {
        let q = query.to_lowercase();
        self.notifications
            .read()
            .unwrap()
            .iter()
            .filter(|n| {
                n.title.to_lowercase().contains(&q) || n.message.to_lowercase().contains(&q)
            })
            .cloned()
            .collect()
    }

    pub fn stats(&self) -> NotificationStats {
        let notifs = self.notifications.read().unwrap();
        let mut stats = NotificationStats::default();
        stats.total = notifs.len();

        for n in notifs.iter() {
            if !n.read {
                stats.unread += 1;
            }
            if n.dismissed {
                stats.dismissed += 1;
            }
            match n.level {
                NotificationLevel::Critical => stats.critical += 1,
                NotificationLevel::Error => stats.errors += 1,
                NotificationLevel::Warning => stats.warnings += 1,
                _ => {}
            }
            *stats.by_category.entry(n.category).or_insert(0) += 1;
        }
        stats
    }
}

#[derive(Debug, Default)]
pub struct NotificationStats {
    pub total: usize,
    pub unread: usize,
    pub dismissed: usize,
    pub critical: usize,
    pub errors: usize,
    pub warnings: usize,
    pub by_category: HashMap<NotificationCategory, usize>,
}

// ============================================================================
// Notification Builder — Fluent API
// ============================================================================

pub struct NotificationBuilder {
    level: NotificationLevel,
    category: NotificationCategory,
    title: String,
    message: String,
    details: HashMap<String, String>,
    source: String,
    actions: Vec<NotificationAction>,
}

impl NotificationBuilder {
    pub fn new() -> Self {
        NotificationBuilder {
            level: NotificationLevel::Info,
            category: NotificationCategory::System,
            title: String::new(),
            message: String::new(),
            details: HashMap::new(),
            source: String::new(),
            actions: Vec::new(),
        }
    }

    pub fn level(mut self, level: NotificationLevel) -> Self { self.level = level; self }
    pub fn category(mut self, cat: NotificationCategory) -> Self { self.category = cat; self }
    pub fn title(mut self, title: &str) -> Self { self.title = title.to_string(); self }
    pub fn message(mut self, msg: &str) -> Self { self.message = msg.to_string(); self }
    pub fn source(mut self, src: &str) -> Self { self.source = src.to_string(); self }

    pub fn detail(mut self, key: &str, value: &str) -> Self {
        self.details.insert(key.to_string(), value.to_string());
        self
    }

    pub fn action(mut self, label: &str, action_type: ActionType, payload: &str) -> Self {
        self.actions.push(NotificationAction {
            label: label.to_string(),
            action_type,
            payload: payload.to_string(),
        });
        self
    }

    pub fn build(self) -> Notification {
        let mut n = Notification::new(self.level, self.category, &self.title, &self.message);
        n.details = self.details;
        n.source = self.source;
        n.actions = self.actions;
        n
    }
}

// ============================================================================
// Convenience Functions
// ============================================================================

pub fn scan_complete(projects_found: usize, duration: Duration) -> Notification {
    Notification::new(
        NotificationLevel::Success,
        NotificationCategory::Scan,
        "Scan Complete",
        &format!("Found {} projects in {:.1}s", projects_found, duration.as_secs_f64()),
    )
    .with_detail("projects", &projects_found.to_string())
    .with_detail("duration_ms", &duration.as_millis().to_string())
}

pub fn backup_complete(files: usize, bytes: u64) -> Notification {
    Notification::new(
        NotificationLevel::Success,
        NotificationCategory::Backup,
        "Backup Complete",
        &format!("Backed up {} files ({})", files, format_size(bytes)),
    )
    .with_detail("files", &files.to_string())
    .with_detail("bytes", &bytes.to_string())
}

pub fn health_alert(score: f64, component: &str) -> Notification {
    let level = if score < 30.0 {
        NotificationLevel::Critical
    } else if score < 50.0 {
        NotificationLevel::Error
    } else if score < 70.0 {
        NotificationLevel::Warning
    } else {
        NotificationLevel::Info
    };

    Notification::new(
        level,
        NotificationCategory::Health,
        "Health Alert",
        &format!("{} health score: {:.1}/100", component, score),
    )
    .with_detail("score", &format!("{:.1}", score))
    .with_detail("component", component)
}

pub fn security_alert(finding: &str, severity: &str) -> Notification {
    Notification::new(
        NotificationLevel::Critical,
        NotificationCategory::Security,
        "Security Finding",
        finding,
    )
    .with_detail("severity", severity)
}

pub fn space_reclaimed(bytes: u64, items: usize) -> Notification {
    Notification::new(
        NotificationLevel::Success,
        NotificationCategory::Space,
        "Space Reclaimed",
        &format!("{} freed from {} items", format_size(bytes), items),
    )
    .with_detail("bytes_freed", &bytes.to_string())
    .with_detail("items", &items.to_string())
}

fn format_size(bytes: u64) -> String {
    const KB: u64 = 1024;
    const MB: u64 = KB * 1024;
    const GB: u64 = MB * 1024;
    if bytes >= GB {
        format!("{:.1} GB", bytes as f64 / GB as f64)
    } else if bytes >= MB {
        format!("{:.1} MB", bytes as f64 / MB as f64)
    } else if bytes >= KB {
        format!("{:.1} KB", bytes as f64 / KB as f64)
    } else {
        format!("{} B", bytes)
    }
}

// ============================================================================
// Tests
// ============================================================================

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_notification_level() {
        assert_eq!(NotificationLevel::Info.to_string(), "INFO");
        assert_eq!(NotificationLevel::Critical.severity(), 6);
        assert!(NotificationLevel::Critical > NotificationLevel::Info);
        assert_eq!(NotificationLevel::from_str("warn"), Some(NotificationLevel::Warning));
        assert_eq!(NotificationLevel::from_str("unknown"), None);
    }

    #[test]
    fn test_notification_creation() {
        let n = Notification::new(
            NotificationLevel::Info,
            NotificationCategory::Scan,
            "Test",
            "Test message",
        );
        assert_eq!(n.level, NotificationLevel::Info);
        assert_eq!(n.title, "Test");
        assert!(!n.read);
        assert!(!n.dismissed);
    }

    #[test]
    fn test_notification_builder() {
        let n = NotificationBuilder::new()
            .level(NotificationLevel::Warning)
            .category(NotificationCategory::Backup)
            .title("Backup Warning")
            .message("Backup is overdue")
            .source("backup_engine")
            .detail("last_backup", "3 days ago")
            .action("Run Now", ActionType::RunCommand, "backup run")
            .build();

        assert_eq!(n.level, NotificationLevel::Warning);
        assert_eq!(n.category, NotificationCategory::Backup);
        assert_eq!(n.details.get("last_backup").unwrap(), "3 days ago");
        assert_eq!(n.actions.len(), 1);
    }

    #[test]
    fn test_notification_store() {
        let store = NotificationStore::new(100);

        let n1 = Notification::new(NotificationLevel::Info, NotificationCategory::Scan, "T1", "M1");
        let n2 = Notification::new(NotificationLevel::Error, NotificationCategory::Security, "T2", "M2");

        let id1 = store.add(n1);
        let id2 = store.add(n2);

        assert_eq!(store.count(), 2);
        assert_eq!(store.unread_count(), 2);

        store.mark_read(id1);
        assert_eq!(store.unread_count(), 1);

        store.dismiss(id2);
        assert_eq!(store.unread_count(), 0);
    }

    #[test]
    fn test_notification_filtering() {
        let store = NotificationStore::new(100);

        store.add(Notification::new(NotificationLevel::Info, NotificationCategory::Scan, "Scan 1", ""));
        store.add(Notification::new(NotificationLevel::Error, NotificationCategory::Security, "Sec 1", ""));
        store.add(Notification::new(NotificationLevel::Info, NotificationCategory::Scan, "Scan 2", ""));

        assert_eq!(store.by_level(NotificationLevel::Info).len(), 2);
        assert_eq!(store.by_level(NotificationLevel::Error).len(), 1);
        assert_eq!(store.by_category(NotificationCategory::Scan).len(), 2);
    }

    #[test]
    fn test_convenience_functions() {
        let scan = scan_complete(42, Duration::from_secs(5));
        assert_eq!(scan.level, NotificationLevel::Success);
        assert!(scan.message.contains("42"));

        let backup = backup_complete(100, 1024 * 1024);
        assert_eq!(backup.category, NotificationCategory::Backup);

        let health = health_alert(25.0, "backup");
        assert_eq!(health.level, NotificationLevel::Critical);

        let health_warn = health_alert(60.0, "disk");
        assert_eq!(health_warn.level, NotificationLevel::Warning);
    }

    #[test]
    fn test_notification_search() {
        let store = NotificationStore::new(100);
        store.add(Notification::new(NotificationLevel::Info, NotificationCategory::Scan, "Full Scan", "Complete scan"));
        store.add(Notification::new(NotificationLevel::Info, NotificationCategory::Backup, "Backup Done", "All files"));

        let results = store.search("scan");
        assert_eq!(results.len(), 1);

        let results2 = store.search("files");
        assert_eq!(results2.len(), 1);
    }

    #[test]
    fn test_notification_stats() {
        let store = NotificationStore::new(100);
        store.add(Notification::new(NotificationLevel::Critical, NotificationCategory::Security, "T", ""));
        store.add(Notification::new(NotificationLevel::Warning, NotificationCategory::Health, "T", ""));
        store.add(Notification::new(NotificationLevel::Error, NotificationCategory::System, "T", ""));

        let stats = store.stats();
        assert_eq!(stats.total, 3);
        assert_eq!(stats.critical, 1);
        assert_eq!(stats.errors, 1);
        assert_eq!(stats.warnings, 1);
    }

    #[test]
    fn test_format_size() {
        assert_eq!(format_size(500), "500 B");
        assert_eq!(format_size(1500), "1.5 KB");
        assert_eq!(format_size(1500000), "1.4 MB");
    }

    #[test]
    fn test_mark_all_read() {
        let store = NotificationStore::new(100);
        for _ in 0..5 {
            store.add(Notification::new(NotificationLevel::Info, NotificationCategory::System, "T", ""));
        }
        assert_eq!(store.unread_count(), 5);
        store.mark_all_read();
        assert_eq!(store.unread_count(), 0);
    }
}

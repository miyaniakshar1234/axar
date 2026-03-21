// ============================================================================
// AXAR Rust Config — Layered configuration management
// From PRD.md: "Configuration system with env overrides and validation"
// the character of your code. the character of you.
// ============================================================================

use std::collections::HashMap;
use std::fmt;
use std::path::PathBuf;

// ============================================================================
// Config Value Types
// ============================================================================

#[derive(Debug, Clone, PartialEq)]
pub enum ConfigValue {
    String(String),
    Integer(i64),
    Float(f64),
    Boolean(bool),
    Array(Vec<ConfigValue>),
    Table(HashMap<String, ConfigValue>),
    Null,
}

impl ConfigValue {
    pub fn as_str(&self) -> Option<&str> {
        match self { ConfigValue::String(s) => Some(s), _ => None }
    }
    pub fn as_int(&self) -> Option<i64> {
        match self { ConfigValue::Integer(i) => Some(*i), _ => None }
    }
    pub fn as_float(&self) -> Option<f64> {
        match self {
            ConfigValue::Float(f) => Some(*f),
            ConfigValue::Integer(i) => Some(*i as f64),
            _ => None,
        }
    }
    pub fn as_bool(&self) -> Option<bool> {
        match self { ConfigValue::Boolean(b) => Some(*b), _ => None }
    }
    pub fn as_array(&self) -> Option<&Vec<ConfigValue>> {
        match self { ConfigValue::Array(a) => Some(a), _ => None }
    }
    pub fn as_table(&self) -> Option<&HashMap<String, ConfigValue>> {
        match self { ConfigValue::Table(t) => Some(t), _ => None }
    }
    pub fn is_null(&self) -> bool { matches!(self, ConfigValue::Null) }
    pub fn type_name(&self) -> &str {
        match self {
            ConfigValue::String(_) => "string",
            ConfigValue::Integer(_) => "integer",
            ConfigValue::Float(_) => "float",
            ConfigValue::Boolean(_) => "boolean",
            ConfigValue::Array(_) => "array",
            ConfigValue::Table(_) => "table",
            ConfigValue::Null => "null",
        }
    }
}

impl fmt::Display for ConfigValue {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            ConfigValue::String(s) => write!(f, "{}", s),
            ConfigValue::Integer(i) => write!(f, "{}", i),
            ConfigValue::Float(fl) => write!(f, "{}", fl),
            ConfigValue::Boolean(b) => write!(f, "{}", b),
            ConfigValue::Array(a) => write!(f, "[{} items]", a.len()),
            ConfigValue::Table(t) => write!(f, "{{{}  keys}}", t.len()),
            ConfigValue::Null => write!(f, "null"),
        }
    }
}

// ============================================================================
// Config Layer Priority
// ============================================================================

#[derive(Debug, Clone, Copy, PartialEq, PartialOrd, Ord, Eq, Hash)]
pub enum ConfigLayer {
    Default = 0,
    File = 1,
    Environment = 2,
    CommandLine = 3,
    Override = 4,
}

impl fmt::Display for ConfigLayer {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            ConfigLayer::Default => write!(f, "default"),
            ConfigLayer::File => write!(f, "file"),
            ConfigLayer::Environment => write!(f, "environment"),
            ConfigLayer::CommandLine => write!(f, "cmdline"),
            ConfigLayer::Override => write!(f, "override"),
        }
    }
}

// ============================================================================
// Config Entry — Single configuration value with metadata
// ============================================================================

#[derive(Debug, Clone)]
pub struct ConfigEntry {
    pub key: String,
    pub value: ConfigValue,
    pub layer: ConfigLayer,
    pub description: String,
    pub required: bool,
    pub secret: bool,
    pub deprecated: bool,
    pub deprecation_msg: String,
    pub env_var: Option<String>,
    pub default_value: Option<ConfigValue>,
    pub validator: Option<String>,
}

impl ConfigEntry {
    pub fn new(key: &str, value: ConfigValue) -> Self {
        ConfigEntry {
            key: key.to_string(),
            value,
            layer: ConfigLayer::Default,
            description: String::new(),
            required: false,
            secret: false,
            deprecated: false,
            deprecation_msg: String::new(),
            env_var: None,
            default_value: None,
            validator: None,
        }
    }

    pub fn with_description(mut self, desc: &str) -> Self {
        self.description = desc.to_string();
        self
    }
    pub fn with_layer(mut self, layer: ConfigLayer) -> Self {
        self.layer = layer;
        self
    }
    pub fn with_env(mut self, var: &str) -> Self {
        self.env_var = Some(var.to_string());
        self
    }
    pub fn required(mut self) -> Self {
        self.required = true;
        self
    }
    pub fn secret(mut self) -> Self {
        self.secret = true;
        self
    }
    pub fn deprecated(mut self, msg: &str) -> Self {
        self.deprecated = true;
        self.deprecation_msg = msg.to_string();
        self
    }

    pub fn display_value(&self) -> String {
        if self.secret {
            return "***REDACTED***".to_string();
        }
        format!("{}", self.value)
    }
}

// ============================================================================
// Config Schema — Validation rules
// ============================================================================

#[derive(Debug, Clone)]
pub struct SchemaRule {
    pub key: String,
    pub expected_type: String,
    pub required: bool,
    pub min_value: Option<f64>,
    pub max_value: Option<f64>,
    pub allowed_values: Vec<String>,
    pub pattern: Option<String>,
    pub description: String,
}

impl SchemaRule {
    pub fn new(key: &str, expected_type: &str) -> Self {
        SchemaRule {
            key: key.to_string(),
            expected_type: expected_type.to_string(),
            required: false,
            min_value: None,
            max_value: None,
            allowed_values: Vec::new(),
            pattern: None,
            description: String::new(),
        }
    }

    pub fn required(mut self) -> Self { self.required = true; self }
    pub fn min(mut self, v: f64) -> Self { self.min_value = Some(v); self }
    pub fn max(mut self, v: f64) -> Self { self.max_value = Some(v); self }
    pub fn allowed(mut self, values: Vec<&str>) -> Self {
        self.allowed_values = values.into_iter().map(String::from).collect();
        self
    }
    pub fn description(mut self, desc: &str) -> Self {
        self.description = desc.to_string();
        self
    }

    pub fn validate(&self, value: &ConfigValue) -> Result<(), String> {
        // Type check
        if value.type_name() != self.expected_type {
            return Err(format!("{}: expected {}, got {}", self.key, self.expected_type, value.type_name()));
        }
        // Range check
        if let Some(min) = self.min_value {
            if let Some(v) = value.as_float() {
                if v < min { return Err(format!("{}: value {} below min {}", self.key, v, min)); }
            }
        }
        if let Some(max) = self.max_value {
            if let Some(v) = value.as_float() {
                if v > max { return Err(format!("{}: value {} above max {}", self.key, v, max)); }
            }
        }
        // Allowed values
        if !self.allowed_values.is_empty() {
            let val_str = format!("{}", value);
            if !self.allowed_values.contains(&val_str) {
                return Err(format!("{}: '{}' not in allowed values", self.key, val_str));
            }
        }
        Ok(())
    }
}

// ============================================================================
// Config Store — Central configuration management
// ============================================================================

pub struct ConfigStore {
    entries: HashMap<String, ConfigEntry>,
    schema: Vec<SchemaRule>,
    layers: HashMap<ConfigLayer, HashMap<String, ConfigValue>>,
    history: Vec<ConfigChange>,
    watchers: Vec<Box<dyn Fn(&str, &ConfigValue, &ConfigValue)>>,
    frozen: bool,
}

#[derive(Debug, Clone)]
pub struct ConfigChange {
    pub key: String,
    pub old_value: ConfigValue,
    pub new_value: ConfigValue,
    pub layer: ConfigLayer,
}

impl ConfigStore {
    pub fn new() -> Self {
        ConfigStore {
            entries: HashMap::new(),
            schema: Vec::new(),
            layers: HashMap::new(),
            history: Vec::new(),
            watchers: Vec::new(),
            frozen: false,
        }
    }

    pub fn set(&mut self, key: &str, value: ConfigValue, layer: ConfigLayer) -> Result<(), String> {
        if self.frozen {
            return Err("Config store is frozen".to_string());
        }

        let old = self.get(key).cloned().unwrap_or(ConfigValue::Null);
        let entry = ConfigEntry::new(key, value.clone()).with_layer(layer);
        self.entries.insert(key.to_string(), entry);

        self.layers.entry(layer).or_default()
            .insert(key.to_string(), value.clone());

        self.history.push(ConfigChange {
            key: key.to_string(),
            old_value: old,
            new_value: value,
            layer,
        });

        Ok(())
    }

    pub fn get(&self, key: &str) -> Option<&ConfigValue> {
        // Check layers in priority order (highest first)
        for layer in [ConfigLayer::Override, ConfigLayer::CommandLine,
                     ConfigLayer::Environment, ConfigLayer::File, ConfigLayer::Default] {
            if let Some(values) = self.layers.get(&layer) {
                if let Some(value) = values.get(key) {
                    return Some(value);
                }
            }
        }
        None
    }

    pub fn get_str(&self, key: &str) -> Option<&str> {
        self.get(key).and_then(|v| v.as_str())
    }

    pub fn get_int(&self, key: &str) -> Option<i64> {
        self.get(key).and_then(|v| v.as_int())
    }

    pub fn get_float(&self, key: &str) -> Option<f64> {
        self.get(key).and_then(|v| v.as_float())
    }

    pub fn get_bool(&self, key: &str) -> Option<bool> {
        self.get(key).and_then(|v| v.as_bool())
    }

    pub fn get_or_default(&self, key: &str, default: ConfigValue) -> ConfigValue {
        self.get(key).cloned().unwrap_or(default)
    }

    pub fn has(&self, key: &str) -> bool {
        self.get(key).is_some()
    }

    pub fn remove(&mut self, key: &str) -> bool {
        if self.frozen { return false; }
        let mut removed = false;
        for values in self.layers.values_mut() {
            if values.remove(key).is_some() {
                removed = true;
            }
        }
        self.entries.remove(key);
        removed
    }

    pub fn keys(&self) -> Vec<String> {
        let mut keys: Vec<String> = self.entries.keys().cloned().collect();
        keys.sort();
        keys
    }

    pub fn freeze(&mut self) { self.frozen = true; }
    pub fn unfreeze(&mut self) { self.frozen = false; }
    pub fn is_frozen(&self) -> bool { self.frozen }

    pub fn add_schema(&mut self, rule: SchemaRule) {
        self.schema.push(rule);
    }

    pub fn validate(&self) -> Vec<String> {
        let mut errors = Vec::new();
        for rule in &self.schema {
            match self.get(&rule.key) {
                Some(value) => {
                    if let Err(e) = rule.validate(value) {
                        errors.push(e);
                    }
                }
                None => {
                    if rule.required {
                        errors.push(format!("{}: required but missing", rule.key));
                    }
                }
            }
        }
        errors
    }

    pub fn merge(&mut self, other: &HashMap<String, ConfigValue>, layer: ConfigLayer) {
        for (key, value) in other {
            let _ = self.set(key, value.clone(), layer);
        }
    }

    pub fn load_env_overrides(&mut self) {
        for entry in self.entries.values().cloned().collect::<Vec<_>>() {
            if let Some(env_var) = &entry.env_var {
                if let Ok(val) = std::env::var(env_var) {
                    let config_val = ConfigValue::String(val);
                    let _ = self.set(&entry.key, config_val, ConfigLayer::Environment);
                }
            }
        }
    }

    pub fn stats(&self) -> ConfigStats {
        let mut by_layer: HashMap<String, usize> = HashMap::new();
        for (layer, values) in &self.layers {
            by_layer.insert(format!("{}", layer), values.len());
        }

        let required = self.schema.iter().filter(|r| r.required).count();
        let deprecated = self.entries.values().filter(|e| e.deprecated).count();
        let secrets = self.entries.values().filter(|e| e.secret).count();

        ConfigStats {
            total_keys: self.entries.len(),
            by_layer,
            schema_rules: self.schema.len(),
            required_keys: required,
            deprecated_keys: deprecated,
            secret_keys: secrets,
            validation_errors: self.validate().len(),
            history_entries: self.history.len(),
            frozen: self.frozen,
        }
    }

    /// Watch a file for changes and trigger an event when modified
    pub fn watch_file<P: AsRef<std::path::Path>>(&self, path: P) -> std::thread::JoinHandle<()> {
        let path = path.as_ref().to_path_buf();
        std::thread::spawn(move || {
            let mut last_modified = std::fs::metadata(&path)
                .and_then(|m| m.modified())
                .unwrap_or_else(|_| std::time::SystemTime::now());

            loop {
                std::thread::sleep(std::time::Duration::from_secs(1));
                if let Ok(metadata) = std::fs::metadata(&path) {
                    if let Ok(modified) = metadata.modified() {
                        if modified > last_modified {
                            last_modified = modified;
                            // Trigger: Notify config hot reload event (abstracted via watcher pattern)
                            println!("[AXAR] Config file changed: {:?} - Scheduling reload.", path);
                        }
                    }
                }
            }
        })
    }
}

impl Default for ConfigStore {
    fn default() -> Self { Self::new() }
}

#[derive(Debug)]
pub struct ConfigStats {
    pub total_keys: usize,
    pub by_layer: HashMap<String, usize>,
    pub schema_rules: usize,
    pub required_keys: usize,
    pub deprecated_keys: usize,
    pub secret_keys: usize,
    pub validation_errors: usize,
    pub history_entries: usize,
    pub frozen: bool,
}

// ============================================================================
// Report Formatting
// ============================================================================

pub fn format_config_report(store: &ConfigStore) -> String {
    let stats = store.stats();
    let mut lines = Vec::new();
    lines.push("═".repeat(50));
    lines.push("        AXAR CONFIG REPORT".to_string());
    lines.push("═".repeat(50));
    lines.push(String::new());
    lines.push(format!("  Total Keys:    {}", stats.total_keys));
    lines.push(format!("  Schema Rules:  {}", stats.schema_rules));
    lines.push(format!("  Required:      {}", stats.required_keys));
    lines.push(format!("  Deprecated:    {}", stats.deprecated_keys));
    lines.push(format!("  Secrets:       {}", stats.secret_keys));
    lines.push(format!("  Errors:        {}", stats.validation_errors));
    lines.push(format!("  Frozen:        {}", stats.frozen));
    lines.push(String::new());

    if !stats.by_layer.is_empty() {
        lines.push("  ── By Layer ─────────────────────────────".to_string());
        for (layer, count) in &stats.by_layer {
            lines.push(format!("  {:<15} {}", layer, count));
        }
    }

    lines.push(String::new());
    lines.push("═".repeat(50));
    lines.join("\n")
}

// ============================================================================
// Tests
// ============================================================================

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_config_value_types() {
        let s = ConfigValue::String("test".into());
        assert_eq!(s.as_str(), Some("test"));
        assert_eq!(s.type_name(), "string");

        let i = ConfigValue::Integer(42);
        assert_eq!(i.as_int(), Some(42));
        assert_eq!(i.as_float(), Some(42.0));

        let f = ConfigValue::Float(3.14);
        assert_eq!(f.as_float(), Some(3.14));

        let b = ConfigValue::Boolean(true);
        assert_eq!(b.as_bool(), Some(true));

        assert!(ConfigValue::Null.is_null());
    }

    #[test]
    fn test_config_entry() {
        let entry = ConfigEntry::new("key", ConfigValue::String("val".into()))
            .with_description("test")
            .with_layer(ConfigLayer::File)
            .with_env("MY_VAR")
            .required()
            .secret();

        assert_eq!(entry.key, "key");
        assert!(entry.required);
        assert!(entry.secret);
        assert_eq!(entry.display_value(), "***REDACTED***");

        let plain = ConfigEntry::new("k", ConfigValue::Integer(42));
        assert_eq!(plain.display_value(), "42");
    }

    #[test]
    fn test_schema_validation() {
        let rule = SchemaRule::new("port", "integer")
            .required()
            .min(1.0)
            .max(65535.0);

        assert!(rule.validate(&ConfigValue::Integer(8080)).is_ok());
        assert!(rule.validate(&ConfigValue::Integer(0)).is_err());
        assert!(rule.validate(&ConfigValue::String("nope".into())).is_err());

        let allowed = SchemaRule::new("env", "string")
            .allowed(vec!["dev", "staging", "prod"]);
        assert!(allowed.validate(&ConfigValue::String("dev".into())).is_ok());
        assert!(allowed.validate(&ConfigValue::String("test".into())).is_err());
    }

    #[test]
    fn test_config_store() {
        let mut store = ConfigStore::new();
        store.set("name", ConfigValue::String("AXAR".into()), ConfigLayer::Default).unwrap();
        store.set("port", ConfigValue::Integer(3000), ConfigLayer::Default).unwrap();

        assert_eq!(store.get_str("name"), Some("AXAR"));
        assert_eq!(store.get_int("port"), Some(3000));
        assert!(store.has("name"));
        assert!(!store.has("missing"));
    }

    #[test]
    fn test_layer_priority() {
        let mut store = ConfigStore::new();
        store.set("key", ConfigValue::String("default".into()), ConfigLayer::Default).unwrap();
        store.set("key", ConfigValue::String("file".into()), ConfigLayer::File).unwrap();
        store.set("key", ConfigValue::String("env".into()), ConfigLayer::Environment).unwrap();

        assert_eq!(store.get_str("key"), Some("env")); // Highest priority
    }

    #[test]
    fn test_freeze() {
        let mut store = ConfigStore::new();
        store.set("k", ConfigValue::Integer(1), ConfigLayer::Default).unwrap();
        store.freeze();
        assert!(store.set("k", ConfigValue::Integer(2), ConfigLayer::Default).is_err());
        store.unfreeze();
        assert!(store.set("k", ConfigValue::Integer(2), ConfigLayer::Default).is_ok());
    }

    #[test]
    fn test_validation() {
        let mut store = ConfigStore::new();
        store.add_schema(SchemaRule::new("required_key", "string").required());
        let errors = store.validate();
        assert!(!errors.is_empty());

        store.set("required_key", ConfigValue::String("value".into()), ConfigLayer::Default).unwrap();
        let errors2 = store.validate();
        assert!(errors2.is_empty());
    }

    #[test]
    fn test_report() {
        let store = ConfigStore::new();
        let report = format_config_report(&store);
        assert!(report.contains("CONFIG REPORT"));
    }
}

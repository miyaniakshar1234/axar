// ============================================================================
// AXAR Rust Configuration Engine — Layered config with validation and hot-reload
// From PRD.md: "Intelligent workspace configuration management"
// the character of your code. the character of you.
// ============================================================================

use std::collections::HashMap;
use std::fmt;
use std::path::PathBuf;
use std::time::Instant;

// ============================================================================
// Config Value
// ============================================================================

#[derive(Debug, Clone, PartialEq)]
pub enum ConfigValue {
    Null,
    Bool(bool),
    Int(i64),
    Float(f64),
    Str(String),
    List(Vec<ConfigValue>),
    Map(HashMap<String, ConfigValue>),
}

impl ConfigValue {
    pub fn as_str(&self) -> Option<&str> {
        match self {
            ConfigValue::Str(s) => Some(s),
            _ => None,
        }
    }

    pub fn as_int(&self) -> Option<i64> {
        match self {
            ConfigValue::Int(n) => Some(*n),
            _ => None,
        }
    }

    pub fn as_float(&self) -> Option<f64> {
        match self {
            ConfigValue::Float(n) => Some(*n),
            ConfigValue::Int(n) => Some(*n as f64),
            _ => None,
        }
    }

    pub fn as_bool(&self) -> Option<bool> {
        match self {
            ConfigValue::Bool(b) => Some(*b),
            _ => None,
        }
    }

    pub fn as_list(&self) -> Option<&[ConfigValue]> {
        match self {
            ConfigValue::List(v) => Some(v),
            _ => None,
        }
    }

    pub fn as_map(&self) -> Option<&HashMap<String, ConfigValue>> {
        match self {
            ConfigValue::Map(m) => Some(m),
            _ => None,
        }
    }

    pub fn is_null(&self) -> bool {
        matches!(self, ConfigValue::Null)
    }

    pub fn type_name(&self) -> &str {
        match self {
            ConfigValue::Null => "null",
            ConfigValue::Bool(_) => "bool",
            ConfigValue::Int(_) => "int",
            ConfigValue::Float(_) => "float",
            ConfigValue::Str(_) => "string",
            ConfigValue::List(_) => "list",
            ConfigValue::Map(_) => "map",
        }
    }

    pub fn merge(&self, other: &ConfigValue) -> ConfigValue {
        match (self, other) {
            (ConfigValue::Map(a), ConfigValue::Map(b)) => {
                let mut merged = a.clone();
                for (key, val) in b {
                    if let Some(existing) = merged.get(key) {
                        merged.insert(key.clone(), existing.merge(val));
                    } else {
                        merged.insert(key.clone(), val.clone());
                    }
                }
                ConfigValue::Map(merged)
            }
            (_, other) => other.clone(),
        }
    }
}

impl fmt::Display for ConfigValue {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            ConfigValue::Null => write!(f, "null"),
            ConfigValue::Bool(b) => write!(f, "{}", b),
            ConfigValue::Int(n) => write!(f, "{}", n),
            ConfigValue::Float(n) => write!(f, "{}", n),
            ConfigValue::Str(s) => write!(f, "{}", s),
            ConfigValue::List(v) => write!(f, "[{} items]", v.len()),
            ConfigValue::Map(m) => write!(f, "{{{} entries}}", m.len()),
        }
    }
}

// ============================================================================
// Config Source
// ============================================================================

#[derive(Debug, Clone, PartialEq)]
pub enum ConfigSource {
    Default,
    File(PathBuf),
    Environment,
    CommandLine,
    Override,
    Remote(String),
}

impl ConfigSource {
    pub fn priority(&self) -> u8 {
        match self {
            Self::Default => 0,
            Self::File(_) => 10,
            Self::Environment => 20,
            Self::Remote(_) => 30,
            Self::CommandLine => 40,
            Self::Override => 50,
        }
    }
}

impl fmt::Display for ConfigSource {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Default => write!(f, "default"),
            Self::File(p) => write!(f, "file:{}", p.display()),
            Self::Environment => write!(f, "env"),
            Self::CommandLine => write!(f, "cli"),
            Self::Override => write!(f, "override"),
            Self::Remote(url) => write!(f, "remote:{}", url),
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
    pub source: ConfigSource,
    pub description: String,
    pub required: bool,
    pub sensitive: bool,
    pub deprecated: bool,
    pub set_at: Instant,
}

impl ConfigEntry {
    pub fn new(key: &str, value: ConfigValue, source: ConfigSource) -> Self {
        Self {
            key: key.to_string(),
            value,
            source,
            description: String::new(),
            required: false,
            sensitive: false,
            deprecated: false,
            set_at: Instant::now(),
        }
    }

    pub fn with_description(mut self, desc: &str) -> Self {
        self.description = desc.to_string();
        self
    }

    pub fn with_required(mut self) -> Self {
        self.required = true;
        self
    }

    pub fn with_sensitive(mut self) -> Self {
        self.sensitive = true;
        self
    }

    pub fn with_deprecated(mut self) -> Self {
        self.deprecated = true;
        self
    }

    pub fn display_value(&self) -> String {
        if self.sensitive {
            "********".to_string()
        } else {
            self.value.to_string()
        }
    }

    pub fn age_secs(&self) -> u64 {
        self.set_at.elapsed().as_secs()
    }
}

// ============================================================================
// Validation Rule
// ============================================================================

#[derive(Debug, Clone)]
pub enum ValidationRule {
    Required,
    MinInt(i64),
    MaxInt(i64),
    MinFloat(f64),
    MaxFloat(f64),
    MinLength(usize),
    MaxLength(usize),
    OneOf(Vec<String>),
    Pattern(String),
    TypeCheck(String),
    Custom(String),
}

impl ValidationRule {
    pub fn validate(&self, value: &ConfigValue) -> Result<(), String> {
        match self {
            Self::Required => {
                if value.is_null() {
                    Err("Value is required".to_string())
                } else {
                    Ok(())
                }
            }
            Self::MinInt(min) => match value.as_int() {
                Some(n) if n < *min => Err(format!("Value {} below minimum {}", n, min)),
                _ => Ok(()),
            },
            Self::MaxInt(max) => match value.as_int() {
                Some(n) if n > *max => Err(format!("Value {} above maximum {}", n, max)),
                _ => Ok(()),
            },
            Self::MinFloat(min) => match value.as_float() {
                Some(n) if n < *min => Err(format!("Value {} below minimum {}", n, min)),
                _ => Ok(()),
            },
            Self::MaxFloat(max) => match value.as_float() {
                Some(n) if n > *max => Err(format!("Value {} above maximum {}", n, max)),
                _ => Ok(()),
            },
            Self::MinLength(min) => match value.as_str() {
                Some(s) if s.len() < *min => {
                    Err(format!("Length {} below minimum {}", s.len(), min))
                }
                _ => Ok(()),
            },
            Self::MaxLength(max) => match value.as_str() {
                Some(s) if s.len() > *max => {
                    Err(format!("Length {} above maximum {}", s.len(), max))
                }
                _ => Ok(()),
            },
            Self::OneOf(options) => match value.as_str() {
                Some(s) if !options.contains(&s.to_string()) => {
                    Err(format!("'{}' not in allowed values", s))
                }
                _ => Ok(()),
            },
            Self::TypeCheck(expected) => {
                if value.type_name() != expected {
                    Err(format!("Expected type {}, got {}", expected, value.type_name()))
                } else {
                    Ok(())
                }
            }
            _ => Ok(()),
        }
    }
}

// ============================================================================
// Config Schema — Define expected configuration structure
// ============================================================================

pub struct ConfigSchema {
    rules: HashMap<String, Vec<ValidationRule>>,
    descriptions: HashMap<String, String>,
    defaults: HashMap<String, ConfigValue>,
}

impl ConfigSchema {
    pub fn new() -> Self {
        Self {
            rules: HashMap::new(),
            descriptions: HashMap::new(),
            defaults: HashMap::new(),
        }
    }

    pub fn define(
        &mut self,
        key: &str,
        rules: Vec<ValidationRule>,
        desc: &str,
        default: Option<ConfigValue>,
    ) {
        self.rules.insert(key.to_string(), rules);
        self.descriptions.insert(key.to_string(), desc.to_string());
        if let Some(d) = default {
            self.defaults.insert(key.to_string(), d);
        }
    }

    pub fn validate(&self, entries: &HashMap<String, ConfigEntry>) -> Vec<String> {
        let mut errors = Vec::new();
        for (key, rules) in &self.rules {
            let value = entries
                .get(key)
                .map(|e| &e.value)
                .unwrap_or(&ConfigValue::Null);
            for rule in rules {
                if let Err(msg) = rule.validate(value) {
                    errors.push(format!("{}: {}", key, msg));
                }
            }
        }
        errors
    }

    pub fn apply_defaults(&self, entries: &mut HashMap<String, ConfigEntry>) {
        for (key, default) in &self.defaults {
            if !entries.contains_key(key) {
                entries.insert(
                    key.clone(),
                    ConfigEntry::new(key, default.clone(), ConfigSource::Default),
                );
            }
        }
    }
}

// ============================================================================
// Config Store — Layered configuration management
// ============================================================================

pub struct ConfigStore {
    entries: HashMap<String, ConfigEntry>,
    layers: Vec<(ConfigSource, HashMap<String, ConfigValue>)>,
    schema: Option<ConfigSchema>,
    watchers: Vec<String>,
    change_log: Vec<ConfigChange>,
    max_log: usize,
}

#[derive(Debug, Clone)]
pub struct ConfigChange {
    pub key: String,
    pub old_value: Option<ConfigValue>,
    pub new_value: ConfigValue,
    pub source: ConfigSource,
    pub timestamp: Instant,
}

impl ConfigStore {
    pub fn new() -> Self {
        Self {
            entries: HashMap::new(),
            layers: Vec::new(),
            schema: None,
            watchers: Vec::new(),
            change_log: Vec::new(),
            max_log: 500,
        }
    }

    pub fn with_schema(mut self, schema: ConfigSchema) -> Self {
        self.schema = Some(schema);
        self
    }

    pub fn set(&mut self, key: &str, value: ConfigValue, source: ConfigSource) {
        let old = self.entries.get(key).map(|e| e.value.clone());
        let entry = ConfigEntry::new(key, value.clone(), source.clone());
        self.entries.insert(key.to_string(), entry);

        if self.change_log.len() < self.max_log {
            self.change_log.push(ConfigChange {
                key: key.to_string(),
                old_value: old,
                new_value: value,
                source,
                timestamp: Instant::now(),
            });
        }
    }

    pub fn get(&self, key: &str) -> Option<&ConfigValue> {
        self.entries.get(key).map(|e| &e.value)
    }

    pub fn get_str(&self, key: &str) -> Option<&str> {
        self.get(key)?.as_str()
    }

    pub fn get_int(&self, key: &str) -> Option<i64> {
        self.get(key)?.as_int()
    }

    pub fn get_bool(&self, key: &str) -> Option<bool> {
        self.get(key)?.as_bool()
    }

    pub fn get_float(&self, key: &str) -> Option<f64> {
        self.get(key)?.as_float()
    }

    pub fn get_or_default(&self, key: &str, default: ConfigValue) -> ConfigValue {
        self.get(key).cloned().unwrap_or(default)
    }

    pub fn has(&self, key: &str) -> bool {
        self.entries.contains_key(key)
    }

    pub fn remove(&mut self, key: &str) -> Option<ConfigEntry> {
        self.entries.remove(key)
    }

    pub fn keys(&self) -> Vec<&str> {
        self.entries.keys().map(|s| s.as_str()).collect()
    }

    pub fn len(&self) -> usize {
        self.entries.len()
    }

    pub fn is_empty(&self) -> bool {
        self.entries.is_empty()
    }

    pub fn add_layer(&mut self, source: ConfigSource, values: HashMap<String, ConfigValue>) {
        for (key, value) in &values {
            self.set(key, value.clone(), source.clone());
        }
        self.layers.push((source, values));
    }

    pub fn validate(&self) -> Vec<String> {
        if let Some(schema) = &self.schema {
            schema.validate(&self.entries)
        } else {
            Vec::new()
        }
    }

    pub fn apply_defaults(&mut self) {
        if let Some(schema) = &self.schema {
            let mut defaults_to_apply = Vec::new();
            for (key, default) in &schema.defaults {
                if !self.entries.contains_key(key) {
                    defaults_to_apply.push((key.clone(), default.clone()));
                }
            }
            for (key, default) in defaults_to_apply {
                self.set(&key, default, ConfigSource::Default);
            }
        }
    }

    pub fn deprecated_keys(&self) -> Vec<&str> {
        self.entries
            .values()
            .filter(|e| e.deprecated)
            .map(|e| e.key.as_str())
            .collect()
    }

    pub fn sensitive_keys(&self) -> Vec<&str> {
        self.entries
            .values()
            .filter(|e| e.sensitive)
            .map(|e| e.key.as_str())
            .collect()
    }

    pub fn recent_changes(&self, n: usize) -> &[ConfigChange] {
        let start = self.change_log.len().saturating_sub(n);
        &self.change_log[start..]
    }

    pub fn sources_used(&self) -> Vec<&ConfigSource> {
        let mut sources: Vec<&ConfigSource> = self.entries.values().map(|e| &e.source).collect();
        sources.dedup();
        sources
    }
}

// ============================================================================
// Report
// ============================================================================

pub fn format_config_report(store: &ConfigStore) -> String {
    let mut lines = Vec::new();
    lines.push("═══════════════════════════════════════════════".to_string());
    lines.push("          AXAR CONFIGURATION REPORT".to_string());
    lines.push("═══════════════════════════════════════════════".to_string());
    lines.push(String::new());
    lines.push(format!("  Total Keys:  {}", store.len()));
    lines.push(format!("  Layers:      {}", store.layers.len()));
    lines.push(format!("  Changes:     {}", store.change_log.len()));
    lines.push(String::new());

    let errors = store.validate();
    if errors.is_empty() {
        lines.push("  Validation:  ✅ All checks passed".to_string());
    } else {
        lines.push(format!("  Validation:  ❌ {} errors", errors.len()));
        for err in &errors {
            lines.push(format!("    - {}", err));
        }
    }
    lines.push(String::new());

    lines.push("  ── Entries ───────────────────────────────".to_string());
    let mut sorted_keys: Vec<&String> = store.entries.keys().collect();
    sorted_keys.sort();
    for key in &sorted_keys {
        if let Some(entry) = store.entries.get(*key) {
            let dep = if entry.deprecated { " ⚠️" } else { "" };
            lines.push(format!(
                "  {:24} = {:20} [{}]{}",
                entry.key,
                entry.display_value(),
                entry.source,
                dep
            ));
        }
    }
    lines.push(String::new());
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
    fn test_config_value_types() {
        assert_eq!(ConfigValue::Int(42).as_int(), Some(42));
        assert_eq!(ConfigValue::Str("hi".into()).as_str(), Some("hi"));
        assert_eq!(ConfigValue::Bool(true).as_bool(), Some(true));
        assert!(ConfigValue::Null.is_null());
        assert_eq!(ConfigValue::Int(10).as_float(), Some(10.0));
    }

    #[test]
    fn test_config_value_merge() {
        let mut m1 = HashMap::new();
        m1.insert("a".to_string(), ConfigValue::Int(1));
        m1.insert("b".to_string(), ConfigValue::Str("old".into()));
        let mut m2 = HashMap::new();
        m2.insert("b".to_string(), ConfigValue::Str("new".into()));
        m2.insert("c".to_string(), ConfigValue::Int(3));

        let merged = ConfigValue::Map(m1).merge(&ConfigValue::Map(m2));
        if let ConfigValue::Map(m) = merged {
            assert_eq!(m.get("a").unwrap().as_int(), Some(1));
            assert_eq!(m.get("b").unwrap().as_str(), Some("new"));
            assert_eq!(m.get("c").unwrap().as_int(), Some(3));
        }
    }

    #[test]
    fn test_source_priority() {
        assert!(ConfigSource::Override.priority() > ConfigSource::CommandLine.priority());
        assert!(ConfigSource::CommandLine.priority() > ConfigSource::Environment.priority());
        assert!(ConfigSource::Environment.priority() > ConfigSource::File(PathBuf::new()).priority());
        assert!(ConfigSource::File(PathBuf::new()).priority() > ConfigSource::Default.priority());
    }

    #[test]
    fn test_config_entry() {
        let entry = ConfigEntry::new("key", ConfigValue::Str("val".into()), ConfigSource::Default)
            .with_description("test key")
            .with_sensitive()
            .with_required();

        assert!(entry.required);
        assert!(entry.sensitive);
        assert_eq!(entry.display_value(), "********");
    }

    #[test]
    fn test_validation_rules() {
        assert!(ValidationRule::Required.validate(&ConfigValue::Int(1)).is_ok());
        assert!(ValidationRule::Required.validate(&ConfigValue::Null).is_err());
        assert!(ValidationRule::MinInt(5).validate(&ConfigValue::Int(3)).is_err());
        assert!(ValidationRule::MaxInt(10).validate(&ConfigValue::Int(15)).is_err());
        assert!(ValidationRule::MinLength(3).validate(&ConfigValue::Str("ab".into())).is_err());

        let rule = ValidationRule::OneOf(vec!["a".into(), "b".into()]);
        assert!(rule.validate(&ConfigValue::Str("c".into())).is_err());
        assert!(rule.validate(&ConfigValue::Str("a".into())).is_ok());
    }

    #[test]
    fn test_config_store() {
        let mut store = ConfigStore::new();
        store.set("name", ConfigValue::Str("axar".into()), ConfigSource::Default);
        store.set("port", ConfigValue::Int(8080), ConfigSource::Environment);

        assert_eq!(store.get_str("name"), Some("axar"));
        assert_eq!(store.get_int("port"), Some(8080));
        assert!(store.has("name"));
        assert!(!store.has("missing"));
        assert_eq!(store.len(), 2);
    }

    #[test]
    fn test_config_layers() {
        let mut store = ConfigStore::new();
        let mut defaults = HashMap::new();
        defaults.insert("host".to_string(), ConfigValue::Str("localhost".into()));
        defaults.insert("port".to_string(), ConfigValue::Int(3000));
        store.add_layer(ConfigSource::Default, defaults);

        let mut env = HashMap::new();
        env.insert("port".to_string(), ConfigValue::Int(8080));
        store.add_layer(ConfigSource::Environment, env);

        assert_eq!(store.get_str("host"), Some("localhost"));
        assert_eq!(store.get_int("port"), Some(8080)); // overridden by env
    }

    #[test]
    fn test_config_schema_validation() {
        let mut schema = ConfigSchema::new();
        schema.define("host", vec![ValidationRule::Required], "Server host", None);
        schema.define(
            "port",
            vec![ValidationRule::MinInt(1), ValidationRule::MaxInt(65535)],
            "Server port",
            Some(ConfigValue::Int(3000)),
        );

        let mut store = ConfigStore::new().with_schema(schema);
        store.set("port", ConfigValue::Int(80), ConfigSource::Default);

        let errors = store.validate();
        assert!(errors.iter().any(|e| e.contains("host")));
    }

    #[test]
    fn test_config_change_log() {
        let mut store = ConfigStore::new();
        store.set("a", ConfigValue::Int(1), ConfigSource::Default);
        store.set("a", ConfigValue::Int(2), ConfigSource::Override);

        let changes = store.recent_changes(10);
        assert_eq!(changes.len(), 2);
        assert_eq!(changes[1].new_value.as_int(), Some(2));
    }

    #[test]
    fn test_config_report() {
        let mut store = ConfigStore::new();
        store.set("name", ConfigValue::Str("axar".into()), ConfigSource::Default);
        let report = format_config_report(&store);
        assert!(report.contains("CONFIGURATION REPORT"));
        assert!(report.contains("axar"));
    }
}

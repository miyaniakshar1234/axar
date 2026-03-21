// ============================================================================
// AXAR Rust Pattern Matcher — Glob and regex-style file pattern matching
// From PRD.md: "Intelligent file pattern matching for scanner engine"
// the character of your code. the character of you.
// ============================================================================

use std::collections::HashMap;

// ============================================================================
// Pattern Types
// ============================================================================

#[derive(Debug, Clone, PartialEq)]
pub enum PatternKind {
    Glob,
    Extension,
    Prefix,
    Suffix,
    Contains,
    Exact,
    Regex,
}

// ============================================================================
// Pattern Rule
// ============================================================================

#[derive(Debug, Clone)]
pub struct PatternRule {
    pub pattern: String,
    pub kind: PatternKind,
    pub negate: bool,
    pub case_sensitive: bool,
    pub description: String,
}

impl PatternRule {
    pub fn glob(pattern: &str) -> Self {
        Self {
            pattern: pattern.to_string(),
            kind: PatternKind::Glob,
            negate: false,
            case_sensitive: true,
            description: String::new(),
        }
    }

    pub fn extension(ext: &str) -> Self {
        Self {
            pattern: ext.to_string(),
            kind: PatternKind::Extension,
            negate: false,
            case_sensitive: false,
            description: format!("Match *.{} files", ext),
        }
    }

    pub fn prefix(prefix: &str) -> Self {
        Self {
            pattern: prefix.to_string(),
            kind: PatternKind::Prefix,
            negate: false,
            case_sensitive: true,
            description: format!("Match files starting with {}", prefix),
        }
    }

    pub fn suffix(suffix: &str) -> Self {
        Self {
            pattern: suffix.to_string(),
            kind: PatternKind::Suffix,
            negate: false,
            case_sensitive: true,
            description: format!("Match files ending with {}", suffix),
        }
    }

    pub fn contains(substr: &str) -> Self {
        Self {
            pattern: substr.to_string(),
            kind: PatternKind::Contains,
            negate: false,
            case_sensitive: true,
            description: format!("Match files containing {}", substr),
        }
    }

    pub fn exact(name: &str) -> Self {
        Self {
            pattern: name.to_string(),
            kind: PatternKind::Exact,
            negate: false,
            case_sensitive: true,
            description: format!("Match exactly {}", name),
        }
    }

    pub fn negated(mut self) -> Self {
        self.negate = !self.negate;
        self
    }

    pub fn case_insensitive(mut self) -> Self {
        self.case_sensitive = false;
        self
    }

    pub fn with_description(mut self, desc: &str) -> Self {
        self.description = desc.to_string();
        self
    }

    pub fn matches(&self, input: &str) -> bool {
        let result = match &self.kind {
            PatternKind::Glob => glob_match(&self.pattern, input),
            PatternKind::Extension => {
                let ext = input.rsplit('.').next().unwrap_or("");
                if self.case_sensitive {
                    ext == self.pattern
                } else {
                    ext.to_lowercase() == self.pattern.to_lowercase()
                }
            }
            PatternKind::Prefix => {
                if self.case_sensitive {
                    input.starts_with(&self.pattern)
                } else {
                    input.to_lowercase().starts_with(&self.pattern.to_lowercase())
                }
            }
            PatternKind::Suffix => {
                if self.case_sensitive {
                    input.ends_with(&self.pattern)
                } else {
                    input.to_lowercase().ends_with(&self.pattern.to_lowercase())
                }
            }
            PatternKind::Contains => {
                if self.case_sensitive {
                    input.contains(&self.pattern)
                } else {
                    input.to_lowercase().contains(&self.pattern.to_lowercase())
                }
            }
            PatternKind::Exact => {
                if self.case_sensitive {
                    input == self.pattern
                } else {
                    input.to_lowercase() == self.pattern.to_lowercase()
                }
            }
            PatternKind::Regex => false, // Would need regex crate
        };
        if self.negate { !result } else { result }
    }
}

// ============================================================================
// Glob Matching
// ============================================================================

fn glob_match(pattern: &str, text: &str) -> bool {
    let p: Vec<char> = pattern.chars().collect();
    let t: Vec<char> = text.chars().collect();
    glob_match_inner(&p, &t, 0, 0)
}

fn glob_match_inner(pattern: &[char], text: &[char], pi: usize, ti: usize) -> bool {
    let mut pi = pi;
    let mut ti = ti;
    let mut star_pi = None;
    let mut star_ti = None;

    while ti < text.len() {
        if pi < pattern.len() && (pattern[pi] == text[ti] || pattern[pi] == '?') {
            pi += 1;
            ti += 1;
        } else if pi < pattern.len() && pattern[pi] == '*' {
            star_pi = Some(pi);
            star_ti = Some(ti);
            pi += 1;
        } else if let Some(sp) = star_pi {
            pi = sp + 1;
            star_ti = star_ti.map(|st| st + 1);
            ti = star_ti.unwrap();
        } else {
            return false;
        }
    }

    while pi < pattern.len() && pattern[pi] == '*' {
        pi += 1;
    }
    pi == pattern.len()
}

// ============================================================================
// Pattern Set — Collection of rules with and/or semantics
// ============================================================================

#[derive(Debug, Clone, PartialEq)]
pub enum MatchMode {
    Any,
    All,
    None,
}

pub struct PatternSet {
    pub name: String,
    pub rules: Vec<PatternRule>,
    pub mode: MatchMode,
    pub match_count: usize,
    pub miss_count: usize,
}

impl PatternSet {
    pub fn new(name: &str) -> Self {
        Self {
            name: name.to_string(),
            rules: Vec::new(),
            mode: MatchMode::Any,
            match_count: 0,
            miss_count: 0,
        }
    }

    pub fn with_mode(mut self, mode: MatchMode) -> Self {
        self.mode = mode;
        self
    }

    pub fn add(mut self, rule: PatternRule) -> Self {
        self.rules.push(rule);
        self
    }

    pub fn matches(&mut self, input: &str) -> bool {
        let result = match &self.mode {
            MatchMode::Any => self.rules.iter().any(|r| r.matches(input)),
            MatchMode::All => self.rules.iter().all(|r| r.matches(input)),
            MatchMode::None => !self.rules.iter().any(|r| r.matches(input)),
        };
        if result {
            self.match_count += 1;
        } else {
            self.miss_count += 1;
        }
        result
    }

    pub fn filter<'a>(&mut self, inputs: &'a [&str]) -> Vec<&'a str> {
        inputs.iter().filter(|&&s| self.matches(s)).copied().collect()
    }

    pub fn stats(&self) -> (usize, usize) {
        (self.match_count, self.miss_count)
    }
}

// ============================================================================
// Language Detector — Detect programming language from file pattern
// ============================================================================

pub struct LanguageDetector {
    languages: HashMap<String, Vec<String>>,
}

impl LanguageDetector {
    pub fn new() -> Self {
        let mut languages = HashMap::new();
        let langs = vec![
            ("Rust", vec!["rs"]),
            ("Go", vec!["go"]),
            ("Python", vec!["py", "pyi", "pyw"]),
            ("Lua", vec!["lua"]),
            ("Zig", vec!["zig"]),
            ("SQL", vec!["sql"]),
            ("JavaScript", vec!["js", "mjs", "cjs"]),
            ("TypeScript", vec!["ts", "tsx"]),
            ("C", vec!["c", "h"]),
            ("C++", vec!["cpp", "hpp", "cc", "cxx"]),
            ("Java", vec!["java"]),
            ("Ruby", vec!["rb"]),
            ("Shell", vec!["sh", "bash", "zsh"]),
            ("YAML", vec!["yml", "yaml"]),
            ("TOML", vec!["toml"]),
            ("JSON", vec!["json"]),
            ("Markdown", vec!["md", "markdown"]),
            ("HTML", vec!["html", "htm"]),
            ("CSS", vec!["css", "scss", "sass"]),
        ];
        for (lang, exts) in langs {
            languages.insert(
                lang.to_string(),
                exts.into_iter().map(String::from).collect(),
            );
        }
        LanguageDetector { languages }
    }

    pub fn detect(&self, filename: &str) -> Option<String> {
        let ext = filename.rsplit('.').next()?;
        let ext_lower = ext.to_lowercase();
        for (lang, exts) in &self.languages {
            for e in exts {
                if *e == ext_lower {
                    return Some(lang.clone());
                }
            }
        }
        None
    }

    pub fn supported_languages(&self) -> Vec<&str> {
        let mut langs: Vec<&str> = self.languages.keys().map(|s| s.as_str()).collect();
        langs.sort();
        langs
    }

    pub fn extensions_for(&self, language: &str) -> Vec<&str> {
        self.languages
            .get(language)
            .map(|exts| exts.iter().map(|s| s.as_str()).collect())
            .unwrap_or_default()
    }
}

// ============================================================================
// Report
// ============================================================================

pub fn format_pattern_report(set: &PatternSet) -> String {
    let mut lines = Vec::new();
    lines.push("═══════════════════════════════════════════════".to_string());
    lines.push("          AXAR PATTERN MATCHER REPORT".to_string());
    lines.push("═══════════════════════════════════════════════".to_string());
    lines.push(String::new());
    lines.push(format!("  Name:     {}", set.name));
    lines.push(format!("  Mode:     {:?}", set.mode));
    lines.push(format!("  Rules:    {}", set.rules.len()));
    lines.push(format!("  Matches:  {}", set.match_count));
    lines.push(format!("  Misses:   {}", set.miss_count));
    lines.push(String::new());
    lines.push("  ── Rules ────────────────────────────────".to_string());
    for rule in &set.rules {
        let neg = if rule.negate { "!" } else { "" };
        lines.push(format!("  {:?}: {}{}", rule.kind, neg, rule.pattern));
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
    fn test_glob_match() {
        assert!(glob_match("*.rs", "main.rs"));
        assert!(glob_match("src/*.zig", "src/main.zig"));
        assert!(!glob_match("*.rs", "main.zig"));
        assert!(glob_match("test?", "test1"));
        assert!(glob_match("**", "anything"));
        assert!(glob_match("a*b", "aXYZb"));
    }

    #[test]
    fn test_extension_rule() {
        let rule = PatternRule::extension("rs");
        assert!(rule.matches("main.rs"));
        assert!(!rule.matches("main.go"));
    }

    #[test]
    fn test_prefix_rule() {
        let rule = PatternRule::prefix("test_");
        assert!(rule.matches("test_main.rs"));
        assert!(!rule.matches("main_test.rs"));
    }

    #[test]
    fn test_suffix_rule() {
        let rule = PatternRule::suffix("_test.rs");
        assert!(rule.matches("main_test.rs"));
        assert!(!rule.matches("test_main.rs"));
    }

    #[test]
    fn test_contains_rule() {
        let rule = PatternRule::contains("mod");
        assert!(rule.matches("src/mod.rs"));
        assert!(!rule.matches("src/main.rs"));
    }

    #[test]
    fn test_exact_rule() {
        let rule = PatternRule::exact("Cargo.toml");
        assert!(rule.matches("Cargo.toml"));
        assert!(!rule.matches("cargo.toml"));
    }

    #[test]
    fn test_negation() {
        let rule = PatternRule::extension("rs").negated();
        assert!(!rule.matches("main.rs"));
        assert!(rule.matches("main.go"));
    }

    #[test]
    fn test_case_insensitive() {
        let rule = PatternRule::exact("README.md").case_insensitive();
        assert!(rule.matches("readme.md"));
        assert!(rule.matches("README.MD"));
    }

    #[test]
    fn test_pattern_set_any() {
        let mut set = PatternSet::new("source_files")
            .add(PatternRule::extension("rs"))
            .add(PatternRule::extension("go"))
            .add(PatternRule::extension("py"));

        assert!(set.matches("main.rs"));
        assert!(set.matches("server.go"));
        assert!(!set.matches("styles.css"));
    }

    #[test]
    fn test_pattern_set_all() {
        let mut set = PatternSet::new("test_rust")
            .with_mode(MatchMode::All)
            .add(PatternRule::extension("rs"))
            .add(PatternRule::prefix("test_"));

        assert!(set.matches("test_main.rs"));
        assert!(!set.matches("main.rs"));
    }

    #[test]
    fn test_pattern_set_none() {
        let mut set = PatternSet::new("exclude")
            .with_mode(MatchMode::None)
            .add(PatternRule::extension("log"))
            .add(PatternRule::extension("tmp"));

        assert!(set.matches("main.rs"));
        assert!(!set.matches("error.log"));
    }

    #[test]
    fn test_filter() {
        let mut set = PatternSet::new("rust_files")
            .add(PatternRule::extension("rs"));

        let files = vec!["main.rs", "lib.rs", "readme.md", "Cargo.toml"];
        let result = set.filter(&files);
        assert_eq!(result, vec!["main.rs", "lib.rs"]);
    }

    #[test]
    fn test_language_detector() {
        let detector = LanguageDetector::new();
        assert_eq!(detector.detect("main.rs"), Some("Rust".to_string()));
        assert_eq!(detector.detect("server.go"), Some("Go".to_string()));
        assert_eq!(detector.detect("app.py"), Some("Python".to_string()));
        assert_eq!(detector.detect("plugin.lua"), Some("Lua".to_string()));
        assert_eq!(detector.detect("core.zig"), Some("Zig".to_string()));
        assert_eq!(detector.detect("schema.sql"), Some("SQL".to_string()));
        assert_eq!(detector.detect("unknown.xyz"), None);
    }

    #[test]
    fn test_supported_languages() {
        let detector = LanguageDetector::new();
        let langs = detector.supported_languages();
        assert!(langs.len() >= 15);
    }

    #[test]
    fn test_pattern_report() {
        let set = PatternSet::new("test")
            .add(PatternRule::extension("rs"))
            .add(PatternRule::glob("src/*"));

        let report = format_pattern_report(&set);
        assert!(report.contains("PATTERN MATCHER"));
    }
}

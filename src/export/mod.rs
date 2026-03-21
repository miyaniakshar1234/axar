// ============================================================================
// AXAR Rust Export Module — Card export and data serialization
// From Developercard_&_Visualdesign.md: "Export in SVG, PDF, JSON, Markdown"
// the character of your code. the character of you.
// ============================================================================

use std::collections::HashMap;
use std::fmt;

// ============================================================================
// Export Format Definitions
// ============================================================================

/// Supported export formats
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum ExportFormat {
    Json,
    Markdown,
    Html,
    Svg,
    Csv,
    Toml,
    Yaml,
    PlainText,
}

impl ExportFormat {
    pub fn extension(&self) -> &'static str {
        match self {
            Self::Json => "json",
            Self::Markdown => "md",
            Self::Html => "html",
            Self::Svg => "svg",
            Self::Csv => "csv",
            Self::Toml => "toml",
            Self::Yaml => "yaml",
            Self::PlainText => "txt",
        }
    }

    pub fn mime_type(&self) -> &'static str {
        match self {
            Self::Json => "application/json",
            Self::Markdown => "text/markdown",
            Self::Html => "text/html",
            Self::Svg => "image/svg+xml",
            Self::Csv => "text/csv",
            Self::Toml => "application/toml",
            Self::Yaml => "application/yaml",
            Self::PlainText => "text/plain",
        }
    }

    pub fn from_extension(ext: &str) -> Option<Self> {
        match ext.to_lowercase().as_str() {
            "json" => Some(Self::Json),
            "md" | "markdown" => Some(Self::Markdown),
            "html" | "htm" => Some(Self::Html),
            "svg" => Some(Self::Svg),
            "csv" => Some(Self::Csv),
            "toml" => Some(Self::Toml),
            "yaml" | "yml" => Some(Self::Yaml),
            "txt" | "text" => Some(Self::PlainText),
            _ => None,
        }
    }

    pub fn all() -> &'static [ExportFormat] {
        &[
            Self::Json, Self::Markdown, Self::Html, Self::Svg,
            Self::Csv, Self::Toml, Self::Yaml, Self::PlainText,
        ]
    }
}

impl fmt::Display for ExportFormat {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{}", self.extension().to_uppercase())
    }
}

// ============================================================================
// Exportable Data Models
// ============================================================================

/// A project summary for export
#[derive(Debug, Clone)]
pub struct ProjectExport {
    pub name: String,
    pub path: String,
    pub language: String,
    pub framework: Option<String>,
    pub total_files: u32,
    pub total_lines: u64,
    pub total_size_bytes: u64,
    pub health_score: u8,
    pub status: String,
    pub last_activity: String,
    pub languages: Vec<LanguageExport>,
    pub tags: Vec<String>,
}

#[derive(Debug, Clone)]
pub struct LanguageExport {
    pub name: String,
    pub files: u32,
    pub lines: u64,
    pub percentage: f64,
    pub color_hex: String,
}

/// A developer profile for export
#[derive(Debug, Clone)]
pub struct ProfileExport {
    pub name: String,
    pub title: String,
    pub total_projects: u32,
    pub total_lines: u64,
    pub total_files: u32,
    pub overall_score: f64,
    pub diversity_score: f64,
    pub consistency_score: f64,
    pub quality_score: f64,
    pub languages: Vec<LanguageExport>,
    pub specializations: Vec<String>,
    pub frameworks: Vec<String>,
    pub fingerprint: String,
    pub generated_at: String,
}

/// A scan report for export
#[derive(Debug, Clone)]
pub struct ScanExport {
    pub root_path: String,
    pub projects: Vec<ProjectExport>,
    pub total_dirs: u64,
    pub total_files: u64,
    pub total_bytes: u64,
    pub duration_ms: f64,
    pub language_stats: HashMap<String, u64>,
    pub scanned_at: String,
}

// ============================================================================
// JSON Exporter
// ============================================================================

pub struct JsonExporter;

impl JsonExporter {
    pub fn export_profile(profile: &ProfileExport) -> String {
        let mut lines = Vec::new();
        lines.push("{".to_string());
        lines.push(format!("  \"name\": \"{}\",", escape_json(&profile.name)));
        lines.push(format!("  \"title\": \"{}\",", escape_json(&profile.title)));
        lines.push(format!("  \"total_projects\": {},", profile.total_projects));
        lines.push(format!("  \"total_lines\": {},", profile.total_lines));
        lines.push(format!("  \"total_files\": {},", profile.total_files));
        lines.push(format!("  \"overall_score\": {:.1},", profile.overall_score));
        lines.push(format!("  \"diversity_score\": {:.1},", profile.diversity_score));
        lines.push(format!("  \"consistency_score\": {:.1},", profile.consistency_score));
        lines.push(format!("  \"quality_score\": {:.1},", profile.quality_score));

        // Languages array
        lines.push("  \"languages\": [".to_string());
        for (i, lang) in profile.languages.iter().enumerate() {
            let comma = if i < profile.languages.len() - 1 { "," } else { "" };
            lines.push(format!(
                "    {{\"name\": \"{}\", \"files\": {}, \"lines\": {}, \"percentage\": {:.1}, \"color\": \"{}\"}}{}",
                lang.name, lang.files, lang.lines, lang.percentage, lang.color_hex, comma
            ));
        }
        lines.push("  ],".to_string());

        // Specializations
        let specs: Vec<String> = profile.specializations.iter()
            .map(|s| format!("\"{}\"", escape_json(s)))
            .collect();
        lines.push(format!("  \"specializations\": [{}],", specs.join(", ")));

        // Frameworks
        let fws: Vec<String> = profile.frameworks.iter()
            .map(|f| format!("\"{}\"", escape_json(f)))
            .collect();
        lines.push(format!("  \"frameworks\": [{}],", fws.join(", ")));

        lines.push(format!("  \"fingerprint\": \"{}\",", profile.fingerprint));
        lines.push(format!("  \"generated_at\": \"{}\"", profile.generated_at));
        lines.push("}".to_string());

        lines.join("\n")
    }

    pub fn export_scan(scan: &ScanExport) -> String {
        let mut lines = Vec::new();
        lines.push("{".to_string());
        lines.push(format!("  \"root_path\": \"{}\",", escape_json(&scan.root_path)));
        lines.push(format!("  \"total_dirs\": {},", scan.total_dirs));
        lines.push(format!("  \"total_files\": {},", scan.total_files));
        lines.push(format!("  \"total_bytes\": {},", scan.total_bytes));
        lines.push(format!("  \"duration_ms\": {:.1},", scan.duration_ms));
        lines.push(format!("  \"scanned_at\": \"{}\",", scan.scanned_at));

        // Projects
        lines.push("  \"projects\": [".to_string());
        for (i, proj) in scan.projects.iter().enumerate() {
            let comma = if i < scan.projects.len() - 1 { "," } else { "" };
            let fw = proj.framework.as_deref().unwrap_or("");
            lines.push(format!(
                "    {{\"name\": \"{}\", \"language\": \"{}\", \"framework\": \"{}\", \"health\": {}, \"status\": \"{}\"}}{}",
                escape_json(&proj.name), proj.language, fw, proj.health_score, proj.status, comma
            ));
        }
        lines.push("  ],".to_string());

        // Language stats
        lines.push("  \"language_stats\": {".to_string());
        let stats: Vec<String> = scan.language_stats.iter()
            .map(|(k, v)| format!("    \"{}\": {}", k, v))
            .collect();
        lines.push(stats.join(",\n"));
        lines.push("  }".to_string());

        lines.push("}".to_string());
        lines.join("\n")
    }
}

// ============================================================================
// Markdown Exporter
// ============================================================================

pub struct MarkdownExporter;

impl MarkdownExporter {
    pub fn export_profile(profile: &ProfileExport) -> String {
        let mut lines = Vec::new();

        lines.push(format!("# {}", profile.name));
        lines.push(format!("**{}**", profile.title));
        lines.push(String::new());
        lines.push(format!("Overall Score: **{:.0}** / 100", profile.overall_score));
        lines.push(String::new());

        // Stats table
        lines.push("| Metric | Value |".to_string());
        lines.push("|--------|-------|".to_string());
        lines.push(format!("| Projects | {} |", profile.total_projects));
        lines.push(format!("| Total Lines | {} |", format_number(profile.total_lines)));
        lines.push(format!("| Total Files | {} |", profile.total_files));
        lines.push(format!("| Diversity | {:.1}% |", profile.diversity_score));
        lines.push(format!("| Consistency | {:.1}% |", profile.consistency_score));
        lines.push(format!("| Quality | {:.1}% |", profile.quality_score));
        lines.push(String::new());

        // Languages
        lines.push("## Languages".to_string());
        lines.push(String::new());
        for lang in &profile.languages {
            let bar_len = (lang.percentage / 5.0).round() as usize;
            let bar = format!(
                "{}{}",
                "█".repeat(bar_len.min(20)),
                "░".repeat(20_usize.saturating_sub(bar_len)),
            );
            lines.push(format!("- **{}** {} {:.1}%", lang.name, bar, lang.percentage));
        }

        if !profile.specializations.is_empty() {
            lines.push(String::new());
            lines.push("## Specializations".to_string());
            for spec in &profile.specializations {
                lines.push(format!("- {}", spec));
            }
        }

        if !profile.frameworks.is_empty() {
            lines.push(String::new());
            lines.push("## Frameworks".to_string());
            lines.push(profile.frameworks.join(", "));
        }

        lines.push(String::new());
        lines.push(format!("*Generated at {} · axar*", profile.generated_at));

        lines.join("\n")
    }

    pub fn export_scan(scan: &ScanExport) -> String {
        let mut lines = Vec::new();

        lines.push("# AXAR Scan Report".to_string());
        lines.push(String::new());
        lines.push(format!("**Root:** `{}`", scan.root_path));
        lines.push(format!("**Duration:** {:.1}ms", scan.duration_ms));
        lines.push(format!("**Scanned:** {} dirs, {} files", scan.total_dirs, scan.total_files));
        lines.push(format!("**Total Size:** {}", format_bytes(scan.total_bytes)));
        lines.push(String::new());

        // Projects table
        if !scan.projects.is_empty() {
            lines.push("## Projects".to_string());
            lines.push(String::new());
            lines.push("| # | Name | Language | Framework | Health | Status |".to_string());
            lines.push("|---|------|----------|-----------|--------|--------|".to_string());
            for (i, proj) in scan.projects.iter().enumerate() {
                let fw = proj.framework.as_deref().unwrap_or("—");
                lines.push(format!(
                    "| {} | {} | {} | {} | {}% | {} |",
                    i + 1, proj.name, proj.language, fw, proj.health_score, proj.status,
                ));
            }
        }

        // Language stats
        if !scan.language_stats.is_empty() {
            lines.push(String::new());
            lines.push("## Language Distribution".to_string());
            lines.push(String::new());
            let total: u64 = scan.language_stats.values().sum();
            let mut sorted: Vec<_> = scan.language_stats.iter().collect();
            sorted.sort_by(|a, b| b.1.cmp(a.1));

            for (lang, count) in sorted {
                let pct = if total > 0 { *count as f64 / total as f64 * 100.0 } else { 0.0 };
                let bar_len = (pct / 5.0).round() as usize;
                let bar = format!(
                    "{}{}",
                    "█".repeat(bar_len.min(20)),
                    "░".repeat(20_usize.saturating_sub(bar_len)),
                );
                lines.push(format!("- **{}** {} {:.1}%", lang, bar, pct));
            }
        }

        lines.push(String::new());
        lines.push(format!("*Scanned at {} · axar*", scan.scanned_at));

        lines.join("\n")
    }
}

// ============================================================================
// CSV Exporter
// ============================================================================

pub struct CsvExporter;

impl CsvExporter {
    pub fn export_projects(projects: &[ProjectExport]) -> String {
        let mut lines = Vec::new();
        lines.push("name,path,language,framework,files,lines,size_bytes,health,status,last_activity".to_string());

        for proj in projects {
            let fw = proj.framework.as_deref().unwrap_or("");
            lines.push(format!(
                "\"{}\",\"{}\",{},{},{},{},{},{},{},\"{}\"",
                escape_csv(&proj.name),
                escape_csv(&proj.path),
                proj.language,
                fw,
                proj.total_files,
                proj.total_lines,
                proj.total_size_bytes,
                proj.health_score,
                proj.status,
                proj.last_activity,
            ));
        }

        lines.join("\n")
    }

    pub fn export_languages(languages: &[LanguageExport]) -> String {
        let mut lines = Vec::new();
        lines.push("language,files,lines,percentage,color".to_string());

        for lang in languages {
            lines.push(format!(
                "{},{},{},{:.1},{}",
                lang.name, lang.files, lang.lines, lang.percentage, lang.color_hex,
            ));
        }

        lines.join("\n")
    }
}

// ============================================================================
// HTML Exporter
// ============================================================================

pub struct HtmlExporter;

impl HtmlExporter {
    pub fn export_profile(profile: &ProfileExport) -> String {
        let mut html = String::new();
        html.push_str("<!DOCTYPE html>\n<html lang=\"en\">\n<head>\n");
        html.push_str("  <meta charset=\"UTF-8\">\n");
        html.push_str("  <meta name=\"viewport\" content=\"width=device-width, initial-scale=1.0\">\n");
        html.push_str(&format!("  <title>{} - Developer Card</title>\n", escape_html(&profile.name)));
        html.push_str("  <style>\n");
        html.push_str("    * { margin: 0; padding: 0; box-sizing: border-box; }\n");
        html.push_str("    body { font-family: 'Inter', system-ui, sans-serif; background: #0D1117; color: #E6EDF3; }\n");
        html.push_str("    .card { max-width: 600px; margin: 2rem auto; padding: 2rem; border-radius: 16px;\n");
        html.push_str("            background: linear-gradient(135deg, #0D1117, #161B22);\n");
        html.push_str("            border: 1px solid rgba(0, 255, 163, 0.2); }\n");
        html.push_str("    .name { font-size: 1.5rem; font-weight: 700; }\n");
        html.push_str("    .title { color: #7D8590; font-size: 0.9rem; margin-top: 4px; }\n");
        html.push_str("    .stats { display: flex; gap: 2rem; margin: 1.5rem 0; }\n");
        html.push_str("    .stat-value { font-size: 1.5rem; font-weight: 700; color: #00FFA3; }\n");
        html.push_str("    .stat-label { font-size: 0.75rem; color: #7D8590; }\n");
        html.push_str("    .lang { margin: 0.5rem 0; }\n");
        html.push_str("    .lang-name { font-weight: 500; display: inline-block; width: 100px; }\n");
        html.push_str("    .bar-bg { display: inline-block; width: 250px; height: 8px; background: #21262D; border-radius: 4px; }\n");
        html.push_str("    .bar-fill { height: 100%; border-radius: 4px; }\n");
        html.push_str("    .footer { margin-top: 1.5rem; font-size: 0.75rem; color: #7D8590; }\n");
        html.push_str("  </style>\n</head>\n<body>\n");
        html.push_str("  <div class=\"card\">\n");
        html.push_str(&format!("    <div class=\"name\">{}</div>\n", escape_html(&profile.name)));
        html.push_str(&format!("    <div class=\"title\">{}</div>\n", escape_html(&profile.title)));

        // Stats
        html.push_str("    <div class=\"stats\">\n");
        let stats = [
            ("Projects", format!("{}", profile.total_projects)),
            ("Lines", format_number(profile.total_lines)),
            ("Score", format!("{:.0}", profile.overall_score)),
        ];
        for (label, value) in stats {
            html.push_str(&format!(
                "      <div><div class=\"stat-value\">{}</div><div class=\"stat-label\">{}</div></div>\n",
                value, label,
            ));
        }
        html.push_str("    </div>\n");

        // Languages
        for lang in &profile.languages {
            let width = format!("{:.1}%", lang.percentage);
            html.push_str(&format!(
                "    <div class=\"lang\"><span class=\"lang-name\">{}</span>\
                 <span class=\"bar-bg\"><span class=\"bar-fill\" \
                 style=\"width:{}; background:{}\"></span></span> {}</div>\n",
                lang.name, width, lang.color_hex, width,
            ));
        }

        html.push_str(&format!("    <div class=\"footer\">Generated {} · axar</div>\n", profile.generated_at));
        html.push_str("  </div>\n</body>\n</html>");

        html
    }
}

// ============================================================================
// Utility Functions
// ============================================================================

fn escape_json(s: &str) -> String {
    s.replace('\\', "\\\\")
        .replace('"', "\\\"")
        .replace('\n', "\\n")
        .replace('\r', "\\r")
        .replace('\t', "\\t")
}

fn escape_csv(s: &str) -> String {
    s.replace('"', "\"\"")
}

fn escape_html(s: &str) -> String {
    s.replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;")
        .replace('"', "&quot;")
}

fn format_number(n: u64) -> String {
    if n < 1000 { return n.to_string(); }
    if n < 1_000_000 { return format!("{:.1}K", n as f64 / 1000.0); }
    format!("{:.1}M", n as f64 / 1_000_000.0)
}

fn format_bytes(n: u64) -> String {
    if n < 1024 { return format!("{} B", n); }
    if n < 1024 * 1024 { return format!("{:.1} KB", n as f64 / 1024.0); }
    if n < 1024 * 1024 * 1024 { return format!("{:.1} MB", n as f64 / (1024.0 * 1024.0)); }
    format!("{:.1} GB", n as f64 / (1024.0 * 1024.0 * 1024.0))
}

// ============================================================================
// Tests
// ============================================================================

#[cfg(test)]
mod tests {
    use super::*;

    fn sample_profile() -> ProfileExport {
        ProfileExport {
            name: "Test Developer".into(),
            title: "Software Engineer".into(),
            total_projects: 10,
            total_lines: 50000,
            total_files: 300,
            overall_score: 85.0,
            diversity_score: 70.0,
            consistency_score: 90.0,
            quality_score: 80.0,
            languages: vec![
                LanguageExport { name: "Rust".into(), files: 100, lines: 20000, percentage: 40.0, color_hex: "#CE422B".into() },
                LanguageExport { name: "Python".into(), files: 80, lines: 15000, percentage: 30.0, color_hex: "#4B8BBE".into() },
                LanguageExport { name: "Go".into(), files: 50, lines: 10000, percentage: 20.0, color_hex: "#00ADD8".into() },
            ],
            specializations: vec!["Rust Developer".into(), "Backend Engineer".into()],
            frameworks: vec!["Tokio".into(), "Django".into()],
            fingerprint: "abc123def456".into(),
            generated_at: "2024-01-01 12:00".into(),
        }
    }

    #[test]
    fn test_json_export() {
        let profile = sample_profile();
        let json = JsonExporter::export_profile(&profile);
        assert!(json.contains("Test Developer"));
        assert!(json.contains("\"total_lines\": 50000"));
        assert!(json.contains("Rust"));
    }

    #[test]
    fn test_markdown_export() {
        let profile = sample_profile();
        let md = MarkdownExporter::export_profile(&profile);
        assert!(md.contains("# Test Developer"));
        assert!(md.contains("**Software Engineer**"));
        assert!(md.contains("█"));
    }

    #[test]
    fn test_csv_export() {
        let langs = vec![
            LanguageExport { name: "Rust".into(), files: 100, lines: 20000, percentage: 40.0, color_hex: "#CE422B".into() },
        ];
        let csv = CsvExporter::export_languages(&langs);
        assert!(csv.contains("language,files,lines"));
        assert!(csv.contains("Rust,100,20000"));
    }

    #[test]
    fn test_html_export() {
        let profile = sample_profile();
        let html = HtmlExporter::export_profile(&profile);
        assert!(html.contains("<!DOCTYPE html>"));
        assert!(html.contains("Test Developer"));
        assert!(html.contains("#00FFA3"));
    }

    #[test]
    fn test_export_format() {
        assert_eq!(ExportFormat::Json.extension(), "json");
        assert_eq!(ExportFormat::Svg.mime_type(), "image/svg+xml");
        assert_eq!(ExportFormat::from_extension("md"), Some(ExportFormat::Markdown));
        assert_eq!(ExportFormat::from_extension("xyz"), None);
    }

    #[test]
    fn test_escape_functions() {
        assert_eq!(escape_json("he\"llo"), "he\\\"llo");
        assert_eq!(escape_html("<b>test</b>"), "&lt;b&gt;test&lt;/b&gt;");
        assert_eq!(escape_csv("a\"b"), "a\"\"b");
    }

    #[test]
    fn test_format_functions() {
        assert_eq!(format_number(500), "500");
        assert_eq!(format_number(1500), "1.5K");
        assert_eq!(format_bytes(1024), "1.0 KB");
    }
}

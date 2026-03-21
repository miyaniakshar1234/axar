use std::fs::File;
use std::io::Write;
use std::path::Path;
use serde_json::json;

/// Developer Identity Card Generator matching Developercard_&_Visualdesign.md
/// Fuses local Python telemetry limits with Rust UI outputs (JSON, PNG, SVG).

pub struct EliteDeveloperCard {
    pub username: String,
    pub title: String,
    pub level: u32,
    pub primary_language: String,
    pub total_lines: u64,
    pub elite_score: f32,
}

impl EliteDeveloperCard {
    pub fn new(username: &str, title: &str) -> Self {
        EliteDeveloperCard {
            username: username.to_string(),
            title: title.to_string(),
            level: 1,
            primary_language: "Rust".to_string(),
            total_lines: 0,
            elite_score: 0.0,
        }
    }

    /// Renders the internal Ratatui visual states into an actionable JSON payload
    pub fn export_json(&self, path: &Path) -> Result<(), std::io::Error> {
        let payload = json!({
            "identity": {
                "handle": self.username,
                "title": self.title,
                "level": self.level
            },
            "metrics": {
                "top_language": self.primary_language,
                "lines_contributed": self.total_lines,
                "axar_elite_rating": self.elite_score
            },
            "generated_at": chrono::Utc::now().to_rfc3339()
        });

        let mut file = File::create(path)?;
        file.write_all(payload.to_string().as_bytes())?;
        Ok(())
    }

    /// Compiles a standalone SVG representing the cinematic TUI export
    pub fn export_svg(&self, path: &Path) -> Result<(), std::io::Error> {
        let svg_data = format!(
            r##"<svg xmlns="http://www.w3.org/2000/svg" width="600" height="300" rx="15" fill="#0A0A0A">
                <rect width="100%" height="100%" fill="#0A0A0A" rx="15"/>
                <text x="30" y="50" font-family="monospace" font-size="24" fill="#00FF9D" font-weight="bold">{}</text>
                <text x="30" y="80" font-family="monospace" font-size="16" fill="#A0A0A0">{} - Lvl {}</text>
                
                <rect x="30" y="120" width="540" height="2" fill="#333333"/>
                
                <text x="30" y="160" font-family="monospace" font-size="14" fill="#FFFFFF">Primary Stack: {}</text>
                <text x="30" y="190" font-family="monospace" font-size="14" fill="#FFFFFF">Code Volume: {} LOC</text>
                <text x="30" y="220" font-family="monospace" font-size="14" fill="#FFFFFF">AXAR Elite Rating: {:.2}</text>
                
                <circle cx="500" cy="180" r="40" fill="none" stroke="#BB86FC" stroke-width="6"/>
                <text x="500" y="185" font-family="monospace" font-size="20" fill="#BB86FC" text-anchor="middle">Elite</text>
            </svg>"##,
            self.username, self.title, self.level, self.primary_language, self.total_lines, self.elite_score
        );

        let mut file = File::create(path)?;
        file.write_all(svg_data.as_bytes())?;
        Ok(())
    }
}

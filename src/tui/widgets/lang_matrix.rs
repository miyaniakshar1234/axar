use ratatui::style::Color;

/// Language Identity Matrix
/// Defines the fixed atmospheric colors for various programming languages
/// as specified in the AXAR Visual Design (Section 2.2).
pub struct LanguageIdentity;

impl LanguageIdentity {
    pub fn get_color(lang: &str) -> Color {
        match lang {
            "Rust" => Color::Rgb(222, 165, 132), // Burnt Orange
            "TypeScript" | "JavaScript" => Color::Rgb(49, 120, 198), // Royal Blue
            "Go" => Color::Rgb(0, 173, 216), // Cyan
            "Python" => Color::Rgb(55, 118, 171), // Steel Blue
            "Zig" => Color::Rgb(247, 164, 29), // Amber
            _ => Color::Rgb(100, 100, 100), // Neutral Gray
        }
    }

    pub fn get_icon(lang: &str) -> &'static str {
        match lang {
            "Rust" => "🦀",
            "TypeScript" | "JavaScript" => "",
            "Go" => "󰟓",
            "Python" => "",
            "Zig" => "",
            _ => "󰈚",
        }
    }
}

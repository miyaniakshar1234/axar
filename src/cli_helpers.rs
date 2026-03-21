// ============================================================================
// AXAR Rust CLI Helpers — Terminal output formatting and progress tracking
// From PRD.md: "Rich CLI experience with formatted output and progress bars"
// the character of your code. the character of you.
// ============================================================================

use std::collections::HashMap;
use std::time::{Duration, Instant};

/// Terminal color codes for CLI output
pub struct TermColor;

impl TermColor {
    pub const RESET: &'static str = "\x1b[0m";
    pub const BOLD: &'static str = "\x1b[1m";
    pub const DIM: &'static str = "\x1b[2m";
    pub const ITALIC: &'static str = "\x1b[3m";
    pub const UNDERLINE: &'static str = "\x1b[4m";
    pub const RED: &'static str = "\x1b[31m";
    pub const GREEN: &'static str = "\x1b[32m";
    pub const YELLOW: &'static str = "\x1b[33m";
    pub const BLUE: &'static str = "\x1b[34m";
    pub const MAGENTA: &'static str = "\x1b[35m";
    pub const CYAN: &'static str = "\x1b[36m";
    pub const WHITE: &'static str = "\x1b[37m";
    pub const BG_RED: &'static str = "\x1b[41m";
    pub const BG_GREEN: &'static str = "\x1b[42m";
    pub const BG_YELLOW: &'static str = "\x1b[43m";
    pub const BG_BLUE: &'static str = "\x1b[44m";

    pub fn colorize(text: &str, color: &str) -> String {
        format!("{}{}{}", color, text, Self::RESET)
    }

    pub fn bold(text: &str) -> String { Self::colorize(text, Self::BOLD) }
    pub fn red(text: &str) -> String { Self::colorize(text, Self::RED) }
    pub fn green(text: &str) -> String { Self::colorize(text, Self::GREEN) }
    pub fn yellow(text: &str) -> String { Self::colorize(text, Self::YELLOW) }
    pub fn blue(text: &str) -> String { Self::colorize(text, Self::BLUE) }
    pub fn cyan(text: &str) -> String { Self::colorize(text, Self::CYAN) }
    pub fn dim(text: &str) -> String { Self::colorize(text, Self::DIM) }
}

/// Progress bar for CLI operations
#[derive(Debug)]
pub struct ProgressBar {
    pub total: u64,
    pub current: u64,
    pub width: usize,
    pub label: String,
    pub fill_char: char,
    pub empty_char: char,
    pub started_at: Instant,
    pub show_percentage: bool,
    pub show_eta: bool,
}

impl ProgressBar {
    pub fn new(total: u64, label: &str) -> Self {
        Self {
            total,
            current: 0,
            width: 40,
            label: label.to_string(),
            fill_char: '█',
            empty_char: '░',
            started_at: Instant::now(),
            show_percentage: true,
            show_eta: true,
        }
    }

    pub fn advance(&mut self, amount: u64) {
        self.current = (self.current + amount).min(self.total);
    }

    pub fn set(&mut self, value: u64) {
        self.current = value.min(self.total);
    }

    pub fn fraction(&self) -> f64 {
        if self.total == 0 { return 0.0; }
        self.current as f64 / self.total as f64
    }

    pub fn percentage(&self) -> f64 {
        self.fraction() * 100.0
    }

    pub fn eta(&self) -> Duration {
        let elapsed = self.started_at.elapsed();
        let frac = self.fraction();
        if frac <= 0.0 { return Duration::from_secs(0); }
        let total_est = elapsed.as_secs_f64() / frac;
        let remaining = total_est - elapsed.as_secs_f64();
        Duration::from_secs_f64(remaining.max(0.0))
    }

    pub fn elapsed(&self) -> Duration {
        self.started_at.elapsed()
    }

    pub fn is_complete(&self) -> bool {
        self.current >= self.total
    }

    pub fn render(&self) -> String {
        let filled = (self.fraction() * self.width as f64) as usize;
        let empty = self.width - filled;
        let bar: String = std::iter::repeat(self.fill_char).take(filled)
            .chain(std::iter::repeat(self.empty_char).take(empty))
            .collect();

        let mut parts = vec![format!("{} [{}]", self.label, bar)];
        if self.show_percentage {
            parts.push(format!("{:.1}%", self.percentage()));
        }
        if self.show_eta && !self.is_complete() {
            parts.push(format!("ETA: {:.0?}", self.eta()));
        }
        parts.join(" ")
    }
}

/// Spinner for indeterminate progress
pub struct Spinner {
    pub frames: Vec<&'static str>,
    pub frame_idx: usize,
    pub label: String,
    pub started_at: Instant,
}

impl Spinner {
    pub fn new(label: &str) -> Self {
        Self {
            frames: vec!["⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏"],
            frame_idx: 0,
            label: label.to_string(),
            started_at: Instant::now(),
        }
    }

    pub fn tick(&mut self) -> &str {
        let frame = self.frames[self.frame_idx % self.frames.len()];
        self.frame_idx += 1;
        frame
    }

    pub fn render(&mut self) -> String {
        let frame = self.tick();
        format!("{} {}", frame, self.label)
    }
}

/// Table formatter for CLI output
pub struct TableFormatter {
    pub headers: Vec<String>,
    pub rows: Vec<Vec<String>>,
    pub alignments: Vec<Alignment>,
}

#[derive(Clone, Copy)]
pub enum Alignment {
    Left,
    Right,
    Center,
}

impl TableFormatter {
    pub fn new(headers: Vec<&str>) -> Self {
        let len = headers.len();
        Self {
            headers: headers.into_iter().map(|h| h.to_string()).collect(),
            rows: Vec::new(),
            alignments: vec![Alignment::Left; len],
        }
    }

    pub fn add_row(&mut self, row: Vec<&str>) {
        self.rows.push(row.into_iter().map(|c| c.to_string()).collect());
    }

    fn column_widths(&self) -> Vec<usize> {
        let mut widths: Vec<usize> = self.headers.iter().map(|h| h.len()).collect();
        for row in &self.rows {
            for (i, cell) in row.iter().enumerate() {
                if i < widths.len() {
                    widths[i] = widths[i].max(cell.len());
                }
            }
        }
        widths
    }

    pub fn render(&self) -> String {
        let widths = self.column_widths();
        let mut lines = Vec::new();

        // Header
        let header: Vec<String> = self.headers.iter().enumerate()
            .map(|(i, h)| format!("{:width$}", h, width = widths.get(i).copied().unwrap_or(0)))
            .collect();
        lines.push(format!("  {}", header.join("  ")));

        // Separator
        let sep: Vec<String> = widths.iter().map(|w| "─".repeat(*w)).collect();
        lines.push(format!("  {}", sep.join("──")));

        // Rows
        for row in &self.rows {
            let cells: Vec<String> = row.iter().enumerate()
                .map(|(i, c)| format!("{:width$}", c, width = widths.get(i).copied().unwrap_or(0)))
                .collect();
            lines.push(format!("  {}", cells.join("  ")));
        }

        lines.join("\n")
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_term_color() {
        let colored = TermColor::red("error");
        assert!(colored.contains("\x1b[31m"));
        assert!(colored.contains("\x1b[0m"));

        let bold = TermColor::bold("title");
        assert!(bold.contains("\x1b[1m"));
    }

    #[test]
    fn test_progress_bar() {
        let mut pb = ProgressBar::new(100, "Loading");
        assert_eq!(pb.percentage(), 0.0);
        assert!(!pb.is_complete());

        pb.advance(50);
        assert_eq!(pb.percentage(), 50.0);

        pb.set(100);
        assert!(pb.is_complete());
        assert_eq!(pb.percentage(), 100.0);
    }

    #[test]
    fn test_progress_render() {
        let mut pb = ProgressBar::new(100, "Test");
        pb.set(50);
        let rendered = pb.render();
        assert!(rendered.contains("Test"));
        assert!(rendered.contains("50.0%"));
    }

    #[test]
    fn test_spinner() {
        let mut spinner = Spinner::new("Loading");
        let frame1 = spinner.tick().to_string();
        let frame2 = spinner.tick().to_string();
        assert_ne!(frame1, frame2);
    }

    #[test]
    fn test_table() {
        let mut table = TableFormatter::new(vec!["Name", "Value"]);
        table.add_row(vec!["a", "1"]);
        table.add_row(vec!["b", "2"]);
        let rendered = table.render();
        assert!(rendered.contains("Name"));
        assert!(rendered.contains("a"));
        assert!(rendered.contains("2"));
    }
}

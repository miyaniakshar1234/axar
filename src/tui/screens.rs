// ============================================================================
// AXAR Rust TUI Screens — Dashboard, project list, and health views
// From Developercard_&_Visualdesign.md: "Terminal-native aesthetics"
// the character of your code. the character of you.
// ============================================================================

use std::collections::HashMap;

// ============================================================================
// Widget trait and layout system
// ============================================================================

/// A renderable widget in the TUI
pub trait Widget {
    /// Render the widget into a buffer
    fn render(&self, area: Rect, buf: &mut Buffer);
    /// Minimum size required by this widget
    fn min_size(&self) -> (u16, u16) { (1, 1) }
}

/// A rectangular area on the screen
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Rect {
    pub x: u16,
    pub y: u16,
    pub width: u16,
    pub height: u16,
}

impl Rect {
    pub fn new(x: u16, y: u16, width: u16, height: u16) -> Self {
        Self { x, y, width, height }
    }

    pub fn inner(&self, margin: u16) -> Self {
        Self {
            x: self.x + margin,
            y: self.y + margin,
            width: self.width.saturating_sub(margin * 2),
            height: self.height.saturating_sub(margin * 2),
        }
    }

    pub fn right(&self) -> u16 { self.x + self.width }
    pub fn bottom(&self) -> u16 { self.y + self.height }
    pub fn area(&self) -> u32 { self.width as u32 * self.height as u32 }

    /// Split horizontally into N equal parts
    pub fn split_horizontal(&self, n: u16) -> Vec<Rect> {
        let w = self.width / n;
        let remainder = self.width % n;
        (0..n).map(|i| {
            let extra = if i < remainder { 1 } else { 0 };
            Rect {
                x: self.x + i * w + i.min(remainder),
                y: self.y,
                width: w + extra,
                height: self.height,
            }
        }).collect()
    }

    /// Split vertically into N equal parts
    pub fn split_vertical(&self, n: u16) -> Vec<Rect> {
        let h = self.height / n;
        let remainder = self.height % n;
        (0..n).map(|i| {
            let extra = if i < remainder { 1 } else { 0 };
            Rect {
                x: self.x,
                y: self.y + i * h + i.min(remainder),
                width: self.width,
                height: h + extra,
            }
        }).collect()
    }

    /// Split into a left panel and a main area
    pub fn split_sidebar(&self, sidebar_width: u16) -> (Rect, Rect) {
        let sidebar = Rect::new(self.x, self.y, sidebar_width, self.height);
        let main = Rect::new(
            self.x + sidebar_width,
            self.y,
            self.width.saturating_sub(sidebar_width),
            self.height,
        );
        (sidebar, main)
    }
}

/// Character buffer for rendering
#[derive(Debug, Clone)]
pub struct Buffer {
    pub width: u16,
    pub height: u16,
    pub cells: Vec<Cell>,
}

#[derive(Debug, Clone)]
pub struct Cell {
    pub ch: char,
    pub fg: Color,
    pub bg: Color,
    pub bold: bool,
    pub dim: bool,
    pub italic: bool,
}

impl Default for Cell {
    fn default() -> Self {
        Self {
            ch: ' ',
            fg: Color::Default,
            bg: Color::Default,
            bold: false,
            dim: false,
            italic: false,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Color {
    Default,
    Rgb(u8, u8, u8),
    Indexed(u8),
}

impl Buffer {
    pub fn new(width: u16, height: u16) -> Self {
        let cells = vec![Cell::default(); width as usize * height as usize];
        Self { width, height, cells }
    }

    pub fn set(&mut self, x: u16, y: u16, ch: char, fg: Color, bg: Color) {
        if x < self.width && y < self.height {
            let idx = y as usize * self.width as usize + x as usize;
            if idx < self.cells.len() {
                self.cells[idx].ch = ch;
                self.cells[idx].fg = fg;
                self.cells[idx].bg = bg;
            }
        }
    }

    pub fn set_string(&mut self, x: u16, y: u16, s: &str, fg: Color, bg: Color) {
        for (i, ch) in s.chars().enumerate() {
            self.set(x + i as u16, y, ch, fg, bg);
        }
    }

    pub fn set_bold(&mut self, x: u16, y: u16, s: &str, fg: Color) {
        for (i, ch) in s.chars().enumerate() {
            let cx = x + i as u16;
            if cx < self.width && y < self.height {
                let idx = y as usize * self.width as usize + cx as usize;
                if idx < self.cells.len() {
                    self.cells[idx].ch = ch;
                    self.cells[idx].fg = fg;
                    self.cells[idx].bold = true;
                }
            }
        }
    }

    pub fn fill_rect(&mut self, rect: Rect, ch: char, fg: Color, bg: Color) {
        for y in rect.y..rect.bottom().min(self.height) {
            for x in rect.x..rect.right().min(self.width) {
                self.set(x, y, ch, fg, bg);
            }
        }
    }

    pub fn clear(&mut self) {
        for cell in &mut self.cells {
            *cell = Cell::default();
        }
    }
}

// ============================================================================
// Box drawing widget
// ============================================================================

pub struct BorderWidget {
    pub title: String,
    pub style: BorderStyle,
    pub fg: Color,
}

#[derive(Debug, Clone, Copy)]
pub enum BorderStyle {
    Rounded,
    Single,
    Double,
    Heavy,
    Ascii,
}

impl BorderStyle {
    pub fn chars(&self) -> BorderChars {
        match self {
            Self::Rounded => BorderChars { tl: '╭', tr: '╮', bl: '╰', br: '╯', h: '─', v: '│' },
            Self::Single => BorderChars { tl: '┌', tr: '┐', bl: '└', br: '┘', h: '─', v: '│' },
            Self::Double => BorderChars { tl: '╔', tr: '╗', bl: '╚', br: '╝', h: '═', v: '║' },
            Self::Heavy => BorderChars { tl: '┏', tr: '┓', bl: '┗', br: '┛', h: '━', v: '┃' },
            Self::Ascii => BorderChars { tl: '+', tr: '+', bl: '+', br: '+', h: '-', v: '|' },
        }
    }
}

pub struct BorderChars {
    pub tl: char, pub tr: char, pub bl: char, pub br: char,
    pub h: char, pub v: char,
}

impl Widget for BorderWidget {
    fn render(&self, area: Rect, buf: &mut Buffer) {
        let c = self.style.chars();
        let fg = self.fg;
        let bg = Color::Default;

        // Top border
        buf.set(area.x, area.y, c.tl, fg, bg);
        for x in (area.x + 1)..area.right().saturating_sub(1) {
            buf.set(x, area.y, c.h, fg, bg);
        }
        buf.set(area.right().saturating_sub(1), area.y, c.tr, fg, bg);

        // Title
        if !self.title.is_empty() && area.width > 4 {
            let title = format!(" {} ", self.title);
            let tx = area.x + (area.width.saturating_sub(title.len() as u16)) / 2;
            buf.set_bold(tx, area.y, &title, fg);
        }

        // Sides
        for y in (area.y + 1)..area.bottom().saturating_sub(1) {
            buf.set(area.x, y, c.v, fg, bg);
            buf.set(area.right().saturating_sub(1), y, c.v, fg, bg);
        }

        // Bottom border
        buf.set(area.x, area.bottom().saturating_sub(1), c.bl, fg, bg);
        for x in (area.x + 1)..area.right().saturating_sub(1) {
            buf.set(x, area.bottom().saturating_sub(1), c.h, fg, bg);
        }
        buf.set(area.right().saturating_sub(1), area.bottom().saturating_sub(1), c.br, fg, bg);
    }
}

// ============================================================================
// Bar chart widget
// ============================================================================

pub struct BarChart {
    pub data: Vec<BarData>,
    pub max_value: f64,
    pub bar_width: u16,
    pub bar_gap: u16,
    pub show_values: bool,
}

pub struct BarData {
    pub label: String,
    pub value: f64,
    pub color: Color,
}

impl Widget for BarChart {
    fn render(&self, area: Rect, buf: &mut Buffer) {
        let max = if self.max_value > 0.0 { self.max_value }
                  else { self.data.iter().map(|d| d.value).fold(0.0_f64, f64::max) };

        if max <= 0.0 { return; }

        let chart_height = area.height.saturating_sub(2); // Room for labels
        let total_bar_width = self.bar_width + self.bar_gap;

        for (i, bar) in self.data.iter().enumerate() {
            let bx = area.x + (i as u16 * total_bar_width);
            if bx + self.bar_width > area.right() { break; }

            let bar_height = ((bar.value / max) * chart_height as f64).round() as u16;
            let bar_height = bar_height.min(chart_height);

            // Draw bar
            for h in 0..bar_height {
                let y = area.y + chart_height - h - 1;
                for w in 0..self.bar_width {
                    buf.set(bx + w, y, '█', bar.color, Color::Default);
                }
            }

            // Draw label
            let label = if bar.label.len() > self.bar_width as usize {
                &bar.label[..self.bar_width as usize]
            } else {
                &bar.label
            };
            buf.set_string(bx, area.y + chart_height, label, Color::Default, Color::Default);

            // Draw value
            if self.show_values && bar_height > 0 {
                let val_str = format!("{}", bar.value as u64);
                let val_x = bx + (self.bar_width.saturating_sub(val_str.len() as u16)) / 2;
                let val_y = area.y + chart_height - bar_height;
                if val_y > area.y {
                    buf.set_string(val_x, val_y.saturating_sub(1), &val_str, bar.color, Color::Default);
                }
            }
        }
    }
}

// ============================================================================
// Horizontal gauge widget
// ============================================================================

pub struct Gauge {
    pub label: String,
    pub value: f64,      // 0.0 - 1.0
    pub fill_char: char,
    pub empty_char: char,
    pub color: Color,
    pub show_percentage: bool,
}

impl Default for Gauge {
    fn default() -> Self {
        Self {
            label: String::new(),
            value: 0.0,
            fill_char: '█',
            empty_char: '░',
            color: Color::Rgb(0, 255, 163),
            show_percentage: true,
        }
    }
}

impl Widget for Gauge {
    fn render(&self, area: Rect, buf: &mut Buffer) {
        if area.width < 2 { return; }

        // Label
        let label_width = if self.label.is_empty() { 0 } else { self.label.len() as u16 + 1 };
        if label_width > 0 {
            buf.set_string(area.x, area.y, &self.label, Color::Default, Color::Default);
        }

        // Percentage text
        let pct_text = if self.show_percentage {
            format!(" {:>3}%", (self.value * 100.0).round() as u8)
        } else {
            String::new()
        };
        let pct_width = pct_text.len() as u16;

        // Bar
        let bar_start = area.x + label_width;
        let bar_width = area.width.saturating_sub(label_width + pct_width);
        let fill_width = ((self.value * bar_width as f64).round() as u16).min(bar_width);

        for x in 0..fill_width {
            buf.set(bar_start + x, area.y, self.fill_char, self.color, Color::Default);
        }
        for x in fill_width..bar_width {
            buf.set(bar_start + x, area.y, self.empty_char, Color::Rgb(60, 60, 60), Color::Default);
        }

        // Percentage
        if !pct_text.is_empty() {
            buf.set_string(bar_start + bar_width, area.y, &pct_text, self.color, Color::Default);
        }
    }
}

// ============================================================================
// Key-value list widget
// ============================================================================

pub struct KeyValueList {
    pub items: Vec<(String, String, Color)>,
    pub key_width: u16,
    pub separator: String,
}

impl Widget for KeyValueList {
    fn render(&self, area: Rect, buf: &mut Buffer) {
        for (i, (key, value, color)) in self.items.iter().enumerate() {
            let y = area.y + i as u16;
            if y >= area.bottom() { break; }

            // Key (dim)
            let key_display = if key.len() > self.key_width as usize {
                format!("{}…", &key[..self.key_width as usize - 1])
            } else {
                format!("{:width$}", key, width = self.key_width as usize)
            };
            buf.set_string(area.x, y, &key_display, Color::Rgb(125, 133, 144), Color::Default);

            // Separator
            let sep_x = area.x + self.key_width;
            buf.set_string(sep_x, y, &self.separator, Color::Rgb(60, 60, 60), Color::Default);

            // Value
            let val_x = sep_x + self.separator.len() as u16;
            buf.set_string(val_x, y, value, *color, Color::Default);
        }
    }
}

// ============================================================================
// Status indicator widget (colored dot + text)
// ============================================================================

pub struct StatusIndicator {
    pub label: String,
    pub status: Status,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Status {
    Online,
    Warning,
    Error,
    Info,
    Offline,
}

impl Status {
    pub fn color(&self) -> Color {
        match self {
            Self::Online => Color::Rgb(0, 255, 163),
            Self::Warning => Color::Rgb(255, 166, 0),
            Self::Error => Color::Rgb(255, 85, 85),
            Self::Info => Color::Rgb(0, 200, 255),
            Self::Offline => Color::Rgb(100, 100, 100),
        }
    }

    pub fn icon(&self) -> char {
        match self {
            Self::Online => '●',
            Self::Warning => '◆',
            Self::Error => '✖',
            Self::Info => 'ℹ',
            Self::Offline => '○',
        }
    }
}

impl Widget for StatusIndicator {
    fn render(&self, area: Rect, buf: &mut Buffer) {
        buf.set(area.x, area.y, self.status.icon(), self.status.color(), Color::Default);
        if area.width > 2 {
            buf.set_string(area.x + 2, area.y, &self.label, Color::Default, Color::Default);
        }
    }
}

// ============================================================================
// Dashboard screen composition
// ============================================================================

pub struct DashboardScreen {
    pub project_count: u32,
    pub active_projects: u32,
    pub total_lines: u64,
    pub disk_used_pct: f64,
    pub health_avg: u8,
    pub languages: Vec<(String, u64, Color)>,
    pub recent_activity: Vec<String>,
    pub runtime_statuses: Vec<(String, Status)>,
}

impl DashboardScreen {
    pub fn render(&self, area: Rect, buf: &mut Buffer) {
        // Layout: 2 columns
        let cols = area.split_horizontal(2);

        // Left column: Overview + Languages
        let left_rows = cols[0].split_vertical(2);
        self.render_overview(left_rows[0].inner(1), buf);
        self.render_languages(left_rows[1].inner(1), buf);

        // Right column: Activity + Runtimes
        let right_rows = cols[1].split_vertical(2);
        self.render_activity(right_rows[0].inner(1), buf);
        self.render_runtimes(right_rows[1].inner(1), buf);
    }

    fn render_overview(&self, area: Rect, buf: &mut Buffer) {
        let border = BorderWidget {
            title: "Overview".into(),
            style: BorderStyle::Rounded,
            fg: Color::Rgb(0, 255, 163),
        };
        border.render(area, buf);

        let inner = area.inner(1);
        let items = vec![
            ("Projects".into(), format!("{}", self.project_count), Color::Rgb(0, 255, 163)),
            ("Active".into(), format!("{}", self.active_projects), Color::Rgb(0, 200, 255)),
            ("Total Lines".into(), format_number(self.total_lines), Color::Rgb(230, 237, 243)),
            ("Health Avg".into(), format!("{}%", self.health_avg), health_color(self.health_avg)),
            ("Disk Used".into(), format!("{:.1}%", self.disk_used_pct), Color::Rgb(255, 166, 0)),
        ];

        let kv = KeyValueList {
            items,
            key_width: 12,
            separator: " │ ".into(),
        };
        kv.render(inner, buf);
    }

    fn render_languages(&self, area: Rect, buf: &mut Buffer) {
        let border = BorderWidget {
            title: "Languages".into(),
            style: BorderStyle::Rounded,
            fg: Color::Rgb(0, 200, 255),
        };
        border.render(area, buf);

        let inner = area.inner(1);
        let total: u64 = self.languages.iter().map(|(_, lines, _)| lines).sum();

        for (i, (name, lines, color)) in self.languages.iter().enumerate() {
            let y = inner.y + i as u16;
            if y >= inner.bottom() { break; }

            let pct = if total > 0 { *lines as f64 / total as f64 } else { 0.0 };

            // Name
            buf.set_string(inner.x, y, name, *color, Color::Default);

            // Bar
            let bar_start = inner.x + 14;
            let bar_width = inner.width.saturating_sub(24);
            let fill = (pct * bar_width as f64).round() as u16;
            for x in 0..fill {
                buf.set(bar_start + x, y, '█', *color, Color::Default);
            }
            for x in fill..bar_width {
                buf.set(bar_start + x, y, '░', Color::Rgb(40, 40, 40), Color::Default);
            }

            // Percentage
            let pct_str = format!(" {:>5.1}%", pct * 100.0);
            buf.set_string(bar_start + bar_width, y, &pct_str, Color::Rgb(125, 133, 144), Color::Default);
        }
    }

    fn render_activity(&self, area: Rect, buf: &mut Buffer) {
        let border = BorderWidget {
            title: "Recent Activity".into(),
            style: BorderStyle::Rounded,
            fg: Color::Rgb(255, 166, 0),
        };
        border.render(area, buf);

        let inner = area.inner(1);
        for (i, activity) in self.recent_activity.iter().enumerate() {
            let y = inner.y + i as u16;
            if y >= inner.bottom() { break; }
            buf.set_string(inner.x, y, activity, Color::Rgb(200, 200, 200), Color::Default);
        }
    }

    fn render_runtimes(&self, area: Rect, buf: &mut Buffer) {
        let border = BorderWidget {
            title: "Runtime Status".into(),
            style: BorderStyle::Rounded,
            fg: Color::Rgb(110, 74, 126),
        };
        border.render(area, buf);

        let inner = area.inner(1);
        for (i, (name, status)) in self.runtime_statuses.iter().enumerate() {
            let y = inner.y + i as u16;
            if y >= inner.bottom() { break; }

            let indicator = StatusIndicator {
                label: name.clone(),
                status: status.clone(),
            };
            indicator.render(Rect::new(inner.x, y, inner.width, 1), buf);
        }
    }
}

// ============================================================================
// Utility functions
// ============================================================================

fn format_number(n: u64) -> String {
    if n < 1000 { return n.to_string(); }
    if n < 1_000_000 { return format!("{:.1}K", n as f64 / 1000.0); }
    format!("{:.1}M", n as f64 / 1_000_000.0)
}

fn health_color(score: u8) -> Color {
    if score >= 80 { Color::Rgb(0, 255, 163) }
    else if score >= 60 { Color::Rgb(0, 200, 255) }
    else if score >= 40 { Color::Rgb(255, 166, 0) }
    else { Color::Rgb(255, 85, 85) }
}

// ============================================================================
// Tests
// ============================================================================

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_rect_inner() {
        let r = Rect::new(0, 0, 20, 10);
        let inner = r.inner(1);
        assert_eq!(inner.x, 1);
        assert_eq!(inner.y, 1);
        assert_eq!(inner.width, 18);
        assert_eq!(inner.height, 8);
    }

    #[test]
    fn test_rect_split_horizontal() {
        let r = Rect::new(0, 0, 20, 10);
        let cols = r.split_horizontal(2);
        assert_eq!(cols.len(), 2);
        assert_eq!(cols[0].width, 10);
        assert_eq!(cols[1].width, 10);
    }

    #[test]
    fn test_rect_split_vertical() {
        let r = Rect::new(0, 0, 20, 10);
        let rows = r.split_vertical(2);
        assert_eq!(rows.len(), 2);
        assert_eq!(rows[0].height, 5);
        assert_eq!(rows[1].height, 5);
    }

    #[test]
    fn test_buffer_set() {
        let mut buf = Buffer::new(10, 5);
        buf.set(0, 0, 'A', Color::Default, Color::Default);
        assert_eq!(buf.cells[0].ch, 'A');
    }

    #[test]
    fn test_buffer_set_string() {
        let mut buf = Buffer::new(20, 5);
        buf.set_string(0, 0, "Hello", Color::Default, Color::Default);
        assert_eq!(buf.cells[0].ch, 'H');
        assert_eq!(buf.cells[4].ch, 'o');
    }

    #[test]
    fn test_format_number() {
        assert_eq!(format_number(500), "500");
        assert_eq!(format_number(1500), "1.5K");
        assert_eq!(format_number(1_500_000), "1.5M");
    }

    #[test]
    fn test_health_color() {
        assert_eq!(health_color(90), Color::Rgb(0, 255, 163));
        assert_eq!(health_color(50), Color::Rgb(255, 166, 0));
    }

    #[test]
    fn test_status_icon() {
        assert_eq!(Status::Online.icon(), '●');
        assert_eq!(Status::Error.icon(), '✖');
    }

    #[test]
    fn test_gauge_default() {
        let g = Gauge::default();
        assert_eq!(g.value, 0.0);
        assert_eq!(g.fill_char, '█');
    }
}

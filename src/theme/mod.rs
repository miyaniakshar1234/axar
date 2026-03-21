// ============================================================================
// AXAR Theme System — Semantic color architecture
// Implements the visual design from Developercard_&_Visualdesign.md
// the character of your code. the character of you.
// ============================================================================

/// Terminal color capability levels
/// From Developercard_&_Visualdesign.md: "Capability-Aware Rendering"
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub enum ColorCapability {
    /// No color support (raw text, piping)
    NoColor,
    /// Basic 16 ANSI colors
    Basic16,
    /// Extended 256-color palette
    Extended256,
    /// Full 24-bit true color (16.7M colors)
    TrueColor,
}

impl ColorCapability {
    /// Detect terminal color capability from environment
    pub fn detect() -> Self {
        // Check NO_COLOR convention first (https://no-color.org/)
        if std::env::var("NO_COLOR").is_ok() {
            return Self::NoColor;
        }

        // Check COLORTERM for true color
        if let Ok(ct) = std::env::var("COLORTERM") {
            if ct == "truecolor" || ct == "24bit" {
                return Self::TrueColor;
            }
        }

        // Check TERM for 256 color support
        if let Ok(term) = std::env::var("TERM") {
            if term.contains("256color") || term.contains("256colour") {
                return Self::Extended256;
            }
            if term == "dumb" || term == "unknown" {
                return Self::NoColor;
            }
        }

        // Default: basic 16 colors (safe assumption for modern terminals)
        Self::Basic16
    }

    /// Whether this capability supports RGB colors
    pub fn supports_rgb(&self) -> bool {
        matches!(self, Self::TrueColor)
    }

    /// Whether this capability supports any color
    pub fn supports_color(&self) -> bool {
        !matches!(self, Self::NoColor)
    }
}

/// RGB color (24-bit)
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Rgb {
    pub r: u8,
    pub g: u8,
    pub b: u8,
}

impl Rgb {
    pub const fn new(r: u8, g: u8, b: u8) -> Self {
        Self { r, g, b }
    }

    /// Parse from hex string like "#FF4D6D" or "FF4D6D"
    pub fn from_hex(hex: &str) -> Option<Self> {
        let hex = hex.trim_start_matches('#');
        if hex.len() != 6 {
            return None;
        }
        let r = u8::from_str_radix(&hex[0..2], 16).ok()?;
        let g = u8::from_str_radix(&hex[2..4], 16).ok()?;
        let b = u8::from_str_radix(&hex[4..6], 16).ok()?;
        Some(Self { r, g, b })
    }

    /// Convert to hex string
    pub fn to_hex(&self) -> String {
        format!("#{:02X}{:02X}{:02X}", self.r, self.g, self.b)
    }

    /// Convert to nearest ANSI 256-color index
    pub fn to_ansi256(&self) -> u8 {
        // If it's a grayscale color
        if self.r == self.g && self.g == self.b {
            if self.r < 8 { return 16; }
            if self.r > 248 { return 231; }
            return ((self.r as f64 - 8.0) / 247.0 * 24.0) as u8 + 232;
        }

        // Map to 6x6x6 color cube
        let r = (self.r as f64 / 255.0 * 5.0).round() as u8;
        let g = (self.g as f64 / 255.0 * 5.0).round() as u8;
        let b = (self.b as f64 / 255.0 * 5.0).round() as u8;
        16 + 36 * r + 6 * g + b
    }

    /// Convert to nearest basic 16-color ANSI code
    pub fn to_ansi16(&self) -> u8 {
        let brightness = (self.r as u16 + self.g as u16 + self.b as u16) / 3;
        let is_bright = brightness > 128;

        // Find dominant channel
        let max = self.r.max(self.g).max(self.b);
        let min = self.r.min(self.g).min(self.b);

        if max - min < 30 {
            // Grayscale
            return if brightness < 64 { 30 } // dark gray / black
                   else if brightness < 192 { if is_bright { 37 } else { 90 } } // gray
                   else { 97 }; // white
        }

        // Color mapping
        let base = if self.r > self.g && self.r > self.b { 31 } // red
                   else if self.g > self.r && self.g > self.b { 32 } // green
                   else if self.b > self.r && self.b > self.g { 34 } // blue
                   else if self.r > self.b { 33 } // yellow
                   else if self.g > self.r { 36 } // cyan
                   else { 35 }; // magenta

        if is_bright { base + 60 } else { base }
    }

    /// Linear interpolation between two colors
    pub fn lerp(&self, other: &Rgb, t: f64) -> Rgb {
        let t = t.clamp(0.0, 1.0);
        Rgb {
            r: (self.r as f64 * (1.0 - t) + other.r as f64 * t) as u8,
            g: (self.g as f64 * (1.0 - t) + other.g as f64 * t) as u8,
            b: (self.b as f64 * (1.0 - t) + other.b as f64 * t) as u8,
        }
    }

    /// Calculate relative luminance (WCAG)
    pub fn luminance(&self) -> f64 {
        let r = srgb_to_linear(self.r as f64 / 255.0);
        let g = srgb_to_linear(self.g as f64 / 255.0);
        let b = srgb_to_linear(self.b as f64 / 255.0);
        0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    /// Check WCAG contrast ratio with another color
    pub fn contrast_ratio(&self, other: &Rgb) -> f64 {
        let l1 = self.luminance();
        let l2 = other.luminance();
        let lighter = l1.max(l2);
        let darker = l1.min(l2);
        (lighter + 0.05) / (darker + 0.05)
    }
}

impl Into<ratatui::style::Color> for Rgb {
    fn into(self) -> ratatui::style::Color {
        ratatui::style::Color::Rgb(self.r, self.g, self.b)
    }
}

impl Into<ratatui::style::Color> for &Rgb {
    fn into(self) -> ratatui::style::Color {
        ratatui::style::Color::Rgb(self.r, self.g, self.b)
    }
}

fn srgb_to_linear(c: f64) -> f64 {
    if c <= 0.04045 { c / 12.92 } else { ((c + 0.055) / 1.055).powf(2.4) }
}

/// Generate an ANSI escape sequence for foreground color
pub fn fg_color(rgb: &Rgb, capability: ColorCapability) -> String {
    match capability {
        ColorCapability::NoColor => String::new(),
        ColorCapability::Basic16 => format!("\x1b[{}m", rgb.to_ansi16()),
        ColorCapability::Extended256 => format!("\x1b[38;5;{}m", rgb.to_ansi256()),
        ColorCapability::TrueColor => format!("\x1b[38;2;{};{};{}m", rgb.r, rgb.g, rgb.b),
    }
}

/// Generate an ANSI escape sequence for background color
pub fn bg_color(rgb: &Rgb, capability: ColorCapability) -> String {
    match capability {
        ColorCapability::NoColor => String::new(),
        ColorCapability::Basic16 => format!("\x1b[{}m", rgb.to_ansi16() + 10),
        ColorCapability::Extended256 => format!("\x1b[48;5;{}m", rgb.to_ansi256()),
        ColorCapability::TrueColor => format!("\x1b[48;2;{};{};{}m", rgb.r, rgb.g, rgb.b),
    }
}

/// Reset all ANSI formatting
pub const RESET: &str = "\x1b[0m";
pub const BOLD: &str = "\x1b[1m";
pub const DIM: &str = "\x1b[2m";
pub const ITALIC: &str = "\x1b[3m";
pub const UNDERLINE: &str = "\x1b[4m";

// ============================================================================
// AXAR Color Palette — "Every ▓ with purpose"
// From Developercard_&_Visualdesign.md semantic color system
// ============================================================================

/// The AXAR semantic color palette
pub struct AxarPalette;

impl AxarPalette {
    // ── Brand Colors ──
    pub const PRIMARY: Rgb = Rgb::new(0, 212, 255);     // #00D4FF — Cyan accent
    pub const SECONDARY: Rgb = Rgb::new(138, 43, 226);  // #8A2BE2 — Violet accent
    pub const TERTIARY: Rgb = Rgb::new(0, 230, 118);    // #00E676 — Green accent

    // ── Background Layers ──
    pub const BG_DEEP: Rgb = Rgb::new(10, 12, 20);      // #0A0C14 — Deepest background
    pub const BG_SURFACE: Rgb = Rgb::new(16, 20, 35);   // #101423 — Card/panel surface
    pub const BG_ELEVATED: Rgb = Rgb::new(24, 30, 52);  // #181E34 — Elevated surface
    pub const BG_OVERLAY: Rgb = Rgb::new(33, 41, 68);   // #212944 — Dialog/overlay

    // ── Text Hierarchy ──
    pub const TEXT_PRIMARY: Rgb = Rgb::new(228, 233, 252);   // #E4E9FC — Primary text
    pub const TEXT_SECONDARY: Rgb = Rgb::new(148, 163, 207); // #94A3CF — Secondary text
    pub const TEXT_MUTED: Rgb = Rgb::new(74, 86, 128);       // #4A5680 — Muted text
    pub const TEXT_DISABLED: Rgb = Rgb::new(50, 58, 90);     // #323A5A — Disabled text

    // ── Semantic Status Colors ──
    pub const SUCCESS: Rgb = Rgb::new(0, 230, 118);      // #00E676 — Green
    pub const WARNING: Rgb = Rgb::new(255, 217, 61);     // #FFD93D — Yellow
    pub const ERROR: Rgb = Rgb::new(255, 77, 109);       // #FF4D6D — Red
    pub const INFO: Rgb = Rgb::new(100, 181, 246);       // #64B5F6 — Blue

    // ── Language Colors (from Developercard_&_Visualdesign.md) ──
    pub const LANG_RUST: Rgb = Rgb::new(206, 66, 43);      // #CE422B
    pub const LANG_PYTHON: Rgb = Rgb::new(75, 139, 190);   // #4B8BBE
    pub const LANG_JAVASCRIPT: Rgb = Rgb::new(247, 223, 30);// #F7DF1E
    pub const LANG_TYPESCRIPT: Rgb = Rgb::new(49, 120, 198);// #3178C6
    pub const LANG_GO: Rgb = Rgb::new(0, 173, 216);         // #00ADD8
    pub const LANG_ZIG: Rgb = Rgb::new(247, 164, 29);       // #F7A41D
    pub const LANG_LUA: Rgb = Rgb::new(0, 0, 128);          // #000080
    pub const LANG_JAVA: Rgb = Rgb::new(231, 111, 0);       // #E76F00
    pub const LANG_CSHARP: Rgb = Rgb::new(104, 33, 122);    // #68217A
    pub const LANG_CPP: Rgb = Rgb::new(101, 154, 210);      // #659AD2
    pub const LANG_RUBY: Rgb = Rgb::new(204, 52, 45);       // #CC342D
    pub const LANG_PHP: Rgb = Rgb::new(136, 146, 191);      // #8892BF
    pub const LANG_SWIFT: Rgb = Rgb::new(250, 115, 67);     // #FA7343
    pub const LANG_KOTLIN: Rgb = Rgb::new(127, 82, 255);    // #7F52FF
    pub const LANG_DART: Rgb = Rgb::new(84, 197, 248);      // #54C5F8
    pub const LANG_SQL: Rgb = Rgb::new(227, 140, 0);        // #E38C00
    pub const LANG_SHELL: Rgb = Rgb::new(78, 170, 37);      // #4EAA25

    // ── Health Score Gradient ──
    pub const HEALTH_EXCELLENT: Rgb = Rgb::new(0, 230, 118);  // 80-100
    pub const HEALTH_GOOD: Rgb = Rgb::new(0, 212, 255);       // 60-79
    pub const HEALTH_FAIR: Rgb = Rgb::new(255, 217, 61);      // 40-59
    pub const HEALTH_POOR: Rgb = Rgb::new(255, 140, 66);      // 20-39
    pub const HEALTH_CRITICAL: Rgb = Rgb::new(255, 77, 109);  // 0-19

    // ── Chart Colors ──
    pub const CHART_1: Rgb = Rgb::new(0, 212, 255);
    pub const CHART_2: Rgb = Rgb::new(138, 43, 226);
    pub const CHART_3: Rgb = Rgb::new(0, 230, 118);
    pub const CHART_4: Rgb = Rgb::new(255, 217, 61);
    pub const CHART_5: Rgb = Rgb::new(255, 140, 66);
    pub const CHART_6: Rgb = Rgb::new(255, 77, 109);
    pub const CHART_7: Rgb = Rgb::new(100, 181, 246);
    pub const CHART_8: Rgb = Rgb::new(206, 147, 216);

    /// Get color for a health score (0-100)
    pub fn health_color(score: i32) -> Rgb {
        match score {
            80..=100 => Self::HEALTH_EXCELLENT,
            60..=79 => Self::HEALTH_GOOD,
            40..=59 => Self::HEALTH_FAIR,
            20..=39 => Self::HEALTH_POOR,
            _ => Self::HEALTH_CRITICAL,
        }
    }

    /// Get color for a health score with smooth gradient
    pub fn health_gradient(score: i32) -> Rgb {
        let score = score.clamp(0, 100) as f64;
        if score >= 80.0 {
            Self::HEALTH_GOOD.lerp(&Self::HEALTH_EXCELLENT, (score - 80.0) / 20.0)
        } else if score >= 60.0 {
            Self::HEALTH_FAIR.lerp(&Self::HEALTH_GOOD, (score - 60.0) / 20.0)
        } else if score >= 40.0 {
            Self::HEALTH_POOR.lerp(&Self::HEALTH_FAIR, (score - 40.0) / 20.0)
        } else if score >= 20.0 {
            Self::HEALTH_CRITICAL.lerp(&Self::HEALTH_POOR, (score - 20.0) / 20.0)
        } else {
            Self::HEALTH_CRITICAL
        }
    }

    /// Get color for a programming language by name
    pub fn language_color(language: &str) -> Rgb {
        match language.to_lowercase().as_str() {
            "rust" => Self::LANG_RUST,
            "python" => Self::LANG_PYTHON,
            "javascript" | "js" => Self::LANG_JAVASCRIPT,
            "typescript" | "ts" => Self::LANG_TYPESCRIPT,
            "go" | "golang" => Self::LANG_GO,
            "zig" => Self::LANG_ZIG,
            "lua" => Self::LANG_LUA,
            "java" => Self::LANG_JAVA,
            "c#" | "csharp" => Self::LANG_CSHARP,
            "c++" | "cpp" => Self::LANG_CPP,
            "ruby" => Self::LANG_RUBY,
            "php" => Self::LANG_PHP,
            "swift" => Self::LANG_SWIFT,
            "kotlin" => Self::LANG_KOTLIN,
            "dart" => Self::LANG_DART,
            "sql" => Self::LANG_SQL,
            "shell" | "bash" | "sh" | "zsh" => Self::LANG_SHELL,
            _ => Self::TEXT_SECONDARY,
        }
    }

    /// Parse `theme=dark` strings from configuration mapping to primary UI settings
    pub fn parse_theme_mode(theme: &str) -> Rgb {
        match theme.to_lowercase().as_str() {
            "dark" | "default" => Self::BG_DEEP,
            "light" => Rgb::new(245, 245, 250),
            "dracula" => Rgb::new(40, 42, 54),
            "ocean" => Rgb::new(15, 22, 38),
            _ => Self::BG_DEEP,
        }
    }

    /// Get chart color by index (cycles through palette)
    pub fn chart_color(index: usize) -> Rgb {
        let colors = [
            Self::CHART_1, Self::CHART_2, Self::CHART_3, Self::CHART_4,
            Self::CHART_5, Self::CHART_6, Self::CHART_7, Self::CHART_8,
        ];
        colors[index % colors.len()]
    }
}

// ============================================================================
// Gradient Generation — for horizontal/vertical bars (Braille charts)
// ============================================================================

/// Generate a multi-stop gradient
pub struct Gradient {
    stops: Vec<(f64, Rgb)>,
}

impl Gradient {
    pub fn new(stops: Vec<(f64, Rgb)>) -> Self {
        let mut stops = stops;
        stops.sort_by(|a, b| a.0.partial_cmp(&b.0).unwrap_or(std::cmp::Ordering::Equal));
        Self { stops }
    }

    /// Standard health gradient: red → yellow → green
    pub fn health() -> Self {
        Self::new(vec![
            (0.0, AxarPalette::HEALTH_CRITICAL),
            (0.25, AxarPalette::HEALTH_POOR),
            (0.5, AxarPalette::HEALTH_FAIR),
            (0.75, AxarPalette::HEALTH_GOOD),
            (1.0, AxarPalette::HEALTH_EXCELLENT),
        ])
    }

    /// Brand gradient: cyan → violet
    pub fn brand() -> Self {
        Self::new(vec![
            (0.0, AxarPalette::PRIMARY),
            (1.0, AxarPalette::SECONDARY),
        ])
    }

    /// Cool gradient: deep blue → cyan → green
    pub fn cool() -> Self {
        Self::new(vec![
            (0.0, Rgb::new(30, 60, 120)),
            (0.5, AxarPalette::PRIMARY),
            (1.0, AxarPalette::TERTIARY),
        ])
    }

    /// Warm gradient: green → yellow → red
    pub fn warm() -> Self {
        Self::new(vec![
            (0.0, AxarPalette::SUCCESS),
            (0.5, AxarPalette::WARNING),
            (1.0, AxarPalette::ERROR),
        ])
    }

    /// Rainbow gradient for sparklines
    pub fn rainbow() -> Self {
        Self::new(vec![
            (0.0, Rgb::new(255, 0, 0)),      // Red
            (0.167, Rgb::new(255, 127, 0)),   // Orange
            (0.333, Rgb::new(255, 255, 0)),   // Yellow
            (0.5, Rgb::new(0, 255, 0)),       // Green
            (0.667, Rgb::new(0, 0, 255)),     // Blue
            (0.833, Rgb::new(75, 0, 130)),    // Indigo
            (1.0, Rgb::new(148, 0, 211)),     // Violet
        ])
    }

    /// Sample the gradient at position t (0.0 to 1.0)
    pub fn sample(&self, t: f64) -> Rgb {
        let t = t.clamp(0.0, 1.0);
        if self.stops.is_empty() {
            return Rgb::new(255, 255, 255);
        }
        if self.stops.len() == 1 {
            return self.stops[0].1;
        }

        // Find surrounding stops
        for window in self.stops.windows(2) {
            let (t0, c0) = window[0];
            let (t1, c1) = window[1];
            if t >= t0 && t <= t1 {
                let local_t = if (t1 - t0).abs() < f64::EPSILON {
                    0.0
                } else {
                    (t - t0) / (t1 - t0)
                };
                return c0.lerp(&c1, local_t);
            }
        }

        // Beyond last stop
        self.stops.last().unwrap().1
    }

    /// Generate n evenly spaced samples from the gradient
    pub fn samples(&self, n: usize) -> Vec<Rgb> {
        if n == 0 { return Vec::new(); }
        if n == 1 { return vec![self.sample(0.5)]; }
        (0..n).map(|i| self.sample(i as f64 / (n - 1) as f64)).collect()
    }
}

// ============================================================================
// Braille Rendering — for sparklines and bar charts (FR-022)
// ============================================================================

/// Braille dot pattern bit positions (2x4 grid per character)
/// From Unicode Braille Patterns block (U+2800..U+28FF)
///
///  (0,0) (1,0)    bits: 0  3
///  (0,1) (1,1)          1  4
///  (0,2) (1,2)          2  5
///  (0,3) (1,3)          6  7
pub struct BrailleCanvas {
    width: usize,   // in braille characters
    height: usize,  // in braille characters
    dots: Vec<Vec<bool>>, // pixel grid (2*width x 4*height)
}

impl BrailleCanvas {
    pub fn new(char_width: usize, char_height: usize) -> Self {
        let pixel_width = char_width * 2;
        let pixel_height = char_height * 4;
        Self {
            width: char_width,
            height: char_height,
            dots: vec![vec![false; pixel_width]; pixel_height],
        }
    }

    /// Set a pixel in the Braille grid
    pub fn set(&mut self, x: usize, y: usize) {
        let max_y = self.height * 4;
        let max_x = self.width * 2;
        if x < max_x && y < max_y {
            self.dots[y][x] = true;
        }
    }

    /// Clear a pixel
    pub fn clear(&mut self, x: usize, y: usize) {
        let max_y = self.height * 4;
        let max_x = self.width * 2;
        if x < max_x && y < max_y {
            self.dots[y][x] = false;
        }
    }

    /// Draw a line using Bresenham's algorithm
    pub fn line(&mut self, x0: i32, y0: i32, x1: i32, y1: i32) {
        let dx = (x1 - x0).abs();
        let dy = -(y1 - y0).abs();
        let sx = if x0 < x1 { 1 } else { -1 };
        let sy = if y0 < y1 { 1 } else { -1 };
        let mut err = dx + dy;
        let mut x = x0;
        let mut y = y0;

        loop {
            if x >= 0 && y >= 0 {
                self.set(x as usize, y as usize);
            }
            if x == x1 && y == y1 { break; }
            let e2 = 2 * err;
            if e2 >= dy { err += dy; x += sx; }
            if e2 <= dx { err += dx; y += sy; }
        }
    }

    /// Plot data points as a sparkline
    pub fn plot_sparkline(&mut self, data: &[f64]) {
        if data.is_empty() { return; }

        let max_x = self.width * 2;
        let max_y = self.height * 4;

        let min_val = data.iter().cloned().fold(f64::INFINITY, f64::min);
        let max_val = data.iter().cloned().fold(f64::NEG_INFINITY, f64::max);
        let range = max_val - min_val;
        if range.abs() < f64::EPSILON { return; }

        let points: Vec<(i32, i32)> = data.iter()
            .enumerate()
            .map(|(i, &v)| {
                let x = (i as f64 / (data.len() - 1).max(1) as f64 * (max_x - 1) as f64) as i32;
                let y = ((1.0 - (v - min_val) / range) * (max_y - 1) as f64) as i32;
                (x, y)
            })
            .collect();

        for window in points.windows(2) {
            self.line(window[0].0, window[0].1, window[1].0, window[1].1);
        }
    }

    /// Plot a filled bar chart
    pub fn plot_bars(&mut self, data: &[f64]) {
        if data.is_empty() { return; }

        let max_x = self.width * 2;
        let max_y = self.height * 4;

        let max_val = data.iter().cloned().fold(f64::NEG_INFINITY, f64::max);
        if max_val.abs() < f64::EPSILON { return; }

        let bar_width = (max_x / data.len()).max(1);
        let gap = if bar_width > 2 { 1 } else { 0 };

        for (i, &v) in data.iter().enumerate() {
            let bar_height = ((v / max_val) * max_y as f64) as usize;
            let x_start = i * bar_width;
            let x_end = (x_start + bar_width - gap).min(max_x);

            for y in (max_y - bar_height)..max_y {
                for x in x_start..x_end {
                    self.set(x, y);
                }
            }
        }
    }

    /// Render the canvas to Braille characters
    pub fn render(&self) -> Vec<String> {
        let mut lines = Vec::with_capacity(self.height);

        for cy in 0..self.height {
            let mut line = String::with_capacity(self.width);
            for cx in 0..self.width {
                let mut code_point: u32 = 0x2800;
                let px = cx * 2;
                let py = cy * 4;

                // Map 2x4 pixel block to braille bits
                if self.dot_at(px, py)     { code_point |= 0x01; }
                if self.dot_at(px, py + 1) { code_point |= 0x02; }
                if self.dot_at(px, py + 2) { code_point |= 0x04; }
                if self.dot_at(px + 1, py)     { code_point |= 0x08; }
                if self.dot_at(px + 1, py + 1) { code_point |= 0x10; }
                if self.dot_at(px + 1, py + 2) { code_point |= 0x20; }
                if self.dot_at(px, py + 3)     { code_point |= 0x40; }
                if self.dot_at(px + 1, py + 3) { code_point |= 0x80; }

                line.push(char::from_u32(code_point).unwrap_or(' '));
            }
            lines.push(line);
        }

        lines
    }

    fn dot_at(&self, x: usize, y: usize) -> bool {
        if y < self.dots.len() && x < self.dots[y].len() {
            self.dots[y][x]
        } else {
            false
        }
    }
}

// ============================================================================
// Unicode Block Characters — for filled bars and heatmaps
// ============================================================================

/// Block element characters for vertical fill (▁▂▃▄▅▆▇█)
pub const BLOCK_ELEMENTS: [char; 8] = ['▁', '▂', '▃', '▄', '▅', '▆', '▇', '█'];

/// Get a block character for a value 0.0-1.0
pub fn block_char(value: f64) -> char {
    let idx = (value.clamp(0.0, 1.0) * 7.0).round() as usize;
    BLOCK_ELEMENTS[idx.min(7)]
}

/// Horizontal block elements for progress bars
pub const H_BLOCKS: [&str; 9] = [" ", "▏", "▎", "▍", "▌", "▋", "▊", "▉", "█"];

/// Render a progress bar with fractional character precision
pub fn progress_bar(value: f64, width: usize) -> String {
    let value = value.clamp(0.0, 1.0);
    let filled = value * width as f64;
    let full_blocks = filled as usize;
    let partial = filled - full_blocks as f64;

    let mut bar = String::with_capacity(width);

    // Full blocks
    for _ in 0..full_blocks.min(width) {
        bar.push('█');
    }

    // Partial block
    if full_blocks < width {
        let partial_idx = (partial * 8.0).round() as usize;
        bar.push_str(H_BLOCKS[partial_idx.min(8)]);

        // Empty space
        for _ in (full_blocks + 1)..width {
            bar.push(' ');
        }
    }

    bar
}

/// Render a colored progress bar string with gradient
pub fn colored_progress_bar(value: f64, width: usize, gradient: &Gradient, capability: ColorCapability) -> String {
    let value = value.clamp(0.0, 1.0);
    let filled = (value * width as f64) as usize;
    let mut result = String::new();

    for i in 0..width {
        let t = i as f64 / width as f64;
        let color = gradient.sample(t);
        if i < filled {
            result.push_str(&fg_color(&color, capability));
            result.push('█');
        } else if i == filled {
            let partial = value * width as f64 - filled as f64;
            result.push_str(&fg_color(&color, capability));
            result.push_str(H_BLOCKS[(partial * 8.0).round() as usize]);
        } else {
            result.push_str(&fg_color(&AxarPalette::TEXT_DISABLED, capability));
            result.push('░');
        }
    }

    result.push_str(RESET);
    result
}

// ============================================================================
// Box Drawing — TUI panel borders
// ============================================================================

/// Box drawing character sets for different styles
pub struct BoxChars {
    pub top_left: char,
    pub top_right: char,
    pub bottom_left: char,
    pub bottom_right: char,
    pub horizontal: char,
    pub vertical: char,
    pub t_down: char,
    pub t_up: char,
    pub t_right: char,
    pub t_left: char,
    pub cross: char,
}

impl BoxChars {
    /// Single-line box drawing
    pub const SINGLE: BoxChars = BoxChars {
        top_left: '┌', top_right: '┐', bottom_left: '└', bottom_right: '┘',
        horizontal: '─', vertical: '│', t_down: '┬', t_up: '┴',
        t_right: '├', t_left: '┤', cross: '┼',
    };

    /// Double-line box drawing
    pub const DOUBLE: BoxChars = BoxChars {
        top_left: '╔', top_right: '╗', bottom_left: '╚', bottom_right: '╝',
        horizontal: '═', vertical: '║', t_down: '╦', t_up: '╩',
        t_right: '╠', t_left: '╣', cross: '╬',
    };

    /// Rounded box drawing
    pub const ROUNDED: BoxChars = BoxChars {
        top_left: '╭', top_right: '╮', bottom_left: '╰', bottom_right: '╯',
        horizontal: '─', vertical: '│', t_down: '┬', t_up: '┴',
        t_right: '├', t_left: '┤', cross: '┼',
    };

    /// Heavy box drawing
    pub const HEAVY: BoxChars = BoxChars {
        top_left: '┏', top_right: '┓', bottom_left: '┗', bottom_right: '┛',
        horizontal: '━', vertical: '┃', t_down: '┳', t_up: '┻',
        t_right: '┣', t_left: '┫', cross: '╋',
    };

    /// Draw a box border (returns lines)
    pub fn draw_box(&self, width: usize, height: usize) -> Vec<String> {
        let mut lines = Vec::with_capacity(height);
        let inner_width = width.saturating_sub(2);

        // Top border
        let top = format!("{}{}{}", self.top_left, self.horizontal.to_string().repeat(inner_width), self.top_right);
        lines.push(top);

        // Middle lines
        for _ in 0..height.saturating_sub(2) {
            let mid = format!("{}{}{}", self.vertical, " ".repeat(inner_width), self.vertical);
            lines.push(mid);
        }

        // Bottom border
        if height > 1 {
            let bot = format!("{}{}{}", self.bottom_left, self.horizontal.to_string().repeat(inner_width), self.bottom_right);
            lines.push(bot);
        }

        lines
    }
}

// ============================================================================
// Tests
// ============================================================================

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_rgb_from_hex() {
        let c = Rgb::from_hex("#FF4D6D").unwrap();
        assert_eq!(c.r, 255);
        assert_eq!(c.g, 77);
        assert_eq!(c.b, 109);
    }

    #[test]
    fn test_rgb_to_hex() {
        let c = Rgb::new(0, 212, 255);
        assert_eq!(c.to_hex(), "#00D4FF");
    }

    #[test]
    fn test_rgb_lerp() {
        let a = Rgb::new(0, 0, 0);
        let b = Rgb::new(255, 255, 255);
        let mid = a.lerp(&b, 0.5);
        assert_eq!(mid.r, 127);
        assert_eq!(mid.g, 127);
        assert_eq!(mid.b, 127);
    }

    #[test]
    fn test_contrast_ratio() {
        let white = Rgb::new(255, 255, 255);
        let black = Rgb::new(0, 0, 0);
        let ratio = white.contrast_ratio(&black);
        assert!(ratio > 20.0); // Should be 21:1
    }

    #[test]
    fn test_gradient_sampling() {
        let g = Gradient::health();
        let start = g.sample(0.0);
        let end = g.sample(1.0);
        assert_eq!(start, AxarPalette::HEALTH_CRITICAL);
        assert_eq!(end, AxarPalette::HEALTH_EXCELLENT);
    }

    #[test]
    fn test_braille_canvas_render() {
        let mut canvas = BrailleCanvas::new(2, 1);
        canvas.set(0, 0);
        canvas.set(1, 1);
        let rendered = canvas.render();
        assert_eq!(rendered.len(), 1);
        assert!(!rendered[0].is_empty());
    }

    #[test]
    fn test_progress_bar_full() {
        let bar = progress_bar(1.0, 10);
        assert_eq!(bar, "██████████");
    }

    #[test]
    fn test_progress_bar_half() {
        let bar = progress_bar(0.5, 10);
        assert_eq!(bar.chars().count(), 10);
    }

    #[test]
    fn test_block_char() {
        assert_eq!(block_char(0.0), '▁');
        assert_eq!(block_char(1.0), '█');
    }

    #[test]
    fn test_box_drawing() {
        let lines = BoxChars::ROUNDED.draw_box(5, 3);
        assert_eq!(lines.len(), 3);
        assert!(lines[0].starts_with('╭'));
        assert!(lines[2].starts_with('╰'));
    }

    #[test]
    fn test_language_color() {
        assert_eq!(AxarPalette::language_color("rust"), AxarPalette::LANG_RUST);
        assert_eq!(AxarPalette::language_color("Python"), AxarPalette::LANG_PYTHON);
    }
}

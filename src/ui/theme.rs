use ratatui::style::{Color, Modifier, Style};

/// The omnipresent Cinematic theme strictly bounded to the constraints
/// inside `Developercard_&_Visualdesign.md`. This represents the exact
/// color gradients and hex codes dictated by the Visual Design mandate.
#[derive(Debug, Clone, Default)]
pub struct AxarTheme {
    pub background: Color,
    pub panel_bg: Color,
    pub border_primary: Color,
    pub border_secondary: Color,
    pub text_primary: Color,
    pub text_secondary: Color,
    pub accent_teal: Color,
    pub accent_purple: Color,
    pub accent_gold: Color,
    pub error_red: Color,
    pub success_green: Color,
    pub warning_yellow: Color,
    pub dim_text: Color,
}

impl AxarTheme {
    /// The "Void Engine" theme - optimized for cinematic dark mode
    /// rendering via Sixel and Kitty image protocols where 24-bit
    /// true color is fully supported.
    pub fn cinematic() -> Self {
        Self {
            background: Color::Rgb(10, 10, 14),
            panel_bg: Color::Rgb(15, 15, 20),
            border_primary: Color::Rgb(60, 60, 80),
            border_secondary: Color::Rgb(40, 40, 50),
            text_primary: Color::Rgb(240, 240, 245),
            text_secondary: Color::Rgb(180, 180, 195),
            accent_teal: Color::Rgb(0, 210, 255),
            accent_purple: Color::Rgb(180, 100, 255),
            accent_gold: Color::Rgb(255, 215, 0),
            error_red: Color::Rgb(255, 85, 85),
            success_green: Color::Rgb(80, 250, 123),
            warning_yellow: Color::Rgb(241, 250, 140),
            dim_text: Color::Rgb(100, 100, 120),
        }
    }

    /// Provides a Style corresponding to a primary visual section border
    pub fn style_border_main(&self) -> Style {
        Style::default().fg(self.border_primary).bg(self.background)
    }

    /// Provides a Style corresponding to an active, highlighted component
    pub fn style_active_panel(&self) -> Style {
        Style::default()
            .fg(self.accent_teal)
            .bg(self.panel_bg)
            .add_modifier(Modifier::BOLD)
    }

    /// Provides a Style corresponding to the primary typography payload
    pub fn style_text_body(&self) -> Style {
        Style::default().fg(self.text_primary)
    }

    /// Provides a Style corresponding to sub-text or technical metadata
    pub fn style_text_meta(&self) -> Style {
        Style::default().fg(self.text_secondary)
    }

    /// Backward-compatible alias used by legacy UI components.
    pub fn style_text_primary(&self) -> Style {
        self.style_text_body()
    }

    /// Backward-compatible alias used by legacy UI components.
    pub fn style_text_secondary(&self) -> Style {
        self.style_text_meta()
    }

    /// Provides a Style corresponding to errors strictly mapped to DAG failures
    pub fn style_error(&self) -> Style {
        Style::default().fg(self.error_red).add_modifier(Modifier::BOLD)
    }

    /// Generates a strict mathematical color gradient across a specific length.
    /// Used for representing the "Global Pulse Heatmap" arrays seamlessly.
    pub fn generate_gradient(start: Color, end: Color, steps: usize) -> Vec<Color> {
        if steps == 0 {
            return vec![];
        }
        if steps == 1 {
            return vec![start];
        }

        let mut gradient = Vec::with_capacity(steps);
        
        let (r1, g1, b1) = match start {
            Color::Rgb(r, g, b) => (r as f32, g as f32, b as f32),
            _ => (0.0, 0.0, 0.0), // Fallback
        };
        let (r2, g2, b2) = match end {
            Color::Rgb(r, g, b) => (r as f32, g as f32, b as f32),
            _ => (255.0, 255.0, 255.0), // Fallback
        };

        for i in 0..steps {
            let t = i as f32 / (steps - 1) as f32;
            let r = r1 + (r2 - r1) * t;
            let g = g1 + (g2 - g1) * t;
            let b = b1 + (b2 - b1) * t;
            gradient.push(Color::Rgb(r as u8, g as u8, b as u8));
        }

        gradient
    }

    /// Braille constant dictionary for mapping telemetry lines statically.
    pub const BRAILLE_EMPTY: &'static str = " ";
    pub const BRAILLE_DOT_1: &'static str = "⠁";
    pub const BRAILLE_DOT_2: &'static str = "⠂";
    pub const BRAILLE_DOT_3: &'static str = "⠄";
    pub const BRAILLE_DOT_4: &'static str = "⠈";
    pub const BRAILLE_DOT_1_2: &'static str = "⠃";
    pub const BRAILLE_DOT_1_2_3_4: &'static str = "⠋";
    pub const BRAILLE_FULL: &'static str = "⣿";
}

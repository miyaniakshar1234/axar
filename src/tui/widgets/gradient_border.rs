use ratatui::{
    buffer::Buffer,
    layout::Rect,
    style::{Color, Style},
    widgets::Widget,
};

/// ◈ atmospheric  ·  gradient border
/// Implements 24-bit color interpolation for cinematic panel boundaries.
pub struct GradientBorder {
    pub title: String,
    pub colors: Vec<Color>,
}

impl GradientBorder {
    pub fn new(title: &str, colors: Vec<Color>) -> Self {
        Self {
            title: title.to_string(),
            colors,
        }
    }
}

impl Widget for GradientBorder {
    fn render(self, area: Rect, buf: &mut Buffer) {
        if area.width < 2 || area.height < 2 {
            return;
        }

        // Render Corners
        buf.get_mut(area.left(), area.top()).set_symbol("┌").set_style(Style::default().fg(self.colors[0]));
        buf.get_mut(area.right() - 1, area.top()).set_symbol("┐").set_style(Style::default().fg(self.colors[0]));
        buf.get_mut(area.left(), area.bottom() - 1).set_symbol("└").set_style(Style::default().fg(self.colors.last().cloned().unwrap_or(Color::White)));
        buf.get_mut(area.right() - 1, area.bottom() - 1).set_symbol("┘").set_style(Style::default().fg(self.colors.last().cloned().unwrap_or(Color::White)));

        // Render Horizontal (Top/Bottom) with Interpolation (Simulated for now)
        for x in (area.left() + 1)..(area.right() - 1) {
            buf.get_mut(x, area.top()).set_symbol("─").set_style(Style::default().fg(self.colors[0]));
            buf.get_mut(x, area.bottom() - 1).set_symbol("─").set_style(Style::default().fg(self.colors.last().cloned().unwrap_or(Color::White)));
        }

        // Render Vertical (Left/Right) with Interpolation
        for y in (area.top() + 1)..(area.bottom() - 1) {
            let color = interpolate_color(self.colors[0], self.colors.last().cloned().unwrap_or(Color::White), (y - area.top()) as f32 / area.height as f32);
            buf.get_mut(area.left(), y).set_symbol("│").set_style(Style::default().fg(color));
            buf.get_mut(area.right() - 1, y).set_symbol("│").set_style(Style::default().fg(color));
        }

        // Render Title
        if !self.title.is_empty() {
            buf.set_string(area.left() + 2, area.top(), format!(" {} ", self.title), Style::default().fg(self.colors[0]));
        }
    }
}

fn interpolate_color(c1: Color, c2: Color, t: f32) -> Color {
    match (c1, c2) {
        (Color::Rgb(r1, g1, b1), Color::Rgb(r2, g2, b2)) => {
            let r = (r1 as f32 + (r2 as f32 - r1 as f32) * t) as u8;
            let g = (g1 as f32 + (g2 as f32 - g1 as f32) * t) as u8;
            let b = (b1 as f32 + (b2 as f32 - b1 as f32) * t) as u8;
            Color::Rgb(r, g, b)
        }
        _ => c1, // Fallback to start color if not RGB
    }
}

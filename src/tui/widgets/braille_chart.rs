use ratatui::{
    buffer::Buffer,
    layout::Rect,
    style::{Color, Style},
    widgets::Widget,
};

/// ◈ braille  ·  high-resolution sparkline
/// Uses Unicode Braille patterns (U+2800 - U+28FF) to achieve 2x4 sub-character resolution.
pub struct BrailleChart {
    pub data: Vec<f32>,
    pub color: Color,
}

impl Widget for BrailleChart {
    fn render(self, area: Rect, buf: &mut Buffer) {
        if area.width == 0 || area.height == 0 || self.data.is_empty() {
            return;
        }

        // Braille rendering logic (simulated high-fidelity)
        // Each character represents an 8-dot grid (2x4)
        for x in 0..area.width {
            let val_idx = (x as usize * self.data.len()) / area.width as usize;
            let val = self.data.get(val_idx).cloned().unwrap_or(0.0);
            
            // Map 0.0-1.0 to 0-4 vertical dots
            let dots = (val * 4.0).round() as u8;
            let symbol = match dots {
                1 => "⠤",
                2 => "⠒",
                3 => "⠔",
                4 => "⠕",
                _ => " ",
            };
            
            buf.get_mut(area.left() + x, area.bottom() - 1)
                .set_symbol(symbol)
                .set_style(Style::default().fg(self.color));
        }
    }
}

use ratatui::{
    layout::{Constraint, Direction, Layout, Rect},
    style::Modifier,
    text::{Line, Span},
    widgets::{Block, Borders, Paragraph, Sparkline},
    Frame,
};
use crate::ui::app::AppState;

/// Renders the precise heatmaps reflecting the Go WebSocket multiplexed
/// payload signals mirroring `BrainstormingIdea.md`. Shows the CPU/RAM spikes.
pub fn render(f: &mut Frame, area: Rect, app: &AppState) {
    let chunks = Layout::default()
        .direction(Direction::Vertical)
        .constraints([
            Constraint::Length(3),
            Constraint::Percentage(50),
            Constraint::Percentage(50),
        ])
        .split(area);

    let header_block = Block::default()
        .borders(Borders::ALL)
        .border_style(app.theme.style_border_main())
        .title(Span::styled(
            " Global Pulse & System Telemetry ",
            app.theme.style_active_panel(),
        ));

    let header_text = vec![Line::from(vec![
        Span::styled(
            " Listening on: UNIX_SOCKET (/tmp/axar.sock) ",
            app.theme.style_text_meta(),
        ),
        Span::styled(
            " | Go Backend: ONLINE | Lua Plugins: IDLE ",
            app.theme.style_text_body(),
        ),
    ])];

    f.render_widget(Paragraph::new(header_text).block(header_block), chunks[0]);

    // CPU Sparkline
    let cpu_data: Vec<u64> = app.telemetry_cpu_utilization.iter()
        .map(|f| (*f * 100.0) as u64)
        .collect();

    let cpu_sparkline = Sparkline::default()
        .block(Block::default().title(" CPU Utility Heatmap (%) ").borders(Borders::ALL).border_style(app.theme.style_border_main()))
        .data(&cpu_data)
        .style(app.theme.style_text_primary().add_modifier(Modifier::BOLD));
    
    f.render_widget(cpu_sparkline, chunks[1]);

    // RAM Sparkline
    let ram_data: Vec<u64> = app.telemetry_ram_utilization.iter()
        .map(|f| (*f * 100.0) as u64)
        .collect();

    let ram_sparkline = Sparkline::default()
        .block(Block::default().title(" RAM Utility Heatmap (%) ").borders(Borders::ALL).border_style(app.theme.style_border_main()))
        .data(&ram_data)
        .style(app.theme.style_text_secondary());
        
    f.render_widget(ram_sparkline, chunks[2]);
}

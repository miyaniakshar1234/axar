use ratatui::{
    layout::{Constraint, Direction, Layout, Rect},
    text::{Line, Span},
    widgets::{Block, Borders, Paragraph},
    Frame,
};
use crate::ui::app::AppState;

/// The Lua boundary tracking the 5 plugins we engineered inside `plugins/`.
pub fn render(f: &mut Frame, area: Rect, app: &AppState) {
    let chunks = Layout::default()
        .direction(Direction::Vertical)
        .constraints([
            Constraint::Length(3),
            Constraint::Min(10),
        ])
        .split(area);

    let header_block = Block::default()
        .borders(Borders::ALL)
        .border_style(app.theme.style_border_main())
        .title(Span::styled(
            " Lua Mlua Sandbox Status ",
            app.theme.style_active_panel(),
        ));

    let header_text = vec![Line::from(vec![
        Span::styled(
            " Active Sandboxes: 5 ",
            app.theme.style_text_body(),
        ),
        Span::styled(
            " | Memory Jail: 14MB / 128MB Limit ",
            app.theme.style_text_meta(),
        ),
    ])];

    f.render_widget(Paragraph::new(header_text).block(header_block), chunks[0]);

    // Plugin Statuses
    let plugin_block = Block::default()
        .borders(Borders::ALL)
        .border_style(app.theme.style_border_main())
        .title(Span::styled(" Loaded Sub-Extensions ", app.theme.style_text_body()));

    let mut lines = Vec::new();
    let plugins = vec![
        ("debt_scanner.lua", "Running", app.theme.style_text_primary()),
        ("lint_crawler.lua", "Running", app.theme.style_text_primary()),
        ("auto_formatter.lua", "Blocked (I/O)", app.theme.style_text_secondary()),
        ("git_blame_viz.lua", "Running", app.theme.style_text_primary()),
        ("health_check.lua", "Sleeping", app.theme.style_text_meta()),
    ];

    for (name, status, st) in plugins {
        lines.push(Line::from(vec![
            Span::styled(format!(" -> {} ", name), app.theme.style_text_body()),
            Span::styled(format!("[{}]", status), st),
        ]));
    }

    // Simulate stdout from lua
    lines.push(Line::from(""));
    lines.push(Line::from(Span::styled("--- JAILED STDOUT ----------------", app.theme.style_text_meta())));
    lines.push(Line::from(Span::styled("> [debt_scanner.lua] Detected cyclic imports in src/util...", app.theme.style_text_secondary())));
    lines.push(Line::from(Span::styled("> [lint_crawler.lua] Flake8 violations exceeded threshold (99).", app.theme.style_text_secondary())));
    
    f.render_widget(Paragraph::new(lines).block(plugin_block), chunks[1]);
}

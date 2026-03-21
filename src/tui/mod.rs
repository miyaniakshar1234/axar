pub mod widgets;

use crate::tui::widgets::gradient_border::GradientBorder;
use crate::tui::widgets::braille_chart::BrailleChart;
use crate::tui::widgets::lang_matrix::LanguageIdentity;
use crate::engine::TitanEvent;
use ratatui::{
    backend::Backend,
    layout::{Constraint, Direction, Layout, Rect},
    style::{Color, Style},
    widgets::{Paragraph, Block, Borders},
    Terminal,
};
use std::sync::mpsc::Receiver;

pub struct Dashboard {
    pub flash_active: bool,
    pub projects: Vec<(String, String)>,
    pub rx: Option<Receiver<TitanEvent>>,
}

impl Dashboard {
    pub fn new(rx: Option<Receiver<TitanEvent>>) -> Self {
        Self { 
            flash_active: false,
            projects: Vec::new(),
            rx,
        }
    }

    pub fn update(&mut self) {
        if let Some(ref rx) = self.rx {
            while let Ok(event) = rx.try_recv() {
                match event {
                    TitanEvent::DiscoveryStarted => {
                        self.flash_active = true;
                    }
                    TitanEvent::ProjectFound { name, lang, .. } => {
                        self.projects.push((name, lang));
                    }
                    TitanEvent::DiscoveryFinished { .. } => {
                        self.flash_active = false;
                    }
                    TitanEvent::SearchRequest { query } => {
                        // Handled by the IPC search listener
                        let _ = query;
                    }
                }
            }
        }
    }

    pub fn draw<B: Backend>(&self, terminal: &mut Terminal<B>) -> std::io::Result<()> {
        terminal.draw(|f| {
            let chunks = Layout::default()
                .direction(Direction::Vertical)
                .constraints([
                    Constraint::Length(3),
                    Constraint::Min(0),
                    Constraint::Length(3),
                ])
                .split(f.size());

            // Header (Titan Aura)
            let header_color = if self.flash_active { Color::White } else { Color::Rgb(30, 40, 90) };
            f.render_widget(
                GradientBorder::new(" AXAR  ·  SYSTEM STATUS ", vec![header_color, Color::Rgb(10, 14, 39)]),
                chunks[0],
            );

            // Main Content Area
            let body_chunks = Layout::default()
                .direction(Direction::Horizontal)
                .constraints([Constraint::Percentage(70), Constraint::Percentage(30)])
                .split(chunks[1]);

            // Project Pulse (Braille)
            let left_chunks = Layout::default()
                .direction(Direction::Vertical)
                .constraints([Constraint::Percentage(50), Constraint::Percentage(50)])
                .split(body_chunks[0]);

            f.render_widget(
                GradientBorder::new(" PROJECT PULSE ", vec![Color::Rgb(0, 150, 255), Color::Rgb(10, 14, 39)]),
                left_chunks[0],
            );
            
            let inner_rect_pulse = centered_rect(left_chunks[0], 90, 80);
            f.render_widget(
                BrailleChart { data: vec![0.1, 0.5, 0.3, 0.8, 0.4, 0.9, 0.2], color: Color::Rgb(0, 255, 127) },
                inner_rect_pulse,
            );

            // Space Management & Cleanup Visualization
            f.render_widget(
                GradientBorder::new(" SPACE MANAGEMENT & CLEANUP ", vec![Color::Rgb(255, 100, 100), Color::Rgb(50, 10, 10)]),
                left_chunks[1],
            );
            
            let inner_rect_space = centered_rect(left_chunks[1], 90, 80);
            f.render_widget(
                Paragraph::new("  Volume [C:]  ||||||||||||||||||||----  85% Used  (150GB Free)\n  Volume [D:]  ||||||||||----------  50% Used  (500GB Free)\n\n  > [Clean Cache]  > [Purge Logs]  > [Deep Optimize]")
                    .style(Style::default().fg(Color::Rgb(255, 200, 200))),
                inner_rect_space,
            );

            // Sidebar (Active Context)
            let mut list_text = String::new();
            for (name, lang) in self.projects.iter().take(10) {
                list_text.push_str(&format!("{} {}  ·  {}\n", LanguageIdentity::get_icon(lang), name, lang));
            }

            f.render_widget(
                Paragraph::new(list_text)
                    .block(Block::default().borders(Borders::ALL).title(" RECENT PROJECTS "))
                    .style(Style::default().fg(Color::Rgb(200, 200, 200))),
                body_chunks[1],
            );

            // Footer (System Health and Help Menu)
            let footer_chunks = Layout::default()
                .direction(Direction::Horizontal)
                .constraints([Constraint::Percentage(70), Constraint::Percentage(30)])
                .split(chunks[2]);
            
            f.render_widget(
                GradientBorder::new(" SYSTEM HEALTH: CRITICAL VITALITY (98%) ", vec![Color::Rgb(0, 255, 127), Color::Rgb(0, 50, 20)]),
                footer_chunks[0],
            );
            
            f.render_widget(
                Paragraph::new(" Press [?] for Help ")
                    .style(Style::default().fg(Color::Yellow))
                    .block(Block::default().borders(Borders::ALL)),
                footer_chunks[1]
            );
        })?;
        Ok(())
    }
}

fn centered_rect(r: Rect, percent_x: u16, percent_y: u16) -> Rect {
    let popup_layout = Layout::default()
        .direction(Direction::Vertical)
        .constraints([
            Constraint::Percentage((100 - percent_y) / 2),
            Constraint::Percentage(percent_y),
            Constraint::Percentage((100 - percent_y) / 2),
        ])
        .split(r);

    Layout::default()
        .direction(Direction::Horizontal)
        .constraints([
            Constraint::Percentage((100 - percent_x) / 2),
            Constraint::Percentage(percent_x),
            Constraint::Percentage((100 - percent_x) / 2),
        ])
        .split(popup_layout[1])[1]
}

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
use sysinfo::Disks;
use crate::theme::{AxarPalette, progress_bar};

pub struct Dashboard {
    pub flash_active: bool,
    pub projects: Vec<(String, String)>,
    pub rx: Option<Receiver<TitanEvent>>,
    pub disks: Disks,
    pub logs: Vec<String>,
}

impl Dashboard {
    pub fn new(rx: Option<Receiver<TitanEvent>>) -> Self {
        Self { 
            flash_active: false,
            projects: Vec::new(),
            rx,
            disks: Disks::new_with_refreshed_list(),
            logs: Vec::new(),
        }
    }

    pub fn push_log(&mut self, log: String) {
        if self.logs.len() > 50 {
            self.logs.remove(0);
        }
        self.logs.push(log);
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
        
        self.disks.refresh_list();
        for disk in self.disks.list_mut() {
            disk.refresh();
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
            let header_color = if self.flash_active { Color::White } else { AxarPalette::PRIMARY.into() };
            f.render_widget(
                GradientBorder::new(" AXAR  ·  SYSTEM STATUS ", vec![header_color, AxarPalette::BG_DEEP.into()]),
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
                GradientBorder::new(" PROJECT PULSE ", vec![AxarPalette::SECONDARY.into(), AxarPalette::BG_DEEP.into()]),
                left_chunks[0],
            );
            
            let inner_rect_pulse = centered_rect(left_chunks[0], 90, 80);
            f.render_widget(
                BrailleChart { data: vec![0.1, 0.5, 0.3, 0.8, 0.4, 0.9, 0.2], color: AxarPalette::TERTIARY.into() },
                inner_rect_pulse,
            );

            // Space Management & Cleanup Visualization
            f.render_widget(
                GradientBorder::new(" SPACE MANAGEMENT & CLEANUP ", vec![AxarPalette::ERROR.into(), AxarPalette::BG_DEEP.into()]),
                left_chunks[1],
            );
            
            let inner_rect_space = centered_rect(left_chunks[1], 90, 80);
            let mut space_text = String::new();
            for disk in self.disks.list().iter().take(4) {
                let total = disk.total_space() as f64;
                let used = (total - disk.available_space() as f64).max(0.0);
                let pct = if total > 0.0 { used / total } else { 0.0 };
                let bar = progress_bar(pct, 20);
                
                let fp = disk.mount_point().to_string_lossy();
                let short_path = if fp.len() > 10 { format!("{}...", &fp[..7]) } else { fp.to_string() };
                
                space_text.push_str(&format!("  Volume [{:8}] {}  {:.0}% Used  ({:.0}GB Free)\n", 
                    short_path, bar, pct * 100.0, disk.available_space() as f64 / 1_000_000_000.0));
            }
            if space_text.is_empty() {
                space_text.push_str("  No volumes detected.\n");
            }
            space_text.push_str("\n  > [Clean Cache]  > [Purge Logs]  > [Deep Optimize]");

            f.render_widget(
                Paragraph::new(space_text)
                    .style(Style::default().fg(AxarPalette::TEXT_SECONDARY.into())),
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
                    .style(Style::default().fg(AxarPalette::TEXT_PRIMARY.into())),
                body_chunks[1],
            );

            // Footer (System Health and Help Menu)
            let footer_chunks = Layout::default()
                .direction(Direction::Horizontal)
                .constraints([Constraint::Percentage(20), Constraint::Percentage(60), Constraint::Percentage(20)])
                .split(chunks[2]);
            
            f.render_widget(
                GradientBorder::new(" SYSTEM VITALITY ", vec![AxarPalette::SUCCESS.into(), AxarPalette::BG_DEEP.into()]),
                footer_chunks[0],
            );
            
            let log_text = self.logs.iter().rev().take(3).cloned().collect::<Vec<_>>().join("\n");
            f.render_widget(
                Paragraph::new(log_text)
                    .style(Style::default().fg(AxarPalette::TEXT_MUTED.into()))
                    .block(Block::default().borders(Borders::ALL).title(" RUNTIME EVENT LOGS ")),
                footer_chunks[1]
            );

            f.render_widget(
                Paragraph::new(" Press [?] for Help ")
                    .style(Style::default().fg(AxarPalette::WARNING.into()))
                    .block(Block::default().borders(Borders::ALL)),
                footer_chunks[2]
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

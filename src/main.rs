mod engine;
mod storage;
mod tui;

use crate::tui::Dashboard;
use crate::engine::TitanDispatcher;
use ratatui::{backend::CrosstermBackend, Terminal};
use std::io::stdout;
use std::path::PathBuf;

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let (dispatcher, rx) = TitanDispatcher::new();
    
    // Start discovery in background
    dispatcher.start_discovery(
        vec![std::env::current_dir().unwrap()],
        PathBuf::from("axar.db")
    );

    // Default: Cinematic TUI Mode
    let mut terminal = Terminal::new(CrosstermBackend::new(stdout()))?;
    let mut dashboard = Dashboard::new(Some(rx));
    
    // Main Loop
    // In a production app, this would be an event loop (e.g., using crossterm event polling)
    for _ in 0..100 {
        dashboard.update();
        dashboard.draw(&mut terminal)?;
        std::thread::sleep(std::time::Duration::from_millis(50));
    }
    
    Ok(())
}

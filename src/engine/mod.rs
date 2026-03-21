pub mod discovery;
pub mod crawler;
pub mod search;
pub mod scheduler;
pub mod tasks;
pub mod ast;
pub mod plugins;


use std::sync::mpsc::{self, Receiver, Sender};
use crate::engine::discovery::DiscoveryEngine;
use crate::storage::db::Database;
use std::path::PathBuf;

pub enum TitanEvent {
    DiscoveryStarted,
    ProjectFound { name: String, path: String, lang: String },
    DiscoveryFinished { total: usize },
    SearchRequest { query: String },
}

pub struct TitanDispatcher {
    pub tx: Sender<TitanEvent>,
}

impl TitanDispatcher {
    pub fn new() -> (Self, Receiver<TitanEvent>) {
        let (tx, rx) = mpsc::channel();
        (Self { tx }, rx)
    }

    pub fn start_discovery(&self, roots: Vec<PathBuf>, db_path: PathBuf) {
        let tx = self.tx.clone();
        std::thread::spawn(move || {
            let _ = tx.send(TitanEvent::DiscoveryStarted);
            
            let db = Database::open(&db_path).expect("Failed to open AXAR database");
            let engine = DiscoveryEngine::new(roots);
            
            // In a real implementation, DiscoveryEngine should take a callback or use this tx
            // For now, we simulate the streaming behavior for Phase 3 integration
            let count = engine.run(&db);
            
            let _ = tx.send(TitanEvent::DiscoveryFinished { total: count });
        });
    }
}

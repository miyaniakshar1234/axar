pub mod discovery;
pub mod crawler;
pub mod search;
pub mod scheduler;
pub mod tasks;
pub mod ast;
pub mod plugins;
pub mod dag;
pub mod scanner;
pub mod ipc;


use std::sync::mpsc::{self, Receiver, Sender};
use crate::engine::discovery::DiscoveryEngine;
use crate::db::Database;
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
            
            let config = crate::db::DbConfig {
                path: db_path.to_string_lossy().into_owned(),
                ..Default::default()
            };
            let mut db = Database::new(config).expect("Failed to open AXAR database");
            db.initialize().expect("Failed to initialize AXAR database migrations");
            let engine = DiscoveryEngine::new(roots);
            
            // In a real implementation, DiscoveryEngine should take a callback or use this tx
            // For now, we simulate the streaming behavior for Phase 3 integration
            let count = engine.run(&db);
            
            let _ = tx.send(TitanEvent::DiscoveryFinished { total: count });
        });
    }
}

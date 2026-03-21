use crate::db::Database;
use rayon::prelude::*;
use std::path::{Path, PathBuf};
use walkdir::WalkDir;
use crate::engine::scanner::detection_rules;

/// Titan Discovery Engine (Rust Component)
/// Orchestrates parallel project detection using Rayon thread pools.
pub struct DiscoveryEngine {
    roots: Vec<PathBuf>,
}

impl DiscoveryEngine {
    pub fn new(roots: Vec<PathBuf>) -> Self {
        Self { roots }
    }

    pub fn run(&self, db: &Database) -> usize {
        // Parallel traversal using Rayon mapped into native Zig execution blocks via C-ABI
        let rules = detection_rules();
        let found_projects: Vec<(String, String, String)> = self.roots
            .par_iter()
            .flat_map(|root| {
                let entries = crate::engine::crawler::crawler_invoke(root);
                
                entries.into_iter()
                    .filter(|e| !is_ignored_str(&e.path))
                    .filter_map(|e| -> Option<(String, String, String)> {
                        let path = Path::new(&e.path);
                        if let Some(file_name) = path.file_name().and_then(|n| n.to_str()) {
                            for rule in &rules {
                                if rule.marker_file.replace("*", "") == file_name || (rule.marker_file.starts_with('*') && file_name.ends_with(&rule.marker_file[1..])) {
                                    let parent = path.parent().unwrap_or(path);
                                    let name = parent.file_name().and_then(|n| n.to_str()).unwrap_or("unknown");
                                    return Some((name.to_string(), parent.to_str().unwrap_or("").to_string(), rule.language.to_string()));
                                }
                            }
                        }
                        None
                    })
                    .collect::<Vec<_>>()
            })
            .collect();

        let count = found_projects.len();
        for (name, path, lang) in found_projects {
            let _ = db.insert_project(path.as_str(), name.as_str(), lang.as_str());
        }
        count
    }
}

fn is_ignored(entry: &walkdir::DirEntry) -> bool {
    entry.file_name()
         .to_str()
         .map(|s| s.starts_with('.') || s == "node_modules" || s == "target" || s == "vendor")
         .unwrap_or(false)
}

fn is_ignored_str(path: &str) -> bool {
    path.contains("/.") || path.contains("\\.") || path.contains("node_modules") || path.contains("target") || path.contains("vendor")
}

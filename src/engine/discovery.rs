use crate::storage::db::Database;
use rayon::prelude::*;
use std::path::{Path, PathBuf};
use walkdir::WalkDir;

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
        // Parallel traversal using Rayon (Parallelengine.md Part Four)
        let found_projects: Vec<(String, String, String)> = self.roots
            .par_iter()
            .flat_map(|root| {
                WalkDir::new(root)
                    .max_depth(5) // Performance optimization for first-pass discovery
                    .into_iter()
                    .filter_entry(|e| !is_ignored(e))
                    .filter_map(|e| e.ok())
                    .filter(|e| is_project_root(e.path()))
                    .map(|e| {
                        let path = e.path().parent().unwrap_or(e.path());
                        let name = path.file_name().and_then(|n| n.to_str()).unwrap_or("unknown");
                        let lang = detect_lang(e.path());
                        (name.to_string(), path.to_str().unwrap_or("").to_string(), lang)
                    })
                    .collect::<Vec<_>>()
            })
            .collect();

        let count = found_projects.len();
        for (name, path, lang) in found_projects {
            let _ = db.insert_project(&name, &path, &lang);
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

fn is_project_root(path: &Path) -> bool {
    const MARKERS: &[&str] = &["Cargo.toml", "package.json", "go.mod", "requirements.txt", "pyproject.toml"];
    path.file_name()
        .and_then(|n| n.to_str())
        .map(|s| MARKERS.contains(&s))
        .unwrap_or(false)
}

fn detect_lang(path: &Path) -> String {
    match path.file_name().and_then(|n| n.to_str()) {
        Some("Cargo.toml") => "Rust".to_string(),
        Some("package.json") => "JavaScript/TypeScript".to_string(),
        Some("go.mod") => "Go".to_string(),
        Some("requirements.txt") | Some("pyproject.toml") => "Python".to_string(),
        _ => "Unknown".to_string(),
    }
}

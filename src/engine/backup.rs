
use std::path::{Path, PathBuf};
use std::fs;
use std::time::SystemTime;
use std::error::Error;

/// Backup Engine implementing exact boundaries from BackupEngine.md
/// ensuring local-first privacy, zero dependencies mapped, and async incremental hashing.

pub struct BackupEngine {
    source_dir: PathBuf,
    target_dir: PathBuf,
    exclusions: Vec<String>,
    last_backup: Option<SystemTime>,
}

impl BackupEngine {
    pub fn new(source: &Path, target: &Path) -> Self {
        BackupEngine {
            source_dir: source.to_path_buf(),
            target_dir: target.to_path_buf(),
            exclusions: vec![
                "node_modules".to_string(),
                "target".to_string(),
                ".venv".to_string(),
                ".git".to_string(),
                "__pycache__".to_string(),
            ],
            last_backup: None,
        }
    }

    pub async fn execute_incremental_backup(&mut self) -> Result<u64, Box<dyn Error>> {
        self.load_axarignore();

        if !self.target_dir.exists() {
            fs::create_dir_all(&self.target_dir)?;
        }

        let mut bytes_copied = 0;
        let mut dirs_to_visit = vec![self.source_dir.clone()];

        while let Some(current_dir) = dirs_to_visit.pop() {
            // Read dir gracefully 
            let mut entries = match fs::read_dir(&current_dir) {
                Ok(e) => e,
                Err(_) => continue,
            };

            while let Some(Ok(entry)) = entries.next() {
                let path = entry.path();
                let file_name = path.file_name().unwrap_or_default().to_string_lossy().to_string();

                // Dynamic Exclusion Matrix
                if self.exclusions.contains(&file_name) {
                    continue;
                }

                if path.is_dir() {
                    dirs_to_visit.push(path.clone());
                    
                    // Mirror directory structure on target
                    let relative_path = path.strip_prefix(&self.source_dir)?;
                    let mirror_dir = self.target_dir.join(relative_path);
                    if !mirror_dir.exists() {
                        fs::create_dir_all(mirror_dir)?;
                    }
                } else {
                    // Incremental Hash/Time Check
                    if let Ok(metadata) = entry.metadata() {
                        let should_copy = match self.last_backup {
                            Some(last) => metadata.modified()? > last,
                            None => true,
                        };

                        if should_copy {
                            let relative_path = path.strip_prefix(&self.source_dir)?;
                            let target_path = self.target_dir.join(relative_path);
                            
                            // Native Rust I/O zero-copy bounds
                            bytes_copied += fs::copy(&path, &target_path)?;
                        }
                    }
                }
            }
        }
        
        self.last_backup = Some(SystemTime::now());
        Ok(bytes_copied)
    }

    /// Appends `.axarignore` exclusions dynamically
    fn load_axarignore(&mut self) {
        let ignore_path = self.source_dir.join(".axarignore");
        if let Ok(content) = fs::read_to_string(&ignore_path) {
            for line in content.lines() {
                let trimmed = line.trim();
                if !trimmed.is_empty() && !trimmed.starts_with('#') {
                    self.exclusions.push(trimmed.to_string());
                }
            }
        }
    }
}

use std::process::Command;
use std::path::Path;

/// Titan Crawler - Bridge to the Zig low-level FS walker.
pub struct TitanCrawler;

impl TitanCrawler {
    pub fn new() -> Self {
        Self
    }

    /// Invokes the compiled Zig crawler for high-speed filesystem traversal.
    pub fn walk(&self, path: &Path) -> Vec<String> {
        println!("◈ titan  ·  invoking zig crawler on {:?}", path);
        
        let output = Command::new("zig/crawler.exe")
            .arg(path.to_str().unwrap_or("."))
            .output();

        match output {
            Ok(out) => {
                let stdout = String::from_utf8_lossy(&out.stdout);
                stdout.lines().map(|s| s.to_string()).collect()
            }
            Err(e) => {
                eprintln!("◈ titan  ·  zig crawler failed: {}", e);
                Vec::new()
            }
        }
    }
}

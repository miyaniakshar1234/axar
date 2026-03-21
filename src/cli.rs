use clap::{Parser, Subcommand};

#[derive(Parser)]
#[command(name = "axar")]
#[command(about = "AXAR Titan Epoch: The Polyglot Execution Engine", long_about = None)]
pub struct Cli {
    #[command(subcommand)]
    pub command: Option<Commands>,
}

#[derive(Subcommand)]
pub enum Commands {
    /// Bypasses the TUI, runs the DAG, and dumps JSON to stdout
    Engine {
        #[arg(short, long)]
        scan: String,
    },
    /// Manually spins up the Python daemon IPC
    Brain {
        #[arg(short, long)]
        wake: bool,
    },
    /// Triggers the Zstd+AES pipeline
    Vault {
        #[arg(long)]
        backup: bool,
        #[arg(long)]
        crypt: bool,
    },
}

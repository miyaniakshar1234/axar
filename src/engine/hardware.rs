use sysinfo::System;

#[derive(Debug, Clone)]
pub struct HardwareSpecs {
    pub logical_cores: usize,
    pub physical_cores: usize,
    pub total_ram_mb: u64,
    pub os_name: String,
}

/// Task T01: Hardware Scanner
/// Scans host hardware synchronously for the primary DAG layer block 0 in parallel engine execution.
pub fn scan_hardware() -> HardwareSpecs {
    let mut sys = System::new_all();
    sys.refresh_all();
    
    HardwareSpecs {
        logical_cores: sys.cpus().len(),
        physical_cores: sys.physical_core_count().unwrap_or(1),
        total_ram_mb: sys.total_memory() / 1_048_576,
        os_name: System::name().unwrap_or_else(|| "Unknown OS".to_string()),
    }
}

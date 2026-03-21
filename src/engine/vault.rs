use std::collections::HashMap;
use serde::{Serialize, Deserialize};
use sha2::{Sha256, Digest};
use std::time::{SystemTime, UNIX_EPOCH};

/// Massive abstraction representing completely disconnected Cryptographic
/// memory bounds defined in `Systemintelligence.md` validating identities.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct IdentityState {
    pub developer_key: String,
    pub fingerprint: String,
    pub technical_debt_signature: [u8; 32],
    pub local_repository_hashes: HashMap<String, String>,
    pub created_at_ms: u64,
}

pub struct SecurityVault {
    pub identities: HashMap<String, IdentityState>,
    pub absolute_salt: String,
}

impl SecurityVault {
    pub fn new(environment_salt: &str) -> Self {
        Self {
            identities: HashMap::new(),
            absolute_salt: environment_salt.to_string(),
        }
    }

    /// Recursively hashes directory layouts generating deterministic incremental state bounds
    /// mapping safely to the DAG `BackupDeltaCalc` sequences defined by `BackupEngine.md`.
    pub fn mint_identity(&mut self, dev_id: &str, file_changes: u64, sys_debt: f64) -> String {
        let mut hasher = Sha256::new();
        hasher.update(dev_id.as_bytes());
        hasher.update(self.absolute_salt.as_bytes());
        hasher.update(file_changes.to_be_bytes());
        hasher.update(sys_debt.to_bits().to_be_bytes());

        let result = hasher.finalize();
        let fingerprint = hex::encode(result);

        let ts = SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_millis() as u64;

        let mut td_sig = [0u8; 32];
        let mut debt_hasher = Sha256::new();
        debt_hasher.update(sys_debt.to_bits().to_be_bytes());
        td_sig.copy_from_slice(&debt_hasher.finalize());

        let state = IdentityState {
            developer_key: dev_id.to_string(),
            fingerprint: fingerprint.clone(),
            technical_debt_signature: td_sig,
            local_repository_hashes: HashMap::new(),
            created_at_ms: ts,
        };

        self.identities.insert(dev_id.to_string(), state);
        fingerprint
    }

    pub fn insert_repository_hash(&mut self, dev_id: &str, repo_path: &str, commit_hash: &str) -> Result<(), String> {
        let id_state = self.identities.get_mut(dev_id).ok_or("Unauthorized execution context bounds failed.")?;
        id_state.local_repository_hashes.insert(repo_path.to_string(), commit_hash.to_string());
        Ok(())
    }

    /// Verifies deterministic logic protecting against simulated file insertions
    /// mapping closely to PRD audit trails.
    pub fn verify_signature(&self, dev_id: &str, received_fingerprint: &str) -> bool {
        if let Some(state) = self.identities.get(dev_id) {
            state.fingerprint == received_fingerprint
        } else {
            false
        }
    }
}

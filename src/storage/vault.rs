// Cryptographic variables for AXAR backup state
use std::path::{Path, PathBuf};
use std::fs::File;
use std::io::{Read, Write};

pub struct VaultManager {
    vault_path: PathBuf,
}

impl VaultManager {
    pub fn new(vault_path: &Path) -> Self {
        if !vault_path.exists() {
            std::fs::create_dir_all(vault_path).unwrap();
        }
        Self { vault_path: vault_path.to_path_buf() }
    }

    /// High-speed Zstd file compression followed by AES-256-GCM symmetric encryption.
    pub fn backup_file(&self, file_path: &Path, machine_uuid_salt: &[u8]) -> Result<(), String> {
        let mut source = File::open(file_path).map_err(|e| e.to_string())?;
        let mut buffer = Vec::new();
        source.read_to_end(&mut buffer).map_err(|e| e.to_string())?;

        // 1. Blake3 hashing for deduplication
        let hash = blake3::hash(&buffer).to_hex();
        
        let out_path = self.vault_path.join(format!("{}.axvault", hash));
        if out_path.exists() {
            return Ok(()); // Already backed up (Deduplication hit)
        }

        // 2. Zstd Compression (Level 3 - Asymmetric Fast Write)
        let compressed = zstd::bulk::compress(&buffer, 3).map_err(|e| e.to_string())?;

        // 3. AES-GCM Encrypt with key derived from machine_uuid_salt
        use ring::aead;
        use ring::rand::{SystemRandom, SecureRandom};

        let mut key_bytes = [0u8; 32];
        let blake_salt = blake3::hash(machine_uuid_salt);
        key_bytes.copy_from_slice(blake_salt.as_bytes());

        let unbound_key = aead::UnboundKey::new(&aead::AES_256_GCM, &key_bytes).map_err(|_| "Key err")?;
        let less_safe_key = aead::LessSafeKey::new(unbound_key);

        let mut rand_iv = [0u8; 12];
        SystemRandom::new().fill(&mut rand_iv).map_err(|_| "RNG err")?;
        let nonce = aead::Nonce::try_assume_unique_for_key(&rand_iv).map_err(|_| "Nonce err")?;

        let mut in_out = compressed.clone();
        less_safe_key.seal_in_place_append_tag(nonce, aead::Aad::empty(), &mut in_out).map_err(|_| "Encrypt err")?;

        let mut final_blob = rand_iv.to_vec();
        final_blob.extend(in_out);

        let mut out = File::create(out_path).map_err(|e| e.to_string())?;
        out.write_all(&final_blob).map_err(|e| e.to_string())?;

        Ok(())
    }
}

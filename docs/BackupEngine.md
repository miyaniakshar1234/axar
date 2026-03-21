# AXAR — Backup Engine Design
> The feature that solves a problem developers have suffered for decades.
> **Created by: Aksharbhai Miyani**

---

## The Problem This Solves

Every developer eventually needs to back up their projects. The experience is universally painful:

```
WHAT DEVELOPERS CURRENTLY DO:
──────────────────────────────
1. Plug in external drive
2. Open file manager
3. Hunt for projects across ~/projects, ~/Desktop, ~/Documents, D:/, etc.
4. Realize node_modules will make each project 10-100x larger than needed
5. Start deleting node_modules from each project one by one
6. Windows: "calculating items to delete..." 10 minutes per project
7. Do this for 50+ projects
8. Eventually give up
9. Backup never happens
10. Hard drive dies. Data lost.

OR:

1. Copy everything including node_modules
2. Run out of space on the backup drive
3. Backup never completes
```

AXAR's backup engine eliminates every one of these pain points.

---

## The Solution — Design Overview

```
axar backup
────────────
1. AXAR already knows where all your projects are (from continuous scanning)
2. AXAR knows which directories are restorable dependencies
3. AXAR copies everything in parallel, excluding dependencies during the copy
4. Dependencies are NEVER copied and NEVER deleted from source
5. Everything that matters is preserved
6. Full restoration is one command on any new machine
```

The critical insight: **never touch the dependencies at all.** Don't delete them. Don't copy them. Simply skip them during the copy operation. One pass. Fast.

---

## Dependency Exclusion Logic

### Built-in Exclusions (Always Applied)

These are automatically excluded because they are 100% restorable from a manifest file:

```
Node.js / JavaScript / TypeScript:
  node_modules/          → npm install / yarn / pnpm install

Python:
  .venv/                 → pip install -r requirements.txt
  venv/                  → pip install -r requirements.txt
  env/                   → pip install -r requirements.txt
  __pycache__/           → Python regenerates automatically
  *.pyc                  → Python regenerates automatically
  .eggs/                 → python setup.py install
  *.egg-info/            → python setup.py install
  dist-info/             → regenerated on install

Rust:
  target/                → cargo build

Go:
  vendor/ (if using vendor mode) → go mod vendor

Java:
  .gradle/               → gradle build
  build/                 → gradle build / mvn package
  target/ (Maven)        → mvn package
  .m2/ (if in project)   → mvn install

Frontend Build Outputs (all regeneratable):
  dist/                  → npm run build
  .next/                 → next build
  .nuxt/                 → nuxt build
  out/                   → next export
  .svelte-kit/           → svelte-kit build
  .output/               → nuxt build
  public/static/         → gatsby build (if generated)

Ruby:
  vendor/bundle/         → bundle install

PHP:
  vendor/                → composer install

Dart/Flutter:
  .dart_tool/            → flutter pub get
  .pub-cache/            → flutter pub get
  build/                 → flutter build

OS artifacts (never needed):
  .DS_Store              → macOS metadata
  Thumbs.db              → Windows thumbnail cache
  desktop.ini            → Windows folder config
  *.swp                  → Vim swap files
  *.swo                  → Vim swap files
  .idea/ (optional)      → IDE config, user preference
  .vscode/ (optional)    → IDE config, user preference
```

### User-Configurable Exclusions

In `~/.axar/config.yml`:
```yaml
backup:
  additional_exclude:
    - "*.log"
    - "logs/"
    - "*.tmp"
  never_exclude:
    - ".env.example"   # force-include even if matches a pattern
```

In `.axar.yml` per project:
```yaml
backup:
  exclude:
    - "test-fixtures/"   # large test data
    - "*.mp4"            # video assets
  include:
    - ".env.example"     # usually excluded, force include
```

---

## Backup Engine Architecture

### Rust Implementation

```rust
use rayon::prelude::*;
use std::path::{Path, PathBuf};
use std::fs;
use walkdir::WalkDir;

pub struct BackupEngine {
    source_projects: Vec<ProjectInfo>,
    destination: PathBuf,
    exclusion_patterns: ExclusionSet,
    session_id: String,
    db: Arc<Database>,
}

impl BackupEngine {
    pub fn run(&self, tx: Sender<BackupProgress>) -> Result<BackupSummary> {

        // Phase 1: Pre-flight analysis
        let analysis = self.analyze_backup()?;
        tx.send(BackupProgress::AnalysisComplete(analysis))?;

        // Phase 2: Parallel copy with exclusions
        let results: Vec<ProjectBackupResult> = self.source_projects
            .par_iter()                    // rayon parallel iterator
            .map(|project| {
                self.backup_project(project, &tx)
            })
            .collect();

        // Phase 3: Write manifest
        let manifest = self.write_manifest(&results)?;

        // Phase 4: Verify integrity
        let verification = self.verify_backup(&results)?;

        Ok(BackupSummary {
            session_id: self.session_id.clone(),
            projects_backed_up: results.len(),
            total_source_size: results.iter().map(|r| r.source_size).sum(),
            total_copied_size: results.iter().map(|r| r.copied_size).sum(),
            total_excluded_size: results.iter().map(|r| r.excluded_size).sum(),
            manifest_path: manifest,
            verification_passed: verification.all_passed,
        })
    }

    fn backup_project(
        &self,
        project: &ProjectInfo,
        tx: &Sender<BackupProgress>
    ) -> ProjectBackupResult {

        let dest = self.destination.join(&project.name);

        let mut copied_bytes = 0u64;
        let mut excluded_bytes = 0u64;
        let mut file_count = 0u64;

        for entry in WalkDir::new(&project.path)
            .follow_links(false)
            .into_iter()
            .filter_entry(|e| !self.should_exclude(e.path()))
        {
            let entry = match entry { Ok(e) => e, Err(_) => continue };

            if entry.file_type().is_file() {
                let rel = entry.path().strip_prefix(&project.path).unwrap();
                let dest_file = dest.join(rel);

                if let Some(parent) = dest_file.parent() {
                    fs::create_dir_all(parent).ok();
                }

                match fs::copy(entry.path(), &dest_file) {
                    Ok(bytes) => {
                        copied_bytes += bytes;
                        file_count += 1;
                        // Report progress every 100 files
                        if file_count % 100 == 0 {
                            tx.send(BackupProgress::FilesCopied {
                                project: project.name.clone(),
                                count: file_count,
                                bytes: copied_bytes,
                            }).ok();
                        }
                    },
                    Err(e) => {
                        // Log but don't abort entire project backup
                        eprintln!("Warning: failed to copy {:?}: {}", entry.path(), e);
                    }
                }
            }
        }

        ProjectBackupResult {
            project_id: project.id.clone(),
            project_name: project.name.clone(),
            source_path: project.path.clone(),
            dest_path: dest,
            copied_size: copied_bytes,
            excluded_size: excluded_bytes,
            file_count,
            restore_command: self.detect_restore_command(project),
            status: BackupStatus::Success,
        }
    }

    fn should_exclude(&self, path: &Path) -> bool {
        // Check if this path matches any exclusion pattern
        if let Some(name) = path.file_name().and_then(|n| n.to_str()) {
            self.exclusion_patterns.matches(name)
        } else {
            false
        }
    }
}
```

### Progress Reporting to TUI

The backup engine communicates progress via a Rust channel to the TUI layer:

```rust
pub enum BackupProgress {
    AnalysisComplete(BackupAnalysis),
    ProjectStarted { name: String, estimated_size: u64 },
    FilesCopied { project: String, count: u64, bytes: u64 },
    ProjectComplete { name: String, copied: u64, excluded: u64 },
    ProjectFailed { name: String, error: String },
    VerificationStarted,
    VerificationComplete { passed: u64, failed: u64 },
    Complete(BackupSummary),
}
```

---

## The TUI Experience

### Pre-Backup Analysis Screen

```
◈ axar › backup ────────────────────────────────────────────────────

  analyzing your projects...

  found 94 projects across 7 locations

  ┌── RAW SIZE vs BACKUP SIZE ──────────────────────────────────────┐
  │                                                                 │
  │  raw total              847 GB   (everything including deps)   │
  │  actual code             224 GB  (what you actually wrote)     │
  │  dependencies            623 GB  (73% — npm, pip, cargo, etc)  │
  │                                                                 │
  │  backup will copy:       224 GB                                │
  │  backup will skip:       623 GB  (fully restorable)            │
  │                                                                 │
  │  space savings:          73%     ██████████████████████░░░░░░  │
  │                                                                 │
  └─────────────────────────────────────────────────────────────────┘

  ┌── DESTINATIONS ─────────────────────────────────────────────────┐
  │                                                                 │
  │  [1]  Samsung T7 SSD (E:/)     →  476 GB free   ✓ sufficient  │
  │  [2]  Seagate HDD (F:/)        →  1.2 TB free   ✓ sufficient  │
  │  [3]  Custom path...                                            │
  │                                                                 │
  └─────────────────────────────────────────────────────────────────┘

  select destination [1/2/3]:  _

  estimated time:  6–9 minutes
```

### Live Backup Screen

```
◈ axar › backup › running ──────────────────────────────────────────

  backing up 94 projects → Samsung T7 SSD (E:/)

  overall progress
  ████████████████████████░░░░░░░░  74%   70 of 94 projects

  ┌── LIVE ─────────────────────────────────────────────────────────┐
  │  ◉  my-startup              copying...    847 files  progress  │
  │     [████████████████░░░░░░]  67%                              │
  └─────────────────────────────────────────────────────────────────┘

  ┌── COMPLETED ────────────────────────────────────────────────────┐
  │  ✓  rust-adventure          done    12 MB    skipped 89 MB     │
  │  ✓  ml-experiments          done    89 MB    skipped 1.2 GB    │
  │  ✓  freelance-2022          done     4 MB    skipped 340 MB    │
  │  ✓  portfolio               done     2 MB    skipped  45 MB    │
  │  ... 66 more                                                    │
  └─────────────────────────────────────────────────────────────────┘

  speed           2.3 GB/min
  copied so far   61 GB
  skipped so far  487 GB  (dependencies — not copying)
  elapsed         3m 14s
  estimated left  ~4 minutes

  [P] pause   [ESC] cancel (completed projects are saved)
```

### Completion Screen

```
◈ axar › backup › complete ─────────────────────────────────────────

  ✓  backup complete

  ┌── SUMMARY ──────────────────────────────────────────────────────┐
  │                                                                 │
  │  94 projects backed up successfully                             │
  │  0 errors                                                       │
  │                                                                 │
  │  copied          224 GB  →  E:/axar-backup-2024-03-14/         │
  │  skipped         623 GB  (dependencies — fully restorable)     │
  │  space saved      73%                                           │
  │                                                                 │
  │  time taken       6 minutes 23 seconds                         │
  │  avg speed        2.3 GB/min                                   │
  │  integrity check  ✓ all checksums verified                     │
  │                                                                 │
  └─────────────────────────────────────────────────────────────────┘

  ┌── HOW TO RESTORE ───────────────────────────────────────────────┐
  │                                                                 │
  │  on any new machine, run:                                       │
  │                                                                 │
  │  axar restore E:/axar-backup-2024-03-14/                       │
  │                                                                 │
  │  AXAR will:                                                     │
  │  → copy all 94 projects to their correct locations             │
  │  → detect each project's type automatically                    │
  │  → run the correct install command for each:                   │
  │    npm install / pip install / cargo build / go mod download   │
  │                                                                 │
  └─────────────────────────────────────────────────────────────────┘

  [V] view backup contents   [R] test restore (dry run)   [ESC] home
```

---

## Restore Engine

### How Restoration Works

```
1. User runs: axar restore /path/to/backup

2. AXAR reads axar-manifest.json from backup root
   Validates: version compatibility, checksum availability

3. For each project in manifest:
   a. Copy files from backup to target location (parallel)
   b. Verify checksums match
   c. Run restore command

4. Restore commands by project type:
   TypeScript/JavaScript:
     has package-lock.json  → npm ci
     has yarn.lock          → yarn install --frozen-lockfile
     has pnpm-lock.yaml     → pnpm install --frozen-lockfile
     else                   → npm install

   Python:
     has requirements.txt   → pip install -r requirements.txt
     has pyproject.toml     → pip install -e .
     has Pipfile            → pipenv install

   Rust:
     has Cargo.toml         → cargo build

   Go:
     has go.mod             → go mod download

   Java (Maven):
     has pom.xml            → mvn dependency:resolve

   Java (Gradle):
     has build.gradle       → gradle dependencies

   PHP:
     has composer.json      → composer install

   Ruby:
     has Gemfile            → bundle install
```

### Restore TUI

```
◈ axar › restore ────────────────────────────────────────────────────

  restoring from: E:/axar-backup-2024-03-14/
  destination:    ~/projects/

  ████████████████████████████░░░░  88%   83 of 94 projects

  ┌── CURRENT ──────────────────────────────────────────────────────┐
  │  ◉  my-startup         copying files...    73%                 │
  └─────────────────────────────────────────────────────────────────┘

  ┌── INSTALLING DEPENDENCIES ──────────────────────────────────────┐
  │  ✓  rust-adventure     cargo build         completed 2m ago    │
  │  ✓  ml-experiments     pip install         completed 3m ago    │
  │  ⟳  api-server         npm ci              running...          │
  └─────────────────────────────────────────────────────────────────┘

  all 94 projects will be fully operational when complete.
  estimated: 18 minutes remaining (dependency installation)
```

---

## Incremental Backup

After the first full backup, subsequent backups are incremental:

### Change Detection Algorithm

```
For each project:
1. Check git status:
   - Any uncommitted changes → backup
   - Any new commits since last backup → backup
   - Clean, no new commits → skip (unless forced)

2. Check file modification times:
   - Any file in project newer than last_backup_at → backup
   - No files changed → skip

3. Always backup regardless:
   - Projects that have never been backed up
   - Projects where backup destination file is missing
```

### Incremental Performance

```
First backup (100 projects):    6–9 minutes
Incremental (10 changed):       45 seconds
```

---

## Security Considerations

### What AXAR Never Backs Up by Default

Even in a manual "include everything" mode, AXAR warns about:
- `.env` files containing real secrets
- Private key files (`*.pem`, `*.key`, `id_rsa`, etc.)
- Files matching common secret patterns (`*_secret*`, `*_private*`)

AXAR shows a warning and requires explicit confirmation before backing up files that might contain secrets.

### Backup Encryption (Future Feature)

v1.1 will add optional AES-256 encryption of backup archives for storage on untrusted external drives or cloud storage.

---

*Document Version: 1.0*
*Author: Aksharbhai Miyani*
*Project: AXAR*

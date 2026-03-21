// ============================================================================
// AXAR Go Backup Service — Full backup lifecycle management
// From BackupEngine.md: "Reliable backup with manifest, checksums, incremental"
// the character of your code. the character of you.
// ============================================================================

package backup

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"math"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

// ============================================================================
// Backup Configuration
// ============================================================================

// BackupConfig controls backup behavior
type BackupConfig struct {
	SourceDir       string   `json:"source_dir"`
	DestinationDir  string   `json:"destination_dir"`
	ExcludePatterns []string `json:"exclude_patterns"`
	MaxFileSizeMB   int      `json:"max_file_size_mb"`
	Incremental     bool     `json:"incremental"`
	ComputeChecksum bool     `json:"compute_checksum"`
	DryRun          bool     `json:"dry_run"`
	Workers         int      `json:"workers"`
	RetainCount     int      `json:"retain_count"` // keep last N backups
}

// DefaultBackupConfig returns production defaults
func DefaultBackupConfig() BackupConfig {
	return BackupConfig{
		ExcludePatterns: []string{
			"node_modules", ".git", "__pycache__", ".venv", "target",
			"build", "dist", ".next", ".nuxt", "vendor", ".gradle",
			"zig-cache", "zig-out", "*.tmp", "*.log", "*.swp",
		},
		MaxFileSizeMB:   100,
		Incremental:     true,
		ComputeChecksum: true,
		Workers:         4,
		RetainCount:     5,
	}
}

// ============================================================================
// Backup State Machine
// ============================================================================

// BackupState represents the current backup lifecycle state
type BackupState int

const (
	StateIdle BackupState = iota
	StatePlanning
	StateCopying
	StateVerifying
	StateManifesting
	StateCompleted
	StateFailed
	StateCancelled
)

func (s BackupState) String() string {
	names := []string{"IDLE", "PLANNING", "COPYING", "VERIFYING", "MANIFESTING", "COMPLETED", "FAILED", "CANCELLED"}
	if int(s) < len(names) {
		return names[s]
	}
	return "UNKNOWN"
}

// ============================================================================
// File Entry
// ============================================================================

// FileEntry represents a single file in the backup
type FileEntry struct {
	RelativePath string    `json:"relative_path"`
	AbsolutePath string    `json:"-"`
	SizeBytes    int64     `json:"size_bytes"`
	ModifiedAt   time.Time `json:"modified_at"`
	Checksum     string    `json:"checksum,omitempty"`
	IsDir        bool      `json:"is_dir"`
	Permissions  string    `json:"permissions"`
	Status       string    `json:"status"` // pending, copied, skipped, failed
	Error        string    `json:"error,omitempty"`
}

// ============================================================================
// Backup Manifest
// ============================================================================

// Manifest is the backup metadata record
type Manifest struct {
	ID            string       `json:"id"`
	SourceDir     string       `json:"source_dir"`
	DestDir       string       `json:"dest_dir"`
	CreatedAt     time.Time    `json:"created_at"`
	CompletedAt   time.Time    `json:"completed_at,omitempty"`
	TotalFiles    int          `json:"total_files"`
	TotalBytes    int64        `json:"total_bytes"`
	CopiedFiles   int          `json:"copied_files"`
	CopiedBytes   int64        `json:"copied_bytes"`
	SkippedFiles  int          `json:"skipped_files"`
	FailedFiles   int          `json:"failed_files"`
	DurationMs    int64        `json:"duration_ms"`
	Incremental   bool         `json:"incremental"`
	Checksum      string       `json:"checksum"` // SHA-256 of manifest
	State         string       `json:"state"`
	Entries       []FileEntry  `json:"entries"`
	Config        BackupConfig `json:"config"`
}

// ============================================================================
// Progress Event
// ============================================================================

// ProgressEvent reports backup progress
type ProgressEvent struct {
	State         BackupState `json:"state"`
	TotalFiles    int         `json:"total_files"`
	ProcessedFiles int        `json:"processed_files"`
	TotalBytes    int64       `json:"total_bytes"`
	ProcessedBytes int64      `json:"processed_bytes"`
	CurrentFile   string      `json:"current_file"`
	Percentage    float64     `json:"percentage"`
	BytesPerSec   float64     `json:"bytes_per_sec"`
	EstimatedETA  string      `json:"estimated_eta"`
	Errors        int         `json:"errors"`
}

// ============================================================================
// Backup Engine
// ============================================================================

// BackupEngine manages the backup lifecycle
type BackupEngine struct {
	config     BackupConfig
	state      BackupState
	mu         sync.RWMutex
	entries    []FileEntry
	manifest   *Manifest
	progressCh chan ProgressEvent
	cancelFunc context.CancelFunc

	// Statistics
	filesProcessed atomic.Int64
	bytesProcessed atomic.Int64
	errorCount     atomic.Int64
	startTime      time.Time
}

// NewBackupEngine creates a new backup engine
func NewBackupEngine(config BackupConfig) *BackupEngine {
	return &BackupEngine{
		config:     config,
		state:      StateIdle,
		progressCh: make(chan ProgressEvent, 100),
	}
}

// Progress returns the progress channel for monitoring
func (be *BackupEngine) Progress() <-chan ProgressEvent {
	return be.progressCh
}

// State returns the current backup state
func (be *BackupEngine) State() BackupState {
	be.mu.RLock()
	defer be.mu.RUnlock()
	return be.state
}

func (be *BackupEngine) setState(s BackupState) {
	be.mu.Lock()
	be.state = s
	be.mu.Unlock()
}

// Run executes the full backup lifecycle
func (be *BackupEngine) Run(ctx context.Context) (*Manifest, error) {
	ctx, cancel := context.WithCancel(ctx)
	be.cancelFunc = cancel
	defer cancel()
	defer close(be.progressCh)

	be.startTime = time.Now()

	// Generate backup ID
	backupID := fmt.Sprintf("bak_%d", time.Now().UnixMilli())

	be.manifest = &Manifest{
		ID:          backupID,
		SourceDir:   be.config.SourceDir,
		DestDir:     be.config.DestinationDir,
		CreatedAt:   time.Now(),
		Incremental: be.config.Incremental,
		Config:      be.config,
		State:       "running",
	}

	// Phase 1: Plan
	be.setState(StatePlanning)
	entries, err := be.plan(ctx)
	if err != nil {
		be.setState(StateFailed)
		be.manifest.State = "failed"
		return be.manifest, fmt.Errorf("planning failed: %w", err)
	}
	be.entries = entries
	be.manifest.TotalFiles = len(entries)

	totalBytes := int64(0)
	for _, e := range entries {
		totalBytes += e.SizeBytes
	}
	be.manifest.TotalBytes = totalBytes

	// Phase 2: Copy
	be.setState(StateCopying)
	if err := be.copy(ctx, entries); err != nil {
		be.setState(StateFailed)
		be.manifest.State = "failed"
		return be.manifest, fmt.Errorf("copy failed: %w", err)
	}

	// Phase 3: Verify
	if be.config.ComputeChecksum {
		be.setState(StateVerifying)
		be.verify(ctx, entries)
	}

	// Phase 4: Write manifest
	be.setState(StateManifesting)
	be.manifest.Entries = entries
	be.manifest.CompletedAt = time.Now()
	be.manifest.DurationMs = time.Since(be.startTime).Milliseconds()
	be.manifest.CopiedFiles = int(be.filesProcessed.Load())
	be.manifest.CopiedBytes = be.bytesProcessed.Load()
	be.manifest.FailedFiles = int(be.errorCount.Load())
	be.manifest.SkippedFiles = be.manifest.TotalFiles - be.manifest.CopiedFiles - be.manifest.FailedFiles
	be.manifest.State = "completed"

	if err := be.writeManifest(); err != nil {
		return be.manifest, fmt.Errorf("manifest write failed: %w", err)
	}

	be.setState(StateCompleted)
	return be.manifest, nil
}

// Cancel aborts the backup
func (be *BackupEngine) Cancel() {
	if be.cancelFunc != nil {
		be.cancelFunc()
	}
	be.setState(StateCancelled)
}

// ============================================================================
// Phase 1: Planning
// ============================================================================

func (be *BackupEngine) plan(ctx context.Context) ([]FileEntry, error) {
	var entries []FileEntry
	maxSize := int64(be.config.MaxFileSizeMB) * 1024 * 1024

	err := filepath.Walk(be.config.SourceDir, func(path string, info os.FileInfo, err error) error {
		if err != nil {
			return nil // Skip inaccessible
		}

		select {
		case <-ctx.Done():
			return ctx.Err()
		default:
		}

		// Check exclusions
		baseName := filepath.Base(path)
		for _, pattern := range be.config.ExcludePatterns {
			matched, _ := filepath.Match(pattern, baseName)
			if matched || baseName == pattern {
				if info.IsDir() {
					return filepath.SkipDir
				}
				return nil
			}
		}

		relPath, _ := filepath.Rel(be.config.SourceDir, path)

		entry := FileEntry{
			RelativePath: filepath.ToSlash(relPath),
			AbsolutePath: path,
			SizeBytes:    info.Size(),
			ModifiedAt:   info.ModTime(),
			IsDir:        info.IsDir(),
			Permissions:  info.Mode().String(),
			Status:       "pending",
		}

		// Skip files exceeding max size
		if !info.IsDir() && info.Size() > maxSize {
			entry.Status = "skipped"
			entry.Error = "exceeds max file size"
		}

		entries = append(entries, entry)
		return nil
	})

	return entries, err
}

// ============================================================================
// Phase 2: Copying
// ============================================================================

func (be *BackupEngine) copy(ctx context.Context, entries []FileEntry) error {
	if be.config.DryRun {
		for i := range entries {
			if entries[i].Status == "pending" {
				entries[i].Status = "dry_run"
			}
		}
		return nil
	}

	// Create destination dir
	if err := os.MkdirAll(be.config.DestinationDir, 0755); err != nil {
		return fmt.Errorf("cannot create destination: %w", err)
	}

	// Process entries with worker pool
	type workItem struct {
		index int
		entry FileEntry
	}

	workCh := make(chan workItem, len(entries))
	var wg sync.WaitGroup

	workers := be.config.Workers
	if workers <= 0 {
		workers = 4
	}

	for w := 0; w < workers; w++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			for item := range workCh {
				select {
				case <-ctx.Done():
					return
				default:
				}

				be.emitProgress(item.entry.RelativePath)

				if item.entry.IsDir {
					destPath := filepath.Join(be.config.DestinationDir, item.entry.RelativePath)
					if err := os.MkdirAll(destPath, 0755); err != nil {
						entries[item.index].Status = "failed"
						entries[item.index].Error = err.Error()
						be.errorCount.Add(1)
					} else {
						entries[item.index].Status = "copied"
						be.filesProcessed.Add(1)
					}
					continue
				}

				if item.entry.Status != "pending" {
					continue
				}

				destPath := filepath.Join(be.config.DestinationDir, item.entry.RelativePath)

				// Ensure parent directory exists
				os.MkdirAll(filepath.Dir(destPath), 0755)

				checksum, err := copyFileWithChecksum(item.entry.AbsolutePath, destPath, be.config.ComputeChecksum)
				if err != nil {
					entries[item.index].Status = "failed"
					entries[item.index].Error = err.Error()
					be.errorCount.Add(1)
				} else {
					entries[item.index].Status = "copied"
					entries[item.index].Checksum = checksum
					be.filesProcessed.Add(1)
					be.bytesProcessed.Add(item.entry.SizeBytes)
				}
			}
		}()
	}

	// Enqueue work (directories first, then files)
	sort.Slice(entries, func(i, j int) bool {
		if entries[i].IsDir != entries[j].IsDir {
			return entries[i].IsDir
		}
		return entries[i].RelativePath < entries[j].RelativePath
	})

	for i, entry := range entries {
		workCh <- workItem{index: i, entry: entry}
	}
	close(workCh)
	wg.Wait()

	return nil
}

func copyFileWithChecksum(src, dst string, computeChecksum bool) (string, error) {
	srcFile, err := os.Open(src)
	if err != nil {
		return "", err
	}
	defer srcFile.Close()

	dstFile, err := os.Create(dst)
	if err != nil {
		return "", err
	}
	defer dstFile.Close()

	var checksum string
	if computeChecksum {
		hasher := sha256.New()
		writer := io.MultiWriter(dstFile, hasher)
		if _, err := io.Copy(writer, srcFile); err != nil {
			return "", err
		}
		checksum = hex.EncodeToString(hasher.Sum(nil))
	} else {
		if _, err := io.Copy(dstFile, srcFile); err != nil {
			return "", err
		}
	}

	// Preserve timestamps
	srcInfo, _ := os.Stat(src)
	if srcInfo != nil {
		os.Chtimes(dst, srcInfo.ModTime(), srcInfo.ModTime())
	}

	return checksum, nil
}

// ============================================================================
// Phase 3: Verification
// ============================================================================

func (be *BackupEngine) verify(ctx context.Context, entries []FileEntry) {
	for i, entry := range entries {
		select {
		case <-ctx.Done():
			return
		default:
		}

		if entry.Status != "copied" || entry.IsDir || entry.Checksum == "" {
			continue
		}

		destPath := filepath.Join(be.config.DestinationDir, entry.RelativePath)
		actualChecksum, err := sha256File(destPath)
		if err != nil {
			entries[i].Error = "verification failed: " + err.Error()
			continue
		}

		if actualChecksum != entry.Checksum {
			entries[i].Error = "checksum mismatch"
			entries[i].Status = "failed"
			be.errorCount.Add(1)
		}
	}
}

func sha256File(path string) (string, error) {
	f, err := os.Open(path)
	if err != nil {
		return "", err
	}
	defer f.Close()

	hasher := sha256.New()
	if _, err := io.Copy(hasher, f); err != nil {
		return "", err
	}
	return hex.EncodeToString(hasher.Sum(nil)), nil
}

// ============================================================================
// Phase 4: Manifest
// ============================================================================

func (be *BackupEngine) writeManifest() error {
	manifestPath := filepath.Join(be.config.DestinationDir, "manifest.json")
	data, err := json.MarshalIndent(be.manifest, "", "  ")
	if err != nil {
		return err
	}

	// Compute manifest checksum
	h := sha256.Sum256(data)
	be.manifest.Checksum = hex.EncodeToString(h[:])

	return os.WriteFile(manifestPath, data, 0644)
}

// ============================================================================
// Progress Reporting
// ============================================================================

func (be *BackupEngine) emitProgress(currentFile string) {
	processed := be.filesProcessed.Load()
	bytesProc := be.bytesProcessed.Load()
	totalFiles := int64(be.manifest.TotalFiles)
	totalBytes := be.manifest.TotalBytes

	pct := 0.0
	if totalFiles > 0 {
		pct = float64(processed) / float64(totalFiles) * 100
	}

	elapsed := time.Since(be.startTime).Seconds()
	bytesPerSec := 0.0
	if elapsed > 0 {
		bytesPerSec = float64(bytesProc) / elapsed
	}

	eta := ""
	if bytesPerSec > 0 && totalBytes > bytesProc {
		remaining := float64(totalBytes-bytesProc) / bytesPerSec
		eta = time.Duration(remaining * float64(time.Second)).Round(time.Second).String()
	}

	event := ProgressEvent{
		State:          be.State(),
		TotalFiles:     int(totalFiles),
		ProcessedFiles: int(processed),
		TotalBytes:     totalBytes,
		ProcessedBytes: bytesProc,
		CurrentFile:    currentFile,
		Percentage:     math.Round(pct*10) / 10,
		BytesPerSec:    bytesPerSec,
		EstimatedETA:   eta,
		Errors:         int(be.errorCount.Load()),
	}

	select {
	case be.progressCh <- event:
	default:
		// Non-blocking
	}
}

// ============================================================================
// Backup History Manager
// ============================================================================

// HistoryManager tracks past backups
type HistoryManager struct {
	mu      sync.RWMutex
	history []Manifest
	maxSize int
}

// NewHistoryManager creates a history manager
func NewHistoryManager(maxSize int) *HistoryManager {
	return &HistoryManager{
		history: make([]Manifest, 0),
		maxSize: maxSize,
	}
}

// Add records a completed backup
func (hm *HistoryManager) Add(manifest Manifest) {
	hm.mu.Lock()
	defer hm.mu.Unlock()
	hm.history = append(hm.history, manifest)
	if len(hm.history) > hm.maxSize {
		hm.history = hm.history[len(hm.history)-hm.maxSize:]
	}
}

// List returns all recorded backups
func (hm *HistoryManager) List() []Manifest {
	hm.mu.RLock()
	defer hm.mu.RUnlock()
	result := make([]Manifest, len(hm.history))
	copy(result, hm.history)
	return result
}

// Latest returns the most recent backup
func (hm *HistoryManager) Latest() (Manifest, bool) {
	hm.mu.RLock()
	defer hm.mu.RUnlock()
	if len(hm.history) == 0 {
		return Manifest{}, false
	}
	return hm.history[len(hm.history)-1], true
}

// Stats returns aggregate backup statistics
func (hm *HistoryManager) Stats() BackupStats {
	hm.mu.RLock()
	defer hm.mu.RUnlock()

	stats := BackupStats{}
	for _, m := range hm.history {
		stats.TotalBackups++
		stats.TotalBytes += m.CopiedBytes
		stats.TotalFiles += int64(m.CopiedFiles)
		stats.TotalDurationMs += m.DurationMs
		if m.State == "completed" {
			stats.Successful++
		} else {
			stats.Failed++
		}
	}

	if stats.TotalBackups > 0 {
		stats.AvgDurationMs = stats.TotalDurationMs / int64(stats.TotalBackups)
		stats.SuccessRate = float64(stats.Successful) / float64(stats.TotalBackups) * 100
	}

	return stats
}

// BackupStats holds aggregate statistics
type BackupStats struct {
	TotalBackups    int     `json:"total_backups"`
	Successful      int     `json:"successful"`
	Failed          int     `json:"failed"`
	TotalBytes      int64   `json:"total_bytes"`
	TotalFiles      int64   `json:"total_files"`
	TotalDurationMs int64   `json:"total_duration_ms"`
	AvgDurationMs   int64   `json:"avg_duration_ms"`
	SuccessRate     float64 `json:"success_rate"`
}

// ============================================================================
// Restore Engine
// ============================================================================

// RestoreConfig configures a restore operation
type RestoreConfig struct {
	ManifestPath string `json:"manifest_path"`
	DestDir      string `json:"dest_dir"`
	VerifyBefore bool   `json:"verify_before"`
	Overwrite    bool   `json:"overwrite"`
}

// Restore restores from a backup manifest
func Restore(ctx context.Context, config RestoreConfig) (*RestoreReport, error) {
	data, err := os.ReadFile(config.ManifestPath)
	if err != nil {
		return nil, fmt.Errorf("cannot read manifest: %w", err)
	}

	var manifest Manifest
	if err := json.Unmarshal(data, &manifest); err != nil {
		return nil, fmt.Errorf("invalid manifest: %w", err)
	}

	report := &RestoreReport{
		ManifestID: manifest.ID,
		SourceDir:  manifest.DestDir,
		DestDir:    config.DestDir,
		StartedAt:  time.Now(),
	}

	backupDir := filepath.Dir(config.ManifestPath)

	for _, entry := range manifest.Entries {
		select {
		case <-ctx.Done():
			report.Status = "cancelled"
			return report, ctx.Err()
		default:
		}

		srcPath := filepath.Join(backupDir, entry.RelativePath)
		destPath := filepath.Join(config.DestDir, entry.RelativePath)

		if entry.IsDir {
			if err := os.MkdirAll(destPath, 0755); err != nil {
				report.Errors = append(report.Errors, fmt.Sprintf("dir %s: %v", entry.RelativePath, err))
				report.FailedFiles++
			} else {
				report.RestoredFiles++
			}
			continue
		}

		// Check if dest exists and overwrite is false
		if !config.Overwrite {
			if _, err := os.Stat(destPath); err == nil {
				report.SkippedFiles++
				continue
			}
		}

		// Verify checksum before restore
		if config.VerifyBefore && entry.Checksum != "" {
			actual, err := sha256File(srcPath)
			if err != nil || actual != entry.Checksum {
				report.Errors = append(report.Errors, "checksum mismatch: "+entry.RelativePath)
				report.FailedFiles++
				continue
			}
		}

		os.MkdirAll(filepath.Dir(destPath), 0755)

		if _, err := copyFileWithChecksum(srcPath, destPath, false); err != nil {
			report.Errors = append(report.Errors, fmt.Sprintf("copy %s: %v", entry.RelativePath, err))
			report.FailedFiles++
		} else {
			report.RestoredFiles++
			report.RestoredBytes += entry.SizeBytes
		}
	}

	report.CompletedAt = time.Now()
	report.DurationMs = time.Since(report.StartedAt).Milliseconds()
	report.Status = "completed"
	if report.FailedFiles > 0 {
		report.Status = "completed_with_errors"
	}

	return report, nil
}

// RestoreReport summarizes a restore operation
type RestoreReport struct {
	ManifestID    string    `json:"manifest_id"`
	SourceDir     string    `json:"source_dir"`
	DestDir       string    `json:"dest_dir"`
	StartedAt     time.Time `json:"started_at"`
	CompletedAt   time.Time `json:"completed_at"`
	DurationMs    int64     `json:"duration_ms"`
	RestoredFiles int       `json:"restored_files"`
	RestoredBytes int64     `json:"restored_bytes"`
	SkippedFiles  int       `json:"skipped_files"`
	FailedFiles   int       `json:"failed_files"`
	Status        string    `json:"status"`
	Errors        []string  `json:"errors,omitempty"`
}

// ============================================================================
// Report Generation
// ============================================================================

// FormatBackupReport creates a human-readable backup report
func FormatBackupReport(m *Manifest) string {
	var sb strings.Builder
	sb.WriteString("═══════════════════════════════════════════\n")
	sb.WriteString("           AXAR BACKUP REPORT\n")
	sb.WriteString("═══════════════════════════════════════════\n\n")

	sb.WriteString(fmt.Sprintf("  Backup ID:      %s\n", m.ID))
	sb.WriteString(fmt.Sprintf("  Source:         %s\n", m.SourceDir))
	sb.WriteString(fmt.Sprintf("  Destination:    %s\n", m.DestDir))
	sb.WriteString(fmt.Sprintf("  Status:         %s\n", m.State))
	sb.WriteString(fmt.Sprintf("  Duration:       %dms\n", m.DurationMs))
	sb.WriteString(fmt.Sprintf("  Incremental:    %v\n\n", m.Incremental))

	sb.WriteString("  ── Files ──────────────────────────────\n")
	sb.WriteString(fmt.Sprintf("  Total:    %d (%s)\n", m.TotalFiles, formatBytes(m.TotalBytes)))
	sb.WriteString(fmt.Sprintf("  Copied:   %d (%s)\n", m.CopiedFiles, formatBytes(m.CopiedBytes)))
	sb.WriteString(fmt.Sprintf("  Skipped:  %d\n", m.SkippedFiles))
	sb.WriteString(fmt.Sprintf("  Failed:   %d\n", m.FailedFiles))

	if m.DurationMs > 0 {
		speed := float64(m.CopiedBytes) / (float64(m.DurationMs) / 1000.0)
		sb.WriteString(fmt.Sprintf("\n  Speed:    %s/s\n", formatBytes(int64(speed))))
	}

	sb.WriteString("\n═══════════════════════════════════════════\n")
	return sb.String()
}

func formatBytes(b int64) string {
	switch {
	case b >= 1<<30:
		return fmt.Sprintf("%.1f GB", float64(b)/(1<<30))
	case b >= 1<<20:
		return fmt.Sprintf("%.1f MB", float64(b)/(1<<20))
	case b >= 1<<10:
		return fmt.Sprintf("%.1f KB", float64(b)/(1<<10))
	default:
		return fmt.Sprintf("%d B", b)
	}
}

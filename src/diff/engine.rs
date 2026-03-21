// ============================================================================
// AXAR Rust Diff Engine — Text differencing and patch generation
// From PRD.md: "Granular change tracking for backup engine and scanner"
// the character of your code. the character of you.
// ============================================================================

use std::collections::HashMap;

// ============================================================================
// Diff Operation Types
// ============================================================================

#[derive(Debug, Clone, PartialEq)]
pub enum DiffOp {
    Equal(String),
    Insert(String),
    Delete(String),
    Replace(String, String),
}

impl DiffOp {
    pub fn is_change(&self) -> bool {
        !matches!(self, DiffOp::Equal(_))
    }

    pub fn old_text(&self) -> &str {
        match self {
            DiffOp::Equal(s) | DiffOp::Delete(s) => s,
            DiffOp::Replace(old, _) => old,
            DiffOp::Insert(_) => "",
        }
    }

    pub fn new_text(&self) -> &str {
        match self {
            DiffOp::Equal(s) | DiffOp::Insert(s) => s,
            DiffOp::Replace(_, new) => new,
            DiffOp::Delete(_) => "",
        }
    }

    pub fn kind(&self) -> &str {
        match self {
            DiffOp::Equal(_) => "equal",
            DiffOp::Insert(_) => "insert",
            DiffOp::Delete(_) => "delete",
            DiffOp::Replace(_, _) => "replace",
        }
    }
}

// ============================================================================
// Diff Line
// ============================================================================

#[derive(Debug, Clone)]
pub struct DiffLine {
    pub old_line: Option<usize>,
    pub new_line: Option<usize>,
    pub op: DiffOp,
}

impl DiffLine {
    pub fn prefix(&self) -> &str {
        match &self.op {
            DiffOp::Equal(_) => " ",
            DiffOp::Insert(_) => "+",
            DiffOp::Delete(_) => "-",
            DiffOp::Replace(_, _) => "~",
        }
    }
}

// ============================================================================
// Hunk — A group of consecutive changes
// ============================================================================

#[derive(Debug, Clone)]
pub struct Hunk {
    pub old_start: usize,
    pub old_count: usize,
    pub new_start: usize,
    pub new_count: usize,
    pub lines: Vec<DiffLine>,
    pub header: String,
}

impl Hunk {
    pub fn new(old_start: usize, new_start: usize) -> Self {
        Hunk {
            old_start,
            old_count: 0,
            new_start,
            new_count: 0,
            lines: Vec::new(),
            header: String::new(),
        }
    }

    pub fn add_line(&mut self, line: DiffLine) {
        match &line.op {
            DiffOp::Equal(_) => {
                self.old_count += 1;
                self.new_count += 1;
            }
            DiffOp::Insert(_) => self.new_count += 1,
            DiffOp::Delete(_) => self.old_count += 1,
            DiffOp::Replace(_, _) => {
                self.old_count += 1;
                self.new_count += 1;
            }
        }
        self.lines.push(line);
    }

    pub fn has_changes(&self) -> bool {
        self.lines.iter().any(|l| l.op.is_change())
    }

    pub fn format_header(&self) -> String {
        format!(
            "@@ -{},{} +{},{} @@{}",
            self.old_start,
            self.old_count,
            self.new_start,
            self.new_count,
            if self.header.is_empty() {
                String::new()
            } else {
                format!(" {}", self.header)
            }
        )
    }
}

// ============================================================================
// Diff Stats
// ============================================================================

#[derive(Debug, Clone, Default)]
pub struct DiffStats {
    pub insertions: usize,
    pub deletions: usize,
    pub modifications: usize,
    pub unchanged: usize,
    pub hunks: usize,
}

impl DiffStats {
    pub fn total_changes(&self) -> usize {
        self.insertions + self.deletions + self.modifications
    }

    pub fn change_ratio(&self) -> f64 {
        let total = self.insertions + self.deletions + self.modifications + self.unchanged;
        if total == 0 {
            return 0.0;
        }
        (self.insertions + self.deletions + self.modifications) as f64 / total as f64
    }

    pub fn summary(&self) -> String {
        format!(
            "+{} -{} ~{} ({}% changed)",
            self.insertions,
            self.deletions,
            self.modifications,
            (self.change_ratio() * 100.0) as u32,
        )
    }
}

// ============================================================================
// Line Diff — Main diff engine
// ============================================================================

pub struct LineDiff {
    pub context_lines: usize,
}

impl LineDiff {
    pub fn new() -> Self {
        LineDiff { context_lines: 3 }
    }

    pub fn with_context(mut self, n: usize) -> Self {
        self.context_lines = n;
        self
    }

    /// Compute line-by-line diff using LCS approach
    pub fn diff(&self, old: &str, new: &str) -> Vec<DiffLine> {
        let old_lines: Vec<&str> = old.lines().collect();
        let new_lines: Vec<&str> = new.lines().collect();

        let lcs = self.compute_lcs(&old_lines, &new_lines);
        self.build_diff_from_lcs(&old_lines, &new_lines, &lcs)
    }

    /// Compute Longest Common Subsequence table
    fn compute_lcs(&self, old: &[&str], new: &[&str]) -> Vec<Vec<usize>> {
        let m = old.len();
        let n = new.len();
        let mut table = vec![vec![0usize; n + 1]; m + 1];

        for i in 1..=m {
            for j in 1..=n {
                if old[i - 1] == new[j - 1] {
                    table[i][j] = table[i - 1][j - 1] + 1;
                } else {
                    table[i][j] = table[i - 1][j].max(table[i][j - 1]);
                }
            }
        }
        table
    }

    /// Build diff lines from LCS table via backtracking
    fn build_diff_from_lcs(
        &self,
        old: &[&str],
        new: &[&str],
        lcs: &[Vec<usize>],
    ) -> Vec<DiffLine> {
        let mut result = Vec::new();
        let mut i = old.len();
        let mut j = new.len();

        let mut stack = Vec::new();

        while i > 0 || j > 0 {
            if i > 0 && j > 0 && old[i - 1] == new[j - 1] {
                stack.push(DiffLine {
                    old_line: Some(i),
                    new_line: Some(j),
                    op: DiffOp::Equal(old[i - 1].to_string()),
                });
                i -= 1;
                j -= 1;
            } else if j > 0 && (i == 0 || lcs[i][j - 1] >= lcs[i - 1][j]) {
                stack.push(DiffLine {
                    old_line: None,
                    new_line: Some(j),
                    op: DiffOp::Insert(new[j - 1].to_string()),
                });
                j -= 1;
            } else if i > 0 {
                stack.push(DiffLine {
                    old_line: Some(i),
                    new_line: None,
                    op: DiffOp::Delete(old[i - 1].to_string()),
                });
                i -= 1;
            }
        }

        // Reverse the stack (we built it backwards)
        while let Some(line) = stack.pop() {
            result.push(line);
        }
        result
    }

    /// Group diff lines into hunks
    pub fn to_hunks(&self, diff_lines: &[DiffLine]) -> Vec<Hunk> {
        let mut hunks = Vec::new();
        let mut current_hunk: Option<Hunk> = None;
        let mut context_remaining = 0;

        for line in diff_lines {
            if line.op.is_change() {
                if current_hunk.is_none() {
                    let old_start = line.old_line.unwrap_or(1);
                    let new_start = line.new_line.unwrap_or(1);
                    current_hunk = Some(Hunk::new(old_start, new_start));
                }
                if let Some(ref mut hunk) = current_hunk {
                    hunk.add_line(line.clone());
                }
                context_remaining = self.context_lines;
            } else if context_remaining > 0 {
                if let Some(ref mut hunk) = current_hunk {
                    hunk.add_line(line.clone());
                }
                context_remaining -= 1;
                if context_remaining == 0 {
                    if let Some(hunk) = current_hunk.take() {
                        hunks.push(hunk);
                    }
                }
            }
        }

        if let Some(hunk) = current_hunk {
            if hunk.has_changes() {
                hunks.push(hunk);
            }
        }
        hunks
    }

    /// Compute statistics from diff lines
    pub fn stats(&self, diff_lines: &[DiffLine]) -> DiffStats {
        let mut stats = DiffStats::default();
        for line in diff_lines {
            match &line.op {
                DiffOp::Equal(_) => stats.unchanged += 1,
                DiffOp::Insert(_) => stats.insertions += 1,
                DiffOp::Delete(_) => stats.deletions += 1,
                DiffOp::Replace(_, _) => stats.modifications += 1,
            }
        }
        stats.hunks = self.to_hunks(diff_lines).len();
        stats
    }
}

// ============================================================================
// Unified Diff Format
// ============================================================================

pub fn format_unified(old_name: &str, new_name: &str, hunks: &[Hunk]) -> String {
    let mut output = String::new();
    output.push_str(&format!("--- {}\n", old_name));
    output.push_str(&format!("+++ {}\n", new_name));

    for hunk in hunks {
        output.push_str(&hunk.format_header());
        output.push('\n');
        for line in &hunk.lines {
            output.push_str(line.prefix());
            output.push_str(line.op.new_text());
            if line.op.is_change() && matches!(line.op, DiffOp::Delete(_)) {
                output.push_str(line.op.old_text());
            }
            output.push('\n');
        }
    }
    output
}

// ============================================================================
// Word-level Diff — For inline changes
// ============================================================================

pub fn diff_words(old: &str, new: &str) -> Vec<DiffOp> {
    let old_words: Vec<&str> = old.split_whitespace().collect();
    let new_words: Vec<&str> = new.split_whitespace().collect();

    let mut result = Vec::new();
    let m = old_words.len();
    let n = new_words.len();

    // Simple LCS for words
    let mut table = vec![vec![0usize; n + 1]; m + 1];
    for i in 1..=m {
        for j in 1..=n {
            if old_words[i - 1] == new_words[j - 1] {
                table[i][j] = table[i - 1][j - 1] + 1;
            } else {
                table[i][j] = table[i - 1][j].max(table[i][j - 1]);
            }
        }
    }

    let mut i = m;
    let mut j = n;
    let mut stack = Vec::new();

    while i > 0 || j > 0 {
        if i > 0 && j > 0 && old_words[i - 1] == new_words[j - 1] {
            stack.push(DiffOp::Equal(old_words[i - 1].to_string()));
            i -= 1;
            j -= 1;
        } else if j > 0 && (i == 0 || table[i][j - 1] >= table[i - 1][j]) {
            stack.push(DiffOp::Insert(new_words[j - 1].to_string()));
            j -= 1;
        } else if i > 0 {
            stack.push(DiffOp::Delete(old_words[i - 1].to_string()));
            i -= 1;
        }
    }

    while let Some(op) = stack.pop() {
        result.push(op);
    }
    result
}

// ============================================================================
// Report
// ============================================================================

pub fn format_diff_report(stats: &DiffStats) -> String {
    let mut lines = Vec::new();
    lines.push("═══════════════════════════════════════════════".to_string());
    lines.push("          AXAR DIFF ENGINE REPORT".to_string());
    lines.push("═══════════════════════════════════════════════".to_string());
    lines.push(String::new());
    lines.push(format!("  Insertions:    +{}", stats.insertions));
    lines.push(format!("  Deletions:     -{}", stats.deletions));
    lines.push(format!("  Modifications: ~{}", stats.modifications));
    lines.push(format!("  Unchanged:      {}", stats.unchanged));
    lines.push(format!("  Hunks:          {}", stats.hunks));
    lines.push(format!("  Change ratio:   {:.1}%", stats.change_ratio() * 100.0));
    lines.push(String::new());

    // Visual bar
    let total = stats.insertions + stats.deletions + stats.modifications + stats.unchanged;
    if total > 0 {
        let width = 40;
        let ins = (stats.insertions * width) / total;
        let del = (stats.deletions * width) / total;
        let unch = width - ins - del;
        let bar = format!(
            "  [{}{}{}]",
            "+".repeat(ins),
            "-".repeat(del),
            "·".repeat(unch),
        );
        lines.push(bar);
    }

    lines.push(String::new());
    lines.push("═══════════════════════════════════════════════".to_string());
    lines.join("\n")
}

// ============================================================================
// Tests
// ============================================================================

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_diff_equal() {
        let differ = LineDiff::new();
        let result = differ.diff("hello\nworld", "hello\nworld");
        assert!(result.iter().all(|l| !l.op.is_change()));
    }

    #[test]
    fn test_diff_insert() {
        let differ = LineDiff::new();
        let result = differ.diff("a\nb", "a\nb\nc");
        assert!(result.iter().any(|l| matches!(&l.op, DiffOp::Insert(s) if s == "c")));
    }

    #[test]
    fn test_diff_delete() {
        let differ = LineDiff::new();
        let result = differ.diff("a\nb\nc", "a\nb");
        assert!(result.iter().any(|l| matches!(&l.op, DiffOp::Delete(s) if s == "c")));
    }

    #[test]
    fn test_diff_replace() {
        let differ = LineDiff::new();
        let result = differ.diff("hello", "world");
        assert!(result.iter().any(|l| l.op.is_change()));
    }

    #[test]
    fn test_stats() {
        let differ = LineDiff::new();
        let diff_lines = differ.diff("a\nb\nc", "a\nd\nc\ne");
        let stats = differ.stats(&diff_lines);
        assert!(stats.total_changes() > 0);
        assert_eq!(stats.unchanged, 2);
    }

    #[test]
    fn test_stats_summary() {
        let stats = DiffStats {
            insertions: 5,
            deletions: 3,
            modifications: 1,
            unchanged: 10,
            hunks: 2,
        };
        let s = stats.summary();
        assert!(s.contains("+5"));
        assert!(s.contains("-3"));
    }

    #[test]
    fn test_hunks() {
        let differ = LineDiff::new().with_context(1);
        let diff_lines = differ.diff("a\nb\nc\nd", "a\nx\nc\nd");
        let hunks = differ.to_hunks(&diff_lines);
        assert!(hunks.len() >= 1);
    }

    #[test]
    fn test_hunk_header() {
        let hunk = Hunk {
            old_start: 1,
            old_count: 3,
            new_start: 1,
            new_count: 4,
            lines: Vec::new(),
            header: String::new(),
        };
        assert!(hunk.format_header().contains("@@ -1,3 +1,4 @@"));
    }

    #[test]
    fn test_unified_format() {
        let differ = LineDiff::new();
        let diff_lines = differ.diff("old", "new");
        let hunks = differ.to_hunks(&diff_lines);
        let output = format_unified("a.txt", "b.txt", &hunks);
        assert!(output.contains("--- a.txt"));
        assert!(output.contains("+++ b.txt"));
    }

    #[test]
    fn test_word_diff() {
        let result = diff_words("hello world", "hello zig");
        assert!(result.iter().any(|op| matches!(op, DiffOp::Equal(s) if s == "hello")));
        assert!(result.iter().any(|op| op.is_change()));
    }

    #[test]
    fn test_diff_op_kind() {
        assert_eq!(DiffOp::Equal("a".into()).kind(), "equal");
        assert_eq!(DiffOp::Insert("b".into()).kind(), "insert");
        assert_eq!(DiffOp::Delete("c".into()).kind(), "delete");
    }

    #[test]
    fn test_change_ratio() {
        let stats = DiffStats {
            insertions: 5,
            deletions: 5,
            modifications: 0,
            unchanged: 10,
            hunks: 1,
        };
        assert!((stats.change_ratio() - 0.5).abs() < f64::EPSILON);
    }

    #[test]
    fn test_empty_diff() {
        let differ = LineDiff::new();
        let result = differ.diff("", "");
        assert!(result.is_empty());
    }

    #[test]
    fn test_report() {
        let stats = DiffStats {
            insertions: 10,
            deletions: 5,
            modifications: 2,
            unchanged: 50,
            hunks: 3,
        };
        let report = format_diff_report(&stats);
        assert!(report.contains("DIFF ENGINE"));
        assert!(report.contains("+10"));
    }
}

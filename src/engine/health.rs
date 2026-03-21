// ============================================================================
// AXAR Health Scorer — Project quality and health assessment engine
// From PRD.md: "Health scoring (FR-019)"
// the character of your code. the character of you.
// ============================================================================

use std::collections::HashMap;

// ============================================================================
// Health Score Components
// ============================================================================

/// Health score computation: weighted combination of multiple quality signals
/// Score range: 0-100, where:
/// - 80-100: Excellent (green) — Well-maintained, active project
/// - 60-79: Good (cyan) — Healthy but room for improvement
/// - 40-59: Fair (yellow) — Needs attention
/// - 20-39: Poor (orange) — Significant issues
/// - 0-19: Critical (red) — Abandoned or severely neglected
#[derive(Debug, Clone)]
pub struct HealthScore {
    pub overall: u8,
    pub components: HealthComponents,
    pub suggestions: Vec<HealthSuggestion>,
    pub trend: HealthTrend,
}

impl HealthScore {
    /// Calculate overall health from components using weighted formula
    pub fn calculate(components: &HealthComponents) -> u8 {
        let weights = HealthWeights::default();

        let weighted_sum =
            components.activity_score as f64 * weights.activity +
            components.structure_score as f64 * weights.structure +
            components.quality_score as f64 * weights.quality +
            components.documentation_score as f64 * weights.documentation +
            components.dependency_score as f64 * weights.dependency +
            components.security_score as f64 * weights.security +
            components.testing_score as f64 * weights.testing +
            components.ci_cd_score as f64 * weights.ci_cd;

        let total_weight = weights.activity + weights.structure + weights.quality +
            weights.documentation + weights.dependency + weights.security +
            weights.testing + weights.ci_cd;

        (weighted_sum / total_weight).round().clamp(0.0, 100.0) as u8
    }
}

/// Individual health score components
#[derive(Debug, Clone, Default)]
pub struct HealthComponents {
    /// Activity: how recently the project was modified (0-100)
    pub activity_score: u8,
    /// Structure: project organization quality (0-100)
    pub structure_score: u8,
    /// Code quality: complexity, duplication, style (0-100)
    pub quality_score: u8,
    /// Documentation: README, comments, API docs (0-100)
    pub documentation_score: u8,
    /// Dependencies: up-to-date, no known vulnerabilities (0-100)
    pub dependency_score: u8,
    /// Security: no secrets, no vulnerabilities, .env handled (0-100)
    pub security_score: u8,
    /// Testing: test coverage, test quality (0-100)
    pub testing_score: u8,
    /// CI/CD: continuous integration configured (0-100)
    pub ci_cd_score: u8,
}

/// Configurable weights for health score components
#[derive(Debug, Clone)]
pub struct HealthWeights {
    pub activity: f64,
    pub structure: f64,
    pub quality: f64,
    pub documentation: f64,
    pub dependency: f64,
    pub security: f64,
    pub testing: f64,
    pub ci_cd: f64,
}

impl Default for HealthWeights {
    fn default() -> Self {
        Self {
            activity: 0.20,
            structure: 0.10,
            quality: 0.20,
            documentation: 0.10,
            dependency: 0.10,
            security: 0.10,
            testing: 0.15,
            ci_cd: 0.05,
        }
    }
}

// ============================================================================
// Component Calculators
// ============================================================================

/// Calculate activity score based on days since last modification
pub fn calculate_activity_score(days_since_activity: Option<i32>) -> u8 {
    match days_since_activity {
        None => 50, // Unknown activity
        Some(days) if days <= 1 => 100,
        Some(days) if days <= 7 => 90,
        Some(days) if days <= 14 => 80,
        Some(days) if days <= 30 => 70,
        Some(days) if days <= 60 => 55,
        Some(days) if days <= 90 => 40,
        Some(days) if days <= 180 => 25,
        Some(days) if days <= 365 => 15,
        Some(_) => 5,
    }
}

/// Calculate structure score from project characteristics
pub fn calculate_structure_score(
    has_src_dir: bool,
    has_proper_naming: bool,
    avg_file_size_lines: u32,
    max_nesting_depth: u8,
    empty_files: u32,
    total_files: u32,
) -> u8 {
    let mut score: f64 = 50.0;

    if has_src_dir { score += 10.0; }
    if has_proper_naming { score += 10.0; }

    // File size scoring
    if avg_file_size_lines > 0 && avg_file_size_lines < 200 { score += 10.0; }
    else if avg_file_size_lines < 500 { score += 5.0; }
    else if avg_file_size_lines > 1000 { score -= 10.0; }

    // Nesting depth
    if max_nesting_depth <= 3 { score += 10.0; }
    else if max_nesting_depth <= 5 { score += 5.0; }
    else if max_nesting_depth > 8 { score -= 10.0; }

    // Empty files
    if total_files > 0 {
        let empty_pct = empty_files as f64 / total_files as f64;
        if empty_pct > 0.1 { score -= 10.0; }
        else if empty_pct == 0.0 { score += 5.0; }
    }

    score.clamp(0.0, 100.0) as u8
}

/// Calculate quality score from code metrics
pub fn calculate_quality_score(
    avg_complexity: f64,
    max_complexity: f64,
    avg_function_length: u32,
    duplicate_pct: f64,
    lint_issues: u32,
    total_lines: u64,
) -> u8 {
    let mut score: f64 = 50.0;

    // Complexity (cyclomatic or similar)
    if avg_complexity < 5.0 { score += 15.0; }
    else if avg_complexity < 10.0 { score += 10.0; }
    else if avg_complexity < 15.0 { score += 0.0; }
    else if avg_complexity < 25.0 { score -= 10.0; }
    else { score -= 20.0; }

    // Max complexity hotspot
    if max_complexity < 20.0 { score += 5.0; }
    else if max_complexity > 50.0 { score -= 10.0; }

    // Function length
    if avg_function_length < 20 { score += 10.0; }
    else if avg_function_length < 50 { score += 5.0; }
    else if avg_function_length > 100 { score -= 10.0; }

    // Duplication
    if duplicate_pct < 3.0 { score += 10.0; }
    else if duplicate_pct < 10.0 { score += 5.0; }
    else if duplicate_pct > 20.0 { score -= 15.0; }

    // Lint issues per 1000 lines
    if total_lines > 0 {
        let issues_per_kloc = lint_issues as f64 / (total_lines as f64 / 1000.0);
        if issues_per_kloc < 1.0 { score += 10.0; }
        else if issues_per_kloc < 5.0 { score += 5.0; }
        else if issues_per_kloc > 20.0 { score -= 10.0; }
    }

    score.clamp(0.0, 100.0) as u8
}

/// Calculate documentation score
pub fn calculate_documentation_score(
    has_readme: bool,
    readme_length: u32,
    has_license: bool,
    comment_ratio: f64,
    has_api_docs: bool,
    has_changelog: bool,
    has_contributing: bool,
) -> u8 {
    let mut score: f64 = 0.0;

    // README (most important)
    if has_readme {
        score += 20.0;
        if readme_length > 500 { score += 10.0; }
        else if readme_length > 100 { score += 5.0; }
    }

    // License
    if has_license { score += 15.0; }

    // Code comments
    if comment_ratio > 0.1 { score += 15.0; }
    else if comment_ratio > 0.05 { score += 10.0; }
    else if comment_ratio > 0.01 { score += 5.0; }

    // API documentation
    if has_api_docs { score += 15.0; }

    // Changelog
    if has_changelog { score += 10.0; }

    // Contributing guide
    if has_contributing { score += 15.0; }

    score.clamp(0.0, 100.0) as u8
}

/// Calculate dependency score
pub fn calculate_dependency_score(
    total_deps: u32,
    outdated_deps: u32,
    vulnerable_deps: u32,
    has_lockfile: bool,
    direct_deps: u32,
    transitive_deps: u32,
) -> u8 {
    let mut score: f64 = 70.0;

    // Outdated dependencies
    if total_deps > 0 {
        let outdated_pct = outdated_deps as f64 / total_deps as f64;
        if outdated_pct == 0.0 { score += 15.0; }
        else if outdated_pct < 0.1 { score += 10.0; }
        else if outdated_pct < 0.3 { score -= 5.0; }
        else if outdated_pct > 0.5 { score -= 20.0; }
    }

    // Vulnerabilities (critical)
    if vulnerable_deps == 0 { score += 10.0; }
    else if vulnerable_deps == 1 { score -= 10.0; }
    else if vulnerable_deps > 3 { score -= 30.0; }
    else { score -= 20.0; }

    // Lockfile
    if has_lockfile { score += 5.0; }
    else { score -= 10.0; }

    // Dependency count (too many can be a smell)
    if direct_deps < 10 { score += 5.0; }
    else if direct_deps > 50 { score -= 5.0; }
    else if direct_deps > 100 { score -= 10.0; }

    score.clamp(0.0, 100.0) as u8
}

/// Calculate security score
pub fn calculate_security_score(
    secrets_found: u32,
    critical_secrets: u32,
    vulnerable_deps: u32,
    has_env_file: bool,
    env_in_gitignore: bool,
    has_security_policy: bool,
) -> u8 {
    let mut score: f64 = 80.0;

    // Secrets in code (very bad)
    if critical_secrets > 0 { score -= 40.0; }
    else if secrets_found > 0 { score -= 20.0; }
    else { score += 10.0; }

    // Vulnerable dependencies
    if vulnerable_deps == 0 { score += 5.0; }
    else { score -= vulnerable_deps as f64 * 5.0; }

    // Environment files
    if has_env_file {
        if env_in_gitignore { score += 5.0; }
        else { score -= 15.0; }
    }

    // Security policy
    if has_security_policy { score += 5.0; }

    score.clamp(0.0, 100.0) as u8
}

/// Calculate testing score
pub fn calculate_testing_score(
    has_tests: bool,
    test_file_count: u32,
    test_coverage_pct: Option<f64>,
    lines_per_test: Option<u64>,
) -> u8 {
    if !has_tests { return 10; }
    let mut score: f64 = 30.0;

    // Test file count
    if test_file_count >= 10 { score += 15.0; }
    else if test_file_count >= 5 { score += 10.0; }
    else if test_file_count >= 1 { score += 5.0; }

    // Coverage
    if let Some(cov) = test_coverage_pct {
        if cov >= 80.0 { score += 30.0; }
        else if cov >= 60.0 { score += 20.0; }
        else if cov >= 40.0 { score += 10.0; }
        else if cov >= 20.0 { score += 5.0; }
    }

    // Code-to-test ratio
    if let Some(ratio) = lines_per_test {
        if ratio < 50 { score += 15.0; }
        else if ratio < 100 { score += 10.0; }
        else if ratio < 200 { score += 5.0; }
    }

    score.clamp(0.0, 100.0) as u8
}

/// Calculate CI/CD score
pub fn calculate_ci_cd_score(
    has_ci: bool,
    has_cd: bool,
    ci_platform: Option<&str>,
    runs_tests: bool,
    runs_linting: bool,
    builds_on_push: bool,
) -> u8 {
    if !has_ci { return 10; }
    let mut score: f64 = 40.0;

    if ci_platform.is_some() { score += 10.0; }
    if runs_tests { score += 20.0; }
    if runs_linting { score += 10.0; }
    if builds_on_push { score += 10.0; }
    if has_cd { score += 10.0; }

    score.clamp(0.0, 100.0) as u8
}

// ============================================================================
// Health Suggestions
// ============================================================================

/// A suggestion for improving project health
#[derive(Debug, Clone)]
pub struct HealthSuggestion {
    pub category: SuggestionCategory,
    pub priority: SuggestionPriority,
    pub title: String,
    pub description: String,
    pub impact: String,
    pub action: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum SuggestionCategory {
    Activity,
    Structure,
    Quality,
    Documentation,
    Dependencies,
    Security,
    Testing,
    CiCd,
}

#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord)]
pub enum SuggestionPriority {
    Low,
    Medium,
    High,
    Critical,
}

/// Generate health improvement suggestions based on components
pub fn generate_suggestions(components: &HealthComponents) -> Vec<HealthSuggestion> {
    let mut suggestions = Vec::new();

    // Activity suggestions
    if components.activity_score < 30 {
        suggestions.push(HealthSuggestion {
            category: SuggestionCategory::Activity,
            priority: SuggestionPriority::Medium,
            title: "Project appears abandoned".into(),
            description: "This project hasn't been modified recently. Consider archiving it or updating it.".into(),
            impact: "+10-20 health points".into(),
            action: Some("Make a commit to update the project".into()),
        });
    }

    // Documentation suggestions
    if components.documentation_score < 40 {
        suggestions.push(HealthSuggestion {
            category: SuggestionCategory::Documentation,
            priority: SuggestionPriority::Medium,
            title: "Improve documentation".into(),
            description: "Add or expand the README file with project description, setup instructions, and usage examples.".into(),
            impact: "+15-25 health points".into(),
            action: Some("Create or update README.md".into()),
        });
    }

    // Testing suggestions
    if components.testing_score < 30 {
        suggestions.push(HealthSuggestion {
            category: SuggestionCategory::Testing,
            priority: SuggestionPriority::High,
            title: "Add tests".into(),
            description: "This project has minimal or no test coverage. Adding tests improves reliability and maintainability.".into(),
            impact: "+20-30 health points".into(),
            action: Some("Create test files in tests/ or __tests__/ directory".into()),
        });
    }

    // Security suggestions
    if components.security_score < 50 {
        suggestions.push(HealthSuggestion {
            category: SuggestionCategory::Security,
            priority: SuggestionPriority::Critical,
            title: "Security issues detected".into(),
            description: "Secrets or vulnerabilities were found. These should be addressed immediately.".into(),
            impact: "+20-40 health points".into(),
            action: Some("Run 'axar scan' to identify and fix security issues".into()),
        });
    }

    // Dependency suggestions
    if components.dependency_score < 50 {
        suggestions.push(HealthSuggestion {
            category: SuggestionCategory::Dependencies,
            priority: SuggestionPriority::High,
            title: "Update dependencies".into(),
            description: "Multiple outdated or vulnerable dependencies detected.".into(),
            impact: "+10-20 health points".into(),
            action: Some("Run 'axar update --all' or update package manager".into()),
        });
    }

    // CI/CD suggestions
    if components.ci_cd_score < 30 {
        suggestions.push(HealthSuggestion {
            category: SuggestionCategory::CiCd,
            priority: SuggestionPriority::Low,
            title: "Set up CI/CD".into(),
            description: "No continuous integration configured. CI catches bugs early and improves code quality.".into(),
            impact: "+5-10 health points".into(),
            action: Some("Add .github/workflows/ci.yml or equivalent".into()),
        });
    }

    // Quality suggestions
    if components.quality_score < 40 {
        suggestions.push(HealthSuggestion {
            category: SuggestionCategory::Quality,
            priority: SuggestionPriority::Medium,
            title: "Improve code quality".into(),
            description: "High complexity or many lint issues detected. Refactor complex functions and fix lint warnings.".into(),
            impact: "+10-20 health points".into(),
            action: Some("Run the project linter and address warnings".into()),
        });
    }

    // Sort by priority (highest first)
    suggestions.sort_by(|a, b| b.priority.cmp(&a.priority));
    suggestions
}

// ============================================================================
// Health Trend
// ============================================================================

/// Health score trend over time
#[derive(Debug, Clone)]
pub struct HealthTrend {
    pub direction: TrendDirection,
    pub change_7d: i8,    // Change in last 7 days
    pub change_30d: i8,   // Change in last 30 days
    pub historical: Vec<HealthSnapshot>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum TrendDirection {
    Improving,
    Stable,
    Declining,
}

#[derive(Debug, Clone)]
pub struct HealthSnapshot {
    pub date: String,
    pub score: u8,
}

/// Calculate trend direction from historical data
pub fn calculate_trend(snapshots: &[HealthSnapshot]) -> TrendDirection {
    if snapshots.len() < 2 { return TrendDirection::Stable; }

    let recent = snapshots.last().unwrap().score as i16;
    let oldest = snapshots.first().unwrap().score as i16;
    let diff = recent - oldest;

    if diff > 5 { TrendDirection::Improving }
    else if diff < -5 { TrendDirection::Declining }
    else { TrendDirection::Stable }
}

// ============================================================================
// Completeness Score — How "complete" is the project?
// ============================================================================

/// Calculate project completeness based on presence of standard artifacts
pub fn calculate_completeness(
    has_readme: bool,
    has_license: bool,
    has_gitignore: bool,
    has_tests: bool,
    has_ci: bool,
    has_docker: bool,
    has_contributing: bool,
    has_changelog: bool,
    has_security_policy: bool,
    has_code_of_conduct: bool,
    has_build_config: bool,
    total_code_lines: u64,
    total_functions: u32,
) -> u8 {
    let mut completed = 0.0;
    let mut total = 0.0;

    // Core artifacts (weighted)
    let checks: Vec<(bool, f64)> = vec![
        (has_readme, 2.0),
        (has_license, 1.5),
        (has_gitignore, 1.0),
        (has_tests, 2.0),
        (has_ci, 1.5),
        (has_docker, 1.0),
        (has_contributing, 0.5),
        (has_changelog, 0.5),
        (has_security_policy, 0.5),
        (has_code_of_conduct, 0.5),
        (has_build_config, 1.0),
        (total_code_lines > 100, 1.5),
        (total_functions > 5, 1.0),
    ];

    for (present, weight) in &checks {
        total += weight;
        if *present { completed += weight; }
    }

    if total > 0.0 {
        ((completed / total) * 100.0).round() as u8
    } else {
        0
    }
}

// ============================================================================
// Tests
// ============================================================================

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_activity_score_recent() {
        assert_eq!(calculate_activity_score(Some(0)), 100);
        assert_eq!(calculate_activity_score(Some(1)), 100);
    }

    #[test]
    fn test_activity_score_old() {
        assert!(calculate_activity_score(Some(365)) < 20);
    }

    #[test]
    fn test_health_calculation() {
        let components = HealthComponents {
            activity_score: 80,
            structure_score: 70,
            quality_score: 75,
            documentation_score: 60,
            dependency_score: 90,
            security_score: 85,
            testing_score: 65,
            ci_cd_score: 50,
        };
        let score = HealthScore::calculate(&components);
        assert!(score >= 60 && score <= 85);
    }

    #[test]
    fn test_suggestions_low_testing() {
        let components = HealthComponents {
            testing_score: 10,
            ..Default::default()
        };
        let suggestions = generate_suggestions(&components);
        assert!(suggestions.iter().any(|s| s.category == SuggestionCategory::Testing));
    }

    #[test]
    fn test_suggestions_security_critical() {
        let components = HealthComponents {
            security_score: 20,
            ..Default::default()
        };
        let suggestions = generate_suggestions(&components);
        let sec = suggestions.iter().find(|s| s.category == SuggestionCategory::Security);
        assert!(sec.is_some());
        assert_eq!(sec.unwrap().priority, SuggestionPriority::Critical);
    }

    #[test]
    fn test_trend_improving() {
        let snapshots = vec![
            HealthSnapshot { date: "2024-01-01".into(), score: 50 },
            HealthSnapshot { date: "2024-02-01".into(), score: 70 },
        ];
        assert_eq!(calculate_trend(&snapshots), TrendDirection::Improving);
    }

    #[test]
    fn test_trend_declining() {
        let snapshots = vec![
            HealthSnapshot { date: "2024-01-01".into(), score: 80 },
            HealthSnapshot { date: "2024-02-01".into(), score: 60 },
        ];
        assert_eq!(calculate_trend(&snapshots), TrendDirection::Declining);
    }

    #[test]
    fn test_completeness_full() {
        let score = calculate_completeness(
            true, true, true, true, true, true,
            true, true, true, true, true,
            1000, 20,
        );
        assert_eq!(score, 100);
    }

    #[test]
    fn test_completeness_minimal() {
        let score = calculate_completeness(
            true, false, true, false, false, false,
            false, false, false, false, false,
            50, 2,
        );
        assert!(score < 30);
    }

    #[test]
    fn test_quality_score_good() {
        let score = calculate_quality_score(3.0, 10.0, 15, 1.0, 2, 5000);
        assert!(score >= 70);
    }

    #[test]
    fn test_security_score_with_secrets() {
        let score = calculate_security_score(3, 1, 0, false, false, false);
        assert!(score < 50);
    }

    #[test]
    fn test_dependency_score_all_clean() {
        let score = calculate_dependency_score(20, 0, 0, true, 10, 100);
        assert!(score >= 90);
    }
}

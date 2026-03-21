# AXAR — Developer Identity & Analytics Design

> _The feature that shows you who you are as a developer — objectively._
> **Created by: Aksharbhai Miyani**

---

## The Core Idea

Every developer has a sense of who they are technically. "I'm a Python developer." "I mostly do frontend." "I've been learning Rust lately."

These self-assessments are based on feeling, not data. They are often inaccurate.

AXAR reads your actual machine — every project, every file, every commit, every tool install, every work session — and constructs an objective, evidence-based picture of who you actually are as a developer. Not who you think you are. Who you demonstrably are.

This is the feature that makes developers feel seen. It's the feature that goes viral.

---

## Data Sources AXAR Reads

Everything AXAR uses to build your developer identity comes from your local machine. No self-reporting. No surveys. Evidence only.

```
Git history         → when you worked, what you built, commit patterns
File timestamps     → when files were created and modified (work sessions)
Package files       → what technologies each project uses
Shell history       → what tools you use, what commands you run
Directory structure → how you organize your work
File extensions     → what languages appear in your codebase
Tool installations  → what you've installed over the years
Project manifests   → frameworks, dependencies, versions
```

---

## The Developer DNA

### Language Distribution

```rust
// Calculated from all projects
// Weighted by: lines of code (70%) + project count (20%) + recency (10%)

struct LanguageStat {
    language: String,
    total_lines: u64,
    project_count: u32,
    percentage: f32,
    trend: Trend,          // Growing, Stable, Declining
    first_seen_at: i64,
    last_used_at: i64,
}
```

Display:

```
┌── YOUR LANGUAGE DNA ────────────────────────────────────────────┐
│                                                                  │
│  TypeScript  ████████████████████░░░░  68%   47 projects        │
│              first used 3 years ago   still growing ↑           │
│                                                                  │
│  Python      ████████████░░░░░░░░░░░░  34%   18 projects        │
│              first used 4 years ago   declining ↓               │
│              (was 51% two years ago — you moved toward TS)      │
│                                                                  │
│  Rust        █████░░░░░░░░░░░░░░░░░░░  18%   3 projects         │
│              first used 3 months ago  growing fast ↑↑           │
│                                                                  │
│  Go          ████░░░░░░░░░░░░░░░░░░░░  12%   3 projects         │
│              first used 1 year ago    stable →                  │
│                                                                  │
└──────────────────────────────────────────────────────────────────┘
```

### Developer Archetype

AXAR classifies developers into archetypes based on their project portfolio:

```
Archetypes (not mutually exclusive):

Product Engineer      → builds full applications, ships products
Systems Developer     → works close to metal, performance-focused
Data Engineer         → pipelines, analysis, ML projects
Frontend Specialist   → UI-heavy projects, CSS, components
Backend Specialist    → APIs, databases, server infrastructure
Toolmaker             → CLIs, libraries, developer tools
Researcher            → notebooks, experiments, prototypes
Fullstack Generalist  → works across the entire stack
```

```
Classification algorithm:
- Count projects by type
- Weight by recency and activity
- Compare language distribution to archetype fingerprints
- Produce primary archetype + secondary archetype
- Add narrative sentence
```

Display:

```
  you are a  full-stack product engineer
  who thinks in  TypeScript
  and reaches for  Python  when data gets involved.

  you build products, not libraries.
  you start strong, ship MVPs fast,
  and sometimes lose momentum at the infrastructure parts.

  your architecture is becoming more sophisticated.
  your early projects were monoliths.
  your recent ones show clear separation of concerns.
```

---

## The Machine Timeline

A reconstructed history of your developer life, derived from evidence on your machine.

### Reconstruction Algorithm

```python
def reconstruct_timeline(db):
    events = []

    # From git history across all projects
    for project in db.get_all_projects():
        repo = git.Repo(project.path)
        first_commit = repo.git.log('--follow', '--diff-filter=A',
                                     '--format=%at', '--', '*').split('\n')[-1]
        events.append(TimelineEvent(
            type='project_created',
            timestamp=int(first_commit),
            title=f'Started {project.name}',
            project_id=project.id
        ))

    # From shell history — tool installations
    for line in parse_shell_history():
        if matches_install_pattern(line):
            tool = extract_tool_name(line)
            events.append(TimelineEvent(
                type='tool_installed',
                timestamp=get_shell_history_timestamp(line),
                title=f'Installed {tool}',
            ))

    # From file system — directory creation dates
    for project in db.get_all_projects():
        stat = os.stat(project.path)
        events.append(TimelineEvent(
            type='directory_created',
            timestamp=int(stat.st_birthtime),  # macOS/Windows
            # or st_ctime on Linux
        ))

    # Cluster events into periods
    periods = cluster_into_periods(events)
    return generate_narrative(periods)
```

Display:

```
┌── YOUR DEVELOPER TIMELINE ─────────────────────────────────────┐
│                                                                 │
│  4 years ago  ◆  you started this machine                      │
│               first thing installed: homebrew → node → git     │
│               first project: portfolio website                  │
│                                                                 │
│  3 years ago  ◆  JavaScript to TypeScript transition           │
│               switched all active projects to TS over 2 months │
│               this is when your code quality score improved    │
│                                                                 │
│  2 years ago  ◆  heavy Python period                           │
│               44 packages installed in 3 weeks                 │
│               3 venvs created. 1 ever used again.              │
│               this is when you explored data science           │
│                                                                 │
│  18 months ago ◆ freelance phase                               │
│               8 client projects in 6 months                    │
│               all JavaScript, all shipped, all paid            │
│               quality scores lower — moved fast                │
│                                                                 │
│  8 months ago ◆  started my-startup (still active)            │
│               your most architecturally mature project         │
│               also: started learning Rust                       │
│                                                                 │
│  now           ◆  TypeScript native, Rust curious              │
│               94 projects. 847k lines. still building.         │
│                                                                 │
└─────────────────────────────────────────────────────────────────┘
```

---

## Behavioral Pattern Analysis

### Pattern Types Detected

```python
PATTERN_TYPES = [
    'stall_point',          # where you consistently lose momentum
    'never_done',           # types of things you always start, never finish
    'always_done',          # things you always do in a project
    'technology_repeat',    # tools you keep reinstalling/relearning
    'architecture_habit',   # structural patterns you default to
    'quality_blind_spot',   # quality issues that appear in all your projects
]
```

### Stall Point Detection

```python
def detect_stall_points(projects):
    """
    For each project, analyze the commit history to find where
    velocity dropped to near-zero and never recovered.
    Cluster these across projects to find patterns.
    """
    stall_phases = []
    for project in projects:
        if project.git_initialized:
            commits = get_commits_with_files_changed(project)
            velocity = calculate_velocity_over_time(commits)
            stall = find_velocity_dropoff(velocity)
            if stall:
                phase = classify_project_phase(
                    project, stall.timestamp
                )
                stall_phases.append(phase)

    # What phase were most projects in when they stalled?
    common_phase = most_common(stall_phases)
    return StallPattern(
        phase=common_phase,
        count=len(stall_phases),
        projects=stall_phases
    )
```

Display:

```
┌── YOUR PATTERNS ────────────────────────────────────────────────┐
│                                                                 │
│  you always      scaffold fast and clean on day 1              │
│  you often       build the frontend before the backend         │
│  you sometimes   start testing then stop                       │
│  you rarely      write documentation proactively               │
│  you never       finish payment integrations (3 attempts)      │
│                                                                 │
│  where you stall:                                               │
│  ─────────────────                                              │
│  in 14 of your 94 projects, momentum dropped when:            │
│  the initial exciting feature was done and                      │
│  the "boring infrastructure" phase started:                     │
│  auth, payments, deployment, testing, error handling           │
│                                                                 │
│  this is not a motivation problem.                             │
│  it is a familiarity problem.                                   │
│  these feel hard because you haven't done them                 │
│  enough times for them to feel automatic yet.                  │
│                                                                 │
└─────────────────────────────────────────────────────────────────┘
```

---

## Productivity Fingerprint

### Data Collection

```rust
// File modification timestamps from all project files
// grouped by hour of day, day of week, over the past 2 years

fn calculate_productivity_fingerprint(db: &Database) -> ProductivityFingerprint {
    let modifications = db.query(
        "SELECT strftime('%H', datetime(last_modified_at, 'unixepoch')) as hour,
                strftime('%w', datetime(last_modified_at, 'unixepoch')) as day_of_week,
                COUNT(*) as count
         FROM project_files
         WHERE last_modified_at > ?
         GROUP BY hour, day_of_week",
        &[two_years_ago()]
    );

    // Calculate peak hour (highest modification count)
    // Calculate peak day (highest total modifications)
    // Calculate average session length (from gap analysis between modifications)
    // Calculate longest ever session
}
```

Display:

```
┌── YOUR PRODUCTIVITY FINGERPRINT ────────────────────────────────┐
│                                                                 │
│  work by hour of day (last 2 years)                            │
│                                                                 │
│  12am  ░░░░░░░░░░░░░░░░░░                                       │
│   3am  ░░░░░░░░░░                                               │
│   6am  ░░░░░░░░░░░░░░                                           │
│   9am  ▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒                                    │
│  12pm  ████████████████████████████                             │
│   3pm  ████████████████████████████████████████                 │
│   6pm  ████████████████████████████████████████████  ← peak    │
│   9pm  ██████████████████████████████████                       │
│  12am  ▒▒▒▒▒▒▒▒▒▒▒▒▒▒                                          │
│                                                                 │
│  peak hours:     3pm – 8pm                                     │
│  dead zone:      6am – 10am  (don't schedule meetings here)    │
│  best day:       Tuesday                                        │
│  worst day:      Monday  (barely code on Mondays)              │
│                                                                 │
│  avg session:    2 hours 20 minutes                            │
│  longest ever:   7h 44min  (Feb 16, 2024 — my-startup)        │
│  total career:   ~1,847 hours estimated                        │
│                                                                 │
└─────────────────────────────────────────────────────────────────┘
```

---

## Technical Blind Spots

### The Complete Technology Taxonomy

AXAR compares your portfolio against a taxonomy of ~200 software concepts:

```python
TAXONOMY = {
    "architecture_patterns": [
        "MVC", "MVP", "MVVM", "clean_architecture", "hexagonal",
        "microservices", "monolith", "serverless", "event_driven",
        "CQRS", "event_sourcing", "repository_pattern", "service_layer",
        "domain_driven_design"
    ],
    "testing_approaches": [
        "unit_tests", "integration_tests", "e2e_tests", "TDD",
        "property_based_testing", "snapshot_testing", "contract_testing"
    ],
    "infrastructure": [
        "docker", "kubernetes", "CI_CD", "infrastructure_as_code",
        "monitoring", "logging", "distributed_tracing"
    ],
    "data_patterns": [
        "relational_db", "document_db", "time_series_db", "graph_db",
        "caching", "message_queue", "event_streaming", "ETL_pipeline"
    ],
    "security": [
        "authentication", "authorization", "JWT", "OAuth",
        "input_validation", "rate_limiting", "encryption_at_rest"
    ],
    ...
}
```

Display:

```
┌── YOUR TECHNICAL BLIND SPOTS ───────────────────────────────────┐
│                                                                 │
│  you have never built:                                          │
│                                                                 │
│  tests  ●●●●●  zero test files across 94 projects             │
│         this is your highest-impact gap                        │
│         even one suite would change everything you ship        │
│                                                                 │
│  event-driven architecture                                     │
│         all 94 projects are request/response                   │
│         message queues and event streams are a blind spot      │
│                                                                 │
│  container deployment                                          │
│         you use Docker in dev but have never written a         │
│         production deployment configuration                    │
│                                                                 │
│  API rate limiting                                             │
│         6 of your APIs have no rate limiting                   │
│         this appears in your quality findings repeatedly       │
│                                                                 │
└─────────────────────────────────────────────────────────────────┘
```

---

## The Shareable Developer Card

### Generation

```python
def generate_developer_card(stats: DeveloperStats) -> DeveloperCard:
    return DeveloperCard(
        name=stats.git_user_name or "anonymous",
        archetype=stats.archetype,
        career_years=stats.career_years,
        total_projects=stats.total_projects,
        active_projects=stats.active_projects,
        total_lines=stats.total_lines_written,
        primary_language=stats.top_languages[0],
        secondary_language=stats.top_languages[1] if len(stats.top_languages) > 1 else None,
        learning_language=stats.fastest_growing_language,
        peak_hour=stats.peak_hour,
        best_day=stats.best_day,
        quality_avg=stats.average_quality_score,
        strongest_skill=stats.strongest_skill,
        current_focus=stats.current_focus,
        total_hours=stats.estimated_total_hours,
        generated_by="axar",
        generated_at=datetime.now().isoformat(),
    )
```

### ASCII Rendering

```
  ┌────────────────────────────────────────────────────────┐
  │  ◈  axar                              developer card   │
  ├────────────────────────────────────────────────────────┤
  │                                                        │
  │  Akshar Miyani                                         │
  │  full-stack product engineer                          │
  │  developer for  4 years, 2 months                     │
  │                                                        │
  │  TypeScript  ████████████████░░░░  primary            │
  │  Python      ██████████░░░░░░░░░░  secondary          │
  │  Rust        ████░░░░░░░░░░░░░░░░  learning           │
  │                                                        │
  │  94 projects  •  847k lines  •  12 active             │
  │  peaks at 6pm  •  best on Tuesdays                    │
  │  estimated 1,847 hours invested                       │
  │                                                        │
  │  code quality avg    71/100                           │
  │  strongest skill     frontend architecture            │
  │  current focus       Rust + systems thinking          │
  │                                                        │
  │                               npx axar                │
  └────────────────────────────────────────────────────────┘
```

### Export Formats

```
[A] ASCII — copy to clipboard for terminal sharing
[P] PNG   — beautiful image for social media posts
[M] MD    — markdown for GitHub profile README
[J] JSON  — raw data for integration
```

The PNG export uses a headless renderer to convert the ASCII card to a properly typeset image with AXAR branding. This is what people post on Twitter/X. This is what goes viral.

---

_Document Version: 1.0_
_Author: Aksharbhai Miyani_
_Project: AXAR_

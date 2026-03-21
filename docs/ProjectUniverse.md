# AXAR — Project Universe & Code Intelligence

> _Navigating 100 projects as easily as 1._
> **Created by: Aksharbhai Miyani**

---

## 1. The Core Problem

Most developers have dozens, if not hundreds, of projects scattered across their machines. 

- Where did I put that GraphQL tutorial?
- Which of these freelance projects uses Next.js?
- What was the architecture of that hackathon project from 3 years ago?
- How many of these projects are completely dead?

Without AXAR, finding the answers requires manually running `cd`, opening directories in an editor, and reading `package.json` files. 

AXAR solves this by indexing your entire machine and presenting a unified **Project Universe**.

---

## 2. Project Discovery Engine

### 2.1 How AXAR Finds Projects

AXAR uses a multi-threaded filesystem scanner (`rayon` in Rust) to traverse your directories. It identifies projects not by folder names, but by **ecosystem markers**.

```rust
// AXAR detects these files to identify a project root:
const PROJECT_MARKERS = [
    "package.json",      // Node.js / Web
    "Cargo.toml",        // Rust
    "requirements.txt",  // Python
    "pyproject.toml",    // Python
    "go.mod",            // Go
    "pom.xml",           // Java Maven
    "build.gradle",      // Java Gradle
    "composer.json",     // PHP
    "Gemfile",           // Ruby
    "pubspec.yaml",      // Dart/Flutter
    ".git",              // Generic fallback
];
```

### 2.2 Project Classification

Once a project is found, AXAR doesn't just list it. It classifies it.

- **Status**: 
  - `Active` (modified in the last 14 days)
  - `Dormant` (modified in the last 6 months)
  - `Abandoned` (untouched for > 6 months)
- **Type**: 
  - `Web App`, `CLI Tool`, `Library`, `Script`, `Research`
- **Primary Language**: Based on file extension line counts (not just the manifest).
- **Framework**: Detected via dependencies (e.g., `next`, `react`, `express`, `django`, `actix-web`).

---

## 3. The TUI: Navigating the Universe

AXAR provides a rich `ratatui` interface to browse this universe.

```text
◈ axar › projects ───────────────────────────────────────────────────

  ┌── YOUR UNIVERSE ────────────────────────────────────────────────┐
  │                                                                 │
  │  active (12)      dormant (34)       abandoned (48)             │
  │  ──────────────── ────────────────   ────────────────           │
  │                                                                 │
  │  ● my-startup       [TypeScript] [Next.js]     today            │
  │  ● rust-cli-tool    [Rust] [actix]             yesterday        │
  │  ● python-scraper   [Python] [BeautifulSoup]   3 days ago       │
  │  ● portfolio-v3     [Svelte]                   last week        │
  │                                                                 │
  │  [search: "auth"] ─────────────────────────────────────         │
  │  Found 3 projects using auth libraries                          │
  │                                                                 │
  └─────────────────────────────────────────────────────────────────┘

  [Enter] view details  [D] delete  [B] backup  [O] open in VS Code
```

---

## 4. Code Intelligence: AST Analysis

AXAR doesn't just read file paths; it reads the code. Using `tree-sitter` bindings in Rust, AXAR parses the source files of your projects to build an Abstract Syntax Tree (AST).

### 4.1 Architectural Pattern Detection

By analyzing the AST and directory structure, AXAR detects architectural patterns automatically:

- **MVC (Model-View-Controller)**: Detects separated route, controller, and model files.
- **Monolith**: High coupling, single deployable unit.
- **Microservice**: Small API surface, bounded contexts.
- **Event-Driven**: Detection of Kafka, RabbitMQ, or heavy pub/sub usage.

### 4.2 Quality Scoring

AXAR calculates a **Code Quality Score (0-100)** based on objective metrics:

1. **Cyclomatic Complexity**: Are functions too deeply nested?
2. **Duplication**: Are there large copy-pasted blocks?
3. **Documentation**: Is there a README? Are public functions commented?
4. **Error Handling**: Are `catch` blocks empty? Are Rust `unwrap()`s excessive?
5. **Testing**: Are there `*.test.js` or `#[test]` blocks?

### 4.3 The Project Detail Screen

When you press `Enter` on a project, AXAR shows you the deep analysis:

```text
◈ axar › projects › my-startup ──────────────────────────────────────

  my-startup (TypeScript / Next.js)       health: 78/100

  Summary: A full-stack web application handling user 
  authentication, data dashboards, and Stripe billing.

  ┌── ARCHITECTURE ─────────────────────────────────────────────────┐
  │  Pattern: React Server Components + REST API                    │
  │  Db: PostgreSQL (Prisma)                                        │
  │  Auth: NextAuth.js                                              │
  │                                                                 │
  │  Complexity: Medium-High                                        │
  │  Test Coverage: 12% (Critical Warning)                          │
  └─────────────────────────────────────────────────────────────────┘

  ┌── NEXT STEPS (AI Suggestions) ──────────────────────────────────┐
  │  1. Add tests for `lib/billing.ts` (High Priority)              │
  │  2. Extract `Dashboard` component into smaller pieces           │
  │  3. Update `next` from v13 to v14 (Security Patch)              │
  └─────────────────────────────────────────────────────────────────┘

  [R] run project  [C] chat with code  [ESC] back
```

---

## 5. The "What to Build Next" Engine

AXAR stops you from staring at a blank screen. By looking at your code, it knows what is missing.

If AXAR detects a `users` table schema but no authentication routes, it suggests:
> *"Implement JWT login routes for the User model."*

If AXAR detects a React component with 800 lines, it suggests:
> *"Refactor `Dashboard.tsx` into smaller child components."*

This is the bridge between a passive scanner and an active **Code Custodian**.

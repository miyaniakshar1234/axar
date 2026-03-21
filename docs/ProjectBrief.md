# AXAR — Project Brief
> *the character of your code. the character of you.*
> **Created by: Aksharbhai Miyani**

---

## Executive Summary

AXAR is a terminal-native developer intelligence system that understands your entire existence as a developer — every project, every language, every pattern, every habit — and surfaces that understanding through a jaw-dropping TUI interface built in Rust. It runs on every operating system, requires no mandatory cloud account, processes all data locally for privacy, and ships as a single binary installable in one command.

AXAR is not a dashboard. Not a scanner. Not a package manager wrapper. It is the first piece of software that treats a developer's local machine as a complete, readable, understandable record of who they are — and reflects that back with intelligence, honesty, and clarity.

---

## The Problem

Developers are the people who build the digital world. Yet they have almost no tools that understand them specifically — their history, their patterns, their growth, their current reality.

The specific problems AXAR solves:

**Discovery Problem**: Developers have projects scattered across dozens of locations. Finding a specific project takes 10–15 minutes. Some are forgotten entirely.

**Understanding Problem**: Opening an old project means spending 20 minutes figuring out what it is, what stack it uses, and what state it was left in. No tool reads code and explains projects in plain English.

**Space Problem**: Disks fill up. Developers don't know what's consuming space with enough context to make good decisions. node_modules across 60 projects can consume 40GB+ invisibly.

**Backup Problem**: Backing up projects is avoided because node_modules makes every project 10–50x larger than the actual code. The manual process of deleting dependencies across dozens of projects before backup is so painful that most developers never do it. Data gets lost.

**Version Problem**: Managing runtime versions across 10+ tools — Node, Python, Rust, Go, Ruby, Java, etc. — across different projects with different requirements is a daily source of friction and confusion.

**Self-Knowledge Problem**: Developers have no objective view of their own patterns, growth, blind spots, or behavioral habits across their career. GitHub shows commits. Nothing shows the developer to themselves.

---

## The Solution — AXAR

### One Command

```
curl -fsSL axar.dev/install | sh
axar
```

That is the entire installation and launch. AXAR scans your machine, understands everything, and presents it in a beautiful terminal interface. First scan takes ~40 seconds for a typical developer machine. Every subsequent launch is instant from cache.

### What AXAR Does

**Understands Your Projects**: AXAR finds every project on your machine regardless of where it lives. For each one it detects the language, framework, architecture pattern, what the project actually does, what state it is in, and what is missing. It reads your actual source code using static analysis and local AI to produce plain-English summaries that are accurate and specific.

**Knows Your Developer Identity**: Across all your projects, AXAR builds a complete picture — your primary and secondary languages, how your language usage has evolved over years, your architectural tendencies, your most productive hours, your work patterns, your total career statistics. It generates a developer fingerprint that is accurate and often surprising.

**Finds Your Patterns**: AXAR identifies behavioral patterns across your entire history. The places you always stall. The types of features you start but never finish. The architectural decisions you repeat. The technologies you keep installing but never using. These patterns, surfaced honestly, are genuinely valuable for growth.

**Manages Your Space**: AXAR performs a context-aware space audit. Not just "node_modules is big" but "312 projects you haven't opened in 6 months are holding 18GB of node_modules hostage — here are the ones that are safe to clean." It walks you through cleanup interactively with full context for every decision.

**Powers Your Backup**: AXAR's parallel backup engine copies all your projects to any destination — external drive, network location, anywhere — while automatically excluding all restorable dependencies (node_modules, .venv, target/, __pycache__, dist/, etc.). 847GB of projects becomes 224GB of real code in 6 minutes. The backup includes a restore manifest. On any new machine, `axar restore /path/to/backup` detects every project type and runs the correct install commands automatically.

**Manages Your Runtimes**: AXAR detects every runtime installed on your system, checks the current version against the latest available, and allows you to update all outdated tools in a single interactive session. It understands which projects require which versions and warns about compatibility issues.

**Runs Your Projects**: From the project universe view, any project can be launched with a single keypress. AXAR detects the correct start command — npm run dev, python main.py, cargo run, go run main.go, etc. — without being told.

**Tells You What to Build Next**: Based on static analysis of your project, AXAR identifies what is genuinely missing — unimplemented API routes, incomplete features, security gaps, architectural improvements — and presents them as a prioritized list with reasoning.

---

## Target Users

### Primary
**Independent developers** — freelancers, students, hobbyists, side project builders — who have accumulated many projects over years and have no tools to understand or manage them holistically.

### Secondary
**Professional developers** — engineers at companies who maintain complex local development environments and need better visibility into their machine's state.

### Tertiary
**Students** — computer science and software engineering students who are building their first projects and want objective feedback on code quality, architecture, and growth.

---

## Key Differentiators

| Feature | AXAR | GitHub | VS Code | htop | ncdu |
|---------|------|--------|---------|------|------|
| Understands all local projects | ✓ | ✗ | ✗ | ✗ | ✗ |
| Explains what projects do in plain English | ✓ | ✗ | ✗ | ✗ | ✗ |
| Developer identity and pattern analysis | ✓ | ✗ | ✗ | ✗ | ✗ |
| Smart backup excluding dependencies | ✓ | ✗ | ✗ | ✗ | ✗ |
| Cross-project code quality comparison | ✓ | ✗ | ✗ | ✗ | ✗ |
| Productivity fingerprint from actual data | ✓ | ✗ | ✗ | ✗ | ✗ |
| Runs entirely locally — no data sent | ✓ | ✗ | ✓ | ✓ | ✓ |
| Works on Windows, Mac, Linux natively | ✓ | Web | ✓ | ✗ | ✗ |
| Single binary, zero dependencies | ✓ | ✗ | ✗ | ✓ | ✓ |

---

## Business Model

### Phase 1 — Open Source Core
AXAR launches as fully open source under MIT license. The goal is adoption, trust, and community building. Zero cost. The open source version includes all core features.

### Phase 2 — AXAR Pro (Individual)
Optional paid tier for individual developers. Features: AXAR Cloud sync across machines, AXAR Wrapped annual report, advanced AI analysis with cloud model option, priority feature requests. Pricing: $4/month or $40/year.

### Phase 3 — AXAR Team
For development teams. Features: team aggregate analytics, shared code quality standards, team backup solutions, onboarding acceleration for new developers. Pricing: $8/developer/month.

### Phase 4 — AXAR Enterprise
For larger organizations. Custom deployment, SSO, compliance features, dedicated support.

---

## Success Metrics

### Launch Metrics (Month 1)
- 1,000+ GitHub stars within first week
- 500+ unique machine installs tracked via opt-in telemetry
- Front page of Hacker News "Show HN" post
- 50+ organic social shares of developer identity cards

### Growth Metrics (Month 3)
- 10,000+ GitHub stars
- 5,000+ weekly active users
- 20+ countries with active users
- 100+ GitHub issues indicating genuine real-world usage

### Maturity Metrics (Month 6)
- 25,000+ GitHub stars
- First external contributor pull requests merged
- Coverage in developer newsletters and blogs
- Foundation for Pro tier launch

---

## Timeline

| Phase | Duration | Milestone |
|-------|----------|-----------|
| Phase 1 | Month 1–2 | Core Rust binary, TUI, project discovery, runtime detection |
| Phase 2 | Month 3 | Code intelligence, AST analysis, project understanding |
| Phase 3 | Month 4 | AI brain, developer DNA, pattern analysis |
| Phase 4 | Month 5 | Backup engine, space audit, interactive cleaner |
| Phase 5 | Month 6 | Polish, Go backend, stats dashboard, public launch |

---

## Creator

**Akshar Miyani** — Computer Science student, Gujarat, India.

AXAR is Akshar's 6th semester project — built not to satisfy academic requirements but to build something the world has not seen. The name AXAR comes from Akshar's own name, which in Sanskrit means *character* — the atom of language, and the nature of a person. The name is permanently embedded in the product.

---

*Document Version: 1.0*
*Author: Aksharbhai Miyani*
*Project: AXAR*

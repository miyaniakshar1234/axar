# AXAR — Command Design & Entry Point Philosophy

### One Command. Everything. Always.

> **Created by: Akshar Miyani**

---

## The Core Insight

You opened this document because you want `axar` to feel like opening YouTube. Not like running `ffmpeg`.

That distinction is everything.

YouTube has one URL. You arrive. Everything is there. You navigate with your eyes and hands, not with remembered flags. Nobody opens YouTube by typing `youtube.com --watch --video-id=abc123 --quality=1080p`. That would be insane. Yet that is exactly how most CLI tools work. They make the user the lookup table.

AXAR refuses this model entirely.

```bash
axar
```

That is the complete user interface for 95% of everything AXAR can do. One word. Hit Enter. The entire system opens. You navigate with keyboard — arrow keys, single-letter shortcuts, Enter, Escape — exactly like a website. No memorization. No documentation lookup. No `axar --help` before every session.

The optional arguments exist for the 5% of use — scripting, piping, automation, one-quick-thing situations. They are a power feature, not the primary interface.

---

## Part One — The Philosophy in Depth

### The Website Mental Model

When you open Instagram, you don't think about commands. You open it. Things are visible. You interact with what you see. The interface teaches itself through visibility — you can see the options, so you don't need to memorize them.

AXAR's TUI works identically. Every screen shows exactly what actions are available at the bottom. Every item shows what pressing Enter will do. Every metric shows what it means. The interface is self-documenting at all times.

The critical difference from a website: AXAR runs at the speed of native code. Opening `axar` on a machine with a warm cache (any launch after the first) takes under 500 milliseconds from command to interactive TUI. That is faster than many websites load their first kilobyte.

### Why Arguments Exist at All

Arguments are not the primary interface. They are the escape hatch for three specific situations:

**Situation 1 — You need one specific piece of information right now.** You're in a script. You want the current Node.js version. `axar version node`. Done. No TUI. Just the answer. Pipeable. Scriptable.

**Situation 2 — You want to trigger one specific action non-interactively.** CI pipeline. Automated backup. Cron job. `axar backup --dest /mnt/external --quiet`. Runs, completes, exits. No human in the loop.

**Situation 3 — You want to share a specific AXAR view with a colleague.** `axar --screen projects --filter active`. Opens AXAR directly on the projects screen, filtered to active. Useful for "look at this specific view" sharing.

Outside these three situations, the correct interface is always just `axar`.

### The Principle of Invisible Depth

A great interface has shallow surface and deep capability. The surface — what you see immediately — should be obvious and navigable without instruction. The depth — everything the tool can do — should be accessible from that surface through natural exploration.

AXAR's surface is the home screen. It shows exactly what matters right now. Everything else is one keypress away. The user discovers capability by exploring, not by reading a manual.

This is why arguments are documented but never required. A user who never reads the argument documentation can use 100% of AXAR's features through the TUI. A user who reads the argument documentation gains automation superpowers. Both experiences are valid and complete.

---

## Part Two — The Single Command Experience

### What Happens When You Type `axar`

```
$ axar
```

And press Enter.

**Milliseconds 0–50:** The binary starts. SQLite opens. The last scan state is read. Terminal capabilities are detected (true color, unicode level, dimensions).

**Milliseconds 50–200:** If cached data exists (any launch after the first): the home screen renders immediately with last-known data. The user sees their machine's state before 200ms have elapsed.

**Milliseconds 200–500:** The background engine starts quietly. It checks for changes since the last scan using the daemon's change log. If the machine state hasn't changed, nothing runs. If changes are detected, the affected tasks run silently in the background and the screen updates as results arrive.

**First launch only (no cache):** The first-run experience plays — the welcome screen, the telemetry question, then the full scan with the engine visualization. This happens once, ever, on first install.

**From 500ms onward:** Full interactive TUI. Navigate freely.

### The Home Screen — The "URL Landing Page"

The home screen is AXAR's landing page. Like YouTube's homepage, it shows the most important information immediately and provides clear paths to every other section.

```
◈ axar ──────────────────────────────────────────── March 20, 2024  14:32 ─

  good afternoon, Akshar.

  ┌── YOUR MACHINE ─────────────────────┬── RIGHT NOW ────────────────────┐
  │  MacBook Pro M2  ·  macOS 14.3      │  ⚠  node v18 — security risk   │
  │  16 GB  ·  85% disk  ·  healthy     │  ●  7 tools need updating       │
  │  health: 67/100  ↓                  │  ✦  21.6 GB recoverable space   │
  └─────────────────────────────────────┴─────────────────────────────────┘

  ┌── YOUR PROJECTS ─────────────────────────────────────────────────────┐
  │  94 found   ·   12 active   ·   31 dormant   ·   51 abandoned        │
  │                                                                       │
  │  ◉ my-startup          TypeScript  ·  71/100  ·  opened today        │
  │  ◉ rust-adventure      Rust        ·  84/100  ·  opened yesterday    │
  │  ◎ ml-experiments      Python      ·  61/100  ·  3 days ago          │
  └─────────────────────────────────────────────────────────────────────┘

  ┌── YOUR IDENTITY ─────────────────────────────────────────────────────┐
  │  TypeScript ████████████████░░░░  68%                                │
  │  Python     ██████████░░░░░░░░░░  34%   4 years building  ·  847k ✎  │
  │  Rust       █████░░░░░░░░░░░░░░░  18%                                │
  └─────────────────────────────────────────────────────────────────────┘

  [P] projects  [S] system  [A] analytics  [B] backup  [E] engine  [?] help

──────────────────────────────────────────────────── ◈ axar · full mode ─
```

Every section is clickable (via keyboard). Every letter shortcut is visible. The user never needs to guess what to do next.

### Navigation — The Keyboard Is The Mouse

Inside AXAR, keyboard navigation is the complete interface:

```
UNIVERSAL (work from any screen)
  ?          toggle full help overlay
  ESC        go back one level
  Q          quit AXAR
  H          go home
  /          open search (searches projects, tools, everything)

HOME SCREEN SHORTCUTS
  P          open projects
  S          open system
  A          open analytics
  B          open backup
  E          open engine view
  I          open developer identity / card
  C          open chat

PROJECT NAVIGATION
  ↑ ↓        move selection
  →  Enter   open selected project
  ←  ESC     go back
  R          run selected project
  Space      inspect selected project (preview pane)
  F          filter (opens filter menu inline)

SYSTEM SHORTCUTS
  U          open updater
  T          open temp file audit
  D          open dependency audit

EVERYWHERE
  Tab        cycle through interactive elements
  Enter      activate selected element
  Numbers    jump to numbered items (1-9)
```

This is the complete interface. Nothing else is needed.

---

## Part Three — The Argument System

Arguments exist as a second interface for power users. They are designed around one rule: **every argument does exactly one specific thing, completely, and exits.**

No argument opens the TUI. Arguments are for non-interactive use. The TUI is for interactive use. These two modes never mix.

### The Argument Grammar

```
axar [screen] [action] [flags]

screen:   which part of AXAR to use (optional, defaults to TUI)
action:   what to do (optional, depends on screen)
flags:    modifiers (optional, always have defaults)
```

### Complete Argument Reference

```
───────────────────────────────────────────────────
LAUNCH ARGUMENTS  (modify how the TUI opens)
───────────────────────────────────────────────────

axar
  Opens full TUI on home screen. Always works. Always correct.

axar --screen [name]
  Opens TUI directly on specified screen.
  screens: home, projects, system, analytics, backup, identity, engine, chat
  example: axar --screen system
  use case: teammate sends you "run axar --screen projects to see what I mean"

axar --filter [query]
  Opens TUI with a search filter pre-applied.
  example: axar --filter "TypeScript active"
  use case: quickly navigate to a specific subset

axar --rescan
  Forces a complete rescan ignoring all cached data.
  Opens TUI and shows the engine visualization.
  use case: something changed dramatically, start fresh

axar --dev
  Opens TUI in developer mode with verbose engine output.
  Shows IPC traffic, task timing, database queries.
  use case: debugging AXAR itself or contributing


───────────────────────────────────────────────────
QUERY ARGUMENTS  (print one answer, exit)
───────────────────────────────────────────────────

axar version
  Prints AXAR's own version.
  output: 1.0.0
  pipeable: yes

axar version [tool]
  Prints the installed version of a specific tool.
  example: axar version node        →  18.2.0
  example: axar version python      →  3.12.2
  example: axar version rust        →  1.77.0
  pipeable: yes
  use case: scripts that need to check runtime versions

axar version [tool] --latest
  Prints the latest available version of a specific tool.
  example: axar version node --latest    →  22.1.0
  use case: CI scripts checking if update needed

axar version [tool] --check
  Prints: current, latest, and whether an update is available.
  example: axar version node --check
  output:
    current  18.2.0
    latest   22.1.0
    status   outdated (4 major versions behind)  ⚠
  use case: status checks in monitoring scripts

axar status
  Prints a concise machine health summary.
  output:
    machine   MacBook Pro M2  ·  macOS 14.3
    health    67/100  ·  declining
    projects  94 total  ·  12 active
    disk      85%  ·  38 GB recoverable
    tools     7 outdated  ·  2 security risks
  pipeable: yes

axar status --json
  Same as above but as JSON for programmatic consumption.
  use case: feeding AXAR data into other scripts or dashboards

axar projects
  Prints a list of all projects.
  output: one line per project: name  language  status  last-opened
  pipeable: yes

axar projects --active
  Only active projects (opened in last 30 days).

axar projects --json
  Projects as JSON array.
  use case: other scripts that want to know about your projects

axar health
  Prints the system health score with component breakdown.
  output:
    overall      67/100
    security     55/100  ·  node v18 EOL, java v11 EOL
    cleanliness  58/100  ·  21.6 GB temp, 623 GB deps
    currency     71/100  ·  7 tools outdated
  pipeable: yes


───────────────────────────────────────────────────
ACTION ARGUMENTS  (do one thing, exit)
───────────────────────────────────────────────────

axar backup
  Runs backup interactively (opens TUI for destination selection).
  This is the only action that opens partial TUI by design —
  choosing a backup destination requires human judgment.

axar backup --dest [path]
  Runs backup non-interactively to specified destination.
  example: axar backup --dest /Volumes/External/backups
  output: progress to stdout, summary on completion
  exit codes: 0 = success, 1 = partial failure, 2 = total failure
  use case: cron jobs, automated backup scripts

axar backup --dest [path] --quiet
  Runs backup with no output except errors.
  use case: cron jobs where log spam is unwanted

axar backup --dest [path] --dry-run
  Shows what would be backed up without doing it.
  output: project list, size breakdown, estimated time
  use case: verify before committing

axar restore [backup-path]
  Runs restore from a backup non-interactively.
  Reads the manifest, copies projects, installs dependencies.
  output: progress per project
  use case: new machine setup automation

axar clean --temp
  Cleans all temp files that AXAR has classified as safe to delete.
  Asks for confirmation unless --yes is passed.
  output: list of what was cleaned, total space freed

axar clean --deps [project-name]
  Cleans dependency directories for one specific project.
  example: axar clean --deps my-startup
  output: what was deleted, space freed, restore command

axar clean --deps --dormant
  Cleans dependencies from all projects not opened in 6+ months.
  Asks for confirmation unless --yes is passed.
  Use case: quick space recovery on a full disk

axar update
  Opens the interactive updater TUI screen.
  Same as axar --screen system then pressing U.

axar update [tool]
  Updates one specific tool non-interactively.
  example: axar update rust
  output: progress, result
  exit code: 0 = success, 1 = failed

axar update --all --safe
  Updates all tools where AXAR classifies the update as safe
  (no major version jumps, no known compatibility risks).
  Non-interactive. Exits when complete.
  use case: weekly automated "keep tools fresh" script

axar doctor
  Runs AXAR's self-diagnostics and prints the report.
  Shows: all subsystem health, IPC status, model availability.
  exit code: 0 = all healthy, 1 = warnings, 2 = failures
  use case: "is AXAR working correctly?" check

axar export --card
  Exports the developer identity card.
  With no format specified: opens format selection in TUI.

axar export --card --format [png|svg|ansi|json|md]
  Exports the card in specified format without opening TUI.
  example: axar export --card --format png --out card.png
  use case: CI/CD pipeline that updates README with fresh card


───────────────────────────────────────────────────
INFORMATION ARGUMENTS  (meta, about AXAR itself)
───────────────────────────────────────────────────

axar --version
  Prints AXAR version. Short form: axar -v
  output: axar 1.0.0

axar --help
  Prints this reference. But honestly: just run axar.
  The TUI explains itself.

axar --about
  Prints the AXAR story: name origin, creator, philosophy.

axar doctor
  Runs self-diagnostics. Checks all subsystems.
  See full description in action arguments above.
```

### The `--json` Flag — Available Everywhere

Every query and status command supports `--json`:

```bash
axar version node --json
# { "tool": "node", "current": "18.2.0", "latest": "22.1.0",
#   "outdated": true, "gap": "major", "versions_behind": 4 }

axar status --json
# { "health": 67, "projects": 94, "active": 12, ... }

axar projects --json
# [ { "name": "my-startup", "language": "TypeScript", ... }, ... ]
```

This makes AXAR a data source for any script, dashboard, or automation that wants machine intelligence.

### The `--quiet` Flag — Available on All Actions

Suppresses all output except errors. Exit code communicates success/failure.

```bash
axar backup --dest /mnt/ext --quiet && echo "backup done" || echo "backup failed"
```

### Exit Code Contract

```
0    success — action completed, no issues
1    partial — action completed with warnings or minor failures
2    failure — action could not complete
3    skipped — action was not needed (e.g., backup when nothing changed)
```

All scripts can rely on these codes. They never change between versions.

---

## Part Four — The First Run Experience

### What the Very First `axar` Does

When a user runs `axar` on a machine where AXAR has never run before, the experience is deliberately different from every subsequent launch.

```
◈ axar ────────────────────────────────────────────────────────────────────


                                 ◈  A X A R


                    the character of your code.
                    the character of you.


                    by Akshar Miyani


         ─────────────────────────────────────────────────────


         before we start, one question.

         can axar share anonymous usage data?

         what's sent:        OS type, features used, country
         what's never sent:  your code, your files, anything personal

         you can change this anytime in settings.


                   [ Y  yes, happy to help ]   [ N  no thanks ]


         ─────────────────────────────────────────────────────

         press Y or N                          axar.dev/privacy
```

The welcome screen is quiet. No ASCII art explosion. No walls of text. One question. Two choices. Clean.

After the choice:

```
◈ axar ────────────────────────────────────────────────────────────────────


         let me learn your machine.
         this takes about 40 seconds.
         it will never need to do this again.


         ─────────────────────────────────────────────────────

         ◉  finding projects         ████████████████████  done  · 94 found
         ◉  reading your tools       ████████████████████  done  · 47 found
         ◉  scanning for space       ████████████░░░░░░░░   61%  · 21.6 GB so far
         ◉  reading git history      ████████░░░░░░░░░░░░   40%  · 38 repos
         ○  understanding your code  ░░░░░░░░░░░░░░░░░░░░  waiting
         ○  asking the AI            ░░░░░░░░░░░░░░░░░░░░  waiting


         ─────────────────────────────────────────────────────

         things I've found so far:

         94 projects across 7 locations
         47 tools installed
         21.6 GB of temp files
         623 GB of restorable dependencies

         ─────────────────────────────────────────────────────

         [E] watch the engine in detail    [wait quietly]

──────────────────────────────────────────────────── ◈ axar · full mode ─
```

The scan screen shows real progress without being technical. "Reading your tools" not "T04 Runtime Detector running." "Understanding your code" not "AST parsing." The language is human. The progress is real. The user is informed, not confused.

On completion:

```
         ─────────────────────────────────────────────────────

         ✓  done.  I know your machine now.

         here's what I found.


         press any key to continue.

         ─────────────────────────────────────────────────────
```

Then the home screen appears. All data. Instant. No loading. Because it was loaded during the scan.

---

## Part Five — Shell Integration

### Tab Completion

AXAR installs shell completion scripts for zsh, bash, and fish during installation. These provide:

```bash
$ axar <TAB>
backup    clean     doctor    export    health    projects
restore   status    update    version   --filter  --screen

$ axar version <TAB>
node    python    rust    go    java    ruby    docker
deno    bun       gh      git   aws     kubectl terraform

$ axar --screen <TAB>
home    projects    system    analytics    backup    identity    engine    chat
```

Tab completion makes the argument system discoverable without reading documentation. The user explores arguments by pressing Tab, exactly like navigating the TUI by pressing keys.

### Shell Aliases That AXAR Suggests

After first run, AXAR optionally suggests adding convenient aliases:

```bash
# These are offered, never forced:
alias ax='axar'                          # shortest possible invocation
alias axp='axar --screen projects'       # jump straight to projects
alias axs='axar --screen system'         # jump straight to system
alias axv='axar version'                 # version checking shorthand
alias axb='axar backup --dest'           # backup shorthand
```

The aliases are shown in a neat block with an option to add them to `~/.zshrc` or `~/.bashrc` automatically.

### The `axar` Command in Scripts

Because all query commands are pipeable and produce clean output:

```bash
# Check if Node needs updating in a CI script
CURRENT=$(axar version node)
LATEST=$(axar version node --latest)
if [ "$CURRENT" != "$LATEST" ]; then
  echo "Node update needed: $CURRENT → $LATEST"
  exit 1
fi

# Weekly automated backup via cron
0 2 * * 0 axar backup --dest /Volumes/Backup --quiet

# Generate fresh developer card for README in CI
axar export --card --format png --out assets/developer-card.png

# Health check in a monitoring script
HEALTH=$(axar health --json | jq '.overall')
if [ "$HEALTH" -lt 60 ]; then
  notify "AXAR health score low: $HEALTH"
fi
```

---

## Part Six — The `axar` Entry Point Architecture

### How One Binary Becomes Both Experiences

The AXAR binary makes its TUI/argument decision in the first 10 milliseconds:

```
axar started
    ↓
parse argv
    ↓
is argv empty or only --screen/--filter/--rescan/--dev?
    ↓ yes                    ↓ no
open TUI              parse action argument
                            ↓
                      execute action
                            ↓
                      print result
                            ↓
                      exit with code
```

The TUI path and the argument path are completely separate execution paths in the binary. No argument accidentally opens the TUI. No TUI mode accidentally exits without user input.

### Graceful Degradation for Non-TTY Contexts

If `axar` is run without a TTY attached (in a pipe, in a CI environment), it automatically switches to non-interactive mode:

```bash
# These all work without a TTY:
axar status | grep health
axar projects | head -10
echo "node" | xargs axar version
axar backup --dest /mnt/ext --quiet
```

If `axar` is run with no arguments in a non-TTY context, it prints the status output (same as `axar status`) rather than attempting to open a TUI that would fail. This makes `axar` safe to use in any context without thinking about it.

### Binary Size and Startup Time Contract

The argument path has strict performance requirements:

- `axar version node` — maximum 50ms from invocation to output
- `axar status` — maximum 100ms from invocation to output
- `axar health` — maximum 100ms from invocation to output

These are guaranteed by reading only from the SQLite cache. No disk scanning. No network calls. No Python brain. Just a database query and a print.

The TUI path:

- With warm cache — maximum 500ms from invocation to interactive TUI
- First launch — scan duration + screen render

---

## Part Seven — What "Just `axar`" Means to Different Developers

### The Student (First Week with AXAR)

Types `axar`. Sees the home screen. Doesn't read the argument documentation. Navigates with arrow keys and the visible shortcuts. Discovers everything through exploration. Never needs to read the docs for basic use. This is the intended experience for 90% of sessions.

### The Power User (Six Months Later)

Has `axv` aliased. Knows `axar backup --dest /mnt --quiet` for their weekly cron. Has a CI step that runs `axar health --json` and alerts if the score drops. Still opens `axar` for exploration sessions because the TUI gives context that arguments can't.

### The Sysadmin (SSH Session)

SSHes into a remote machine. Types `axar`. Gets the full TUI. All features work identically over SSH — because AXAR is a terminal application, not a web app. No port forwarding. No browser. No VPN. Just SSH and `axar`.

### The Skeptic (First Encounter)

A colleague says "run axar on your machine." Types `axar`. Home screen appears in under 500ms. Sees their machine's health score, their projects list, their language breakdown. Says "how does it know this?" That is the intended reaction. The question "how does it know?" means the tool has demonstrated genuine intelligence — the best possible first impression.

---

## Summary

```
axar        →  everything, interactive, now
axar [x]    →  one specific thing, non-interactive, scriptable
```

Two modes. Complete coverage. No memorization required for either.

The TUI is the product. The arguments are the API. Both are first-class. Neither requires the other.

The single command `axar` is AXAR's entire promise made real:
run one command, understand everything, start navigating your developer life —
in under 500 milliseconds, on any machine, in any terminal, anywhere.

---

_Document Version: 1.0 — Final_
_Author: Akshar Miyani_
_Project: AXAR — the character of your code. the character of you._

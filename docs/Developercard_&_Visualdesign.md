# AXAR — Visual Design System & Developer Profile Card

### The End of ASCII. The Beginning of Terminal-Native Design.

> **Created by: Aksharbhai Miyani**

---

## The Problem With Every Existing TUI

Every terminal application made in the last 40 years shares a design vocabulary that was inherited from 1970s hardware constraints, not chosen:

```
┌──────────────────────────────┐
│  Title                       │
│  Item 1  ████████░░  80%     │
│  Item 2  ████░░░░░░  40%     │
└──────────────────────────────┘
```

Box-drawing characters. Block progress bars. Monochrome or 8-color palettes. Fixed grids. No depth. No hierarchy. No visual personality.

These constraints no longer exist. Modern terminal emulators — WezTerm, Kitty, iTerm2, Windows Terminal, Ghostty — support 24-bit true color (16.7 million colors), Sixel graphics (actual pixel images), the Kitty graphics protocol, Unicode's entire 143,000+ character set, and per-character color control at the individual cell level.

AXAR does not inherit the 1970s aesthetic. AXAR is built for 2025 terminals, with a thoughtful degradation path for older environments.

---

## Part One — The AXAR Visual Design Philosophy

### Four Principles That Drive Every Decision

**Principle 1 — Terminal-Native, Not Browser-Envious**
AXAR does not try to look like a web application rendered in a terminal. It does not fake shadows using `░` characters to mimic a CSS drop-shadow. It does not simulate gradients poorly to approximate CSS background gradients.

Instead, AXAR asks: what is _beautiful_ in a terminal, on its own terms? The answer involves precision, density, deliberate color, purposeful whitespace, and the feeling that every character was placed intentionally. The aesthetic is closer to a Figma design system than to a retro terminal game — but expressed in monospace glyphs rather than pixels.

**Principle 2 — Capability-Aware Rendering**
On first launch, AXAR detects what the current terminal can actually do: true color support, Unicode block character rendering quality, Sixel graphics capability, Kitty graphics protocol support, available terminal dimensions. The rendering engine selects the highest-capability visual mode available, with automatic graceful degradation. A user on WezTerm with Kitty protocol sees the full experience. A user on a legacy terminal sees a clean, minimal, still-intentional design — not a broken one.

**Principle 3 — Every Pixel Has Purpose**
In a fixed-width character grid, "pixels" are characters. Each character cell is approximately 8×16 pixels in physical screen space. AXAR treats every cell as a deliberate placement. Using Braille patterns (U+2800–U+28FF), which divide each character cell into a 2×4 dot grid, gives AXAR an effective resolution of up to ~160×180 "pixels" in a standard terminal window — far finer than character-level resolution.

Half-block characters (▀▄ U+2580, U+2584) provide 2× vertical resolution. Quarter-block characters (▘▝▖▗ U+2596–U+259F) provide 4× spatial resolution within a character cell. AXAR uses all of these combined to produce curves, arcs, smooth fills, and shapes that have never been possible in a terminal application that relies only on ASCII.

**Principle 4 — Color as Architecture**
Color in AXAR is not decoration. Every color carries meaning. The color system has semantic layers: structural colors (how the layout is organized), status colors (system health, task state), data colors (language identities, metric values), and interactive colors (hover, focus, selected states). When a user sees a specific color in AXAR, they instinctively know what type of information it represents — because the system is consistent across every screen.

---

## Part Two — The Color System

### Design Rationale

AXAR operates primarily on dark terminal backgrounds. The color system is built for dark mode as the canonical context, with a light mode variant for developers who prefer it.

The palette uses three strategic decisions:

**Decision 1 — Electric accent with warm secondary.** The primary accent (electric cyan) signals "AXAR" — it appears on the logo mark, interactive elements, and data highlights. It is vivid against dark backgrounds without being aggressive. The secondary accent (amber orange) signals "attention" — outdated tools, warnings, stall points. Together they create a palette that feels technical, precise, and modern.

**Decision 2 — Language-coded data colors.** Every programming language in AXAR has a canonical color derived from its community's established visual identity. TypeScript is royal blue (matching its logo). Python is warm yellow-green (matching its brand). Rust is burnt orange. Go is teal. JavaScript is sunflower yellow. These colors appear consistently in language bars, project type indicators, and the identity ring. A developer who knows the languages recognizes the colors instantly.

**Decision 3 — Status is universal.** Green means healthy. Amber means attention needed. Red means action required now. These are never overridden for other purposes.

### The Color Palette — Exact Values

```
PRIMARY COLORS
  ◈ Electric Cyan       #00D4FF   RGB(0, 212, 255)     — AXAR brand, active, selected
  ◈ Deep Navy           #0A0E27   RGB(10, 14, 39)      — primary background
  ◈ Card Surface        #111526   RGB(17, 21, 38)      — card/panel background
  ◈ Raised Surface      #1A2040   RGB(26, 32, 64)      — elevated elements
  ◈ Border              #2A3560   RGB(42, 53, 96)      — subtle borders
  ◈ Border Active       #3D52A0   RGB(61, 82, 160)     — focused/active borders

SECONDARY COLORS
  ◈ Amber               #FF8C42   RGB(255, 140, 66)    — warnings, attention, accents
  ◈ Rose                #FF4D6D   RGB(255, 77, 109)    — critical, errors, EOL
  ◈ Emerald             #00E676   RGB(0, 230, 118)     — success, current, healthy
  ◈ Violet              #7C3AED   RGB(124, 58, 237)    — AI features, Python brain
  ◈ Gold                #FFD93D   RGB(255, 217, 61)    — highlights, JavaScript

TEXT COLORS
  ◈ Text Primary        #E2E8F0   RGB(226, 232, 240)   — main readable text
  ◈ Text Secondary      #8899BB   RGB(136, 153, 187)   — labels, descriptions
  ◈ Text Dim            #4A5680   RGB(74, 86, 128)     — hints, placeholders, disabled
  ◈ Text Inverse        #0A0E27   RGB(10, 14, 39)      — text on bright backgrounds

LANGUAGE IDENTITY COLORS
  ◈ TypeScript          #3178C6   royal blue
  ◈ JavaScript          #F7DF1E   sunflower yellow (dark text)
  ◈ Python              #4B8BBE   sky blue + #FFD43B gold (dual-tone)
  ◈ Rust                #CE422B   burnt orange
  ◈ Go                  #00ADD8   teal cyan
  ◈ Java                #E76F00   deep amber
  ◈ Ruby                #CC342D   ruby red
  ◈ PHP                 #8892BF   periwinkle
  ◈ C/C++               #659AD2   steel blue
  ◈ Kotlin              #7F52FF   purple
  ◈ Swift               #FA7343   coral orange
  ◈ Dart/Flutter        #54C5F8   sky blue
  ◈ Lua                 #000080   navy (with gold mark)
  ◈ Zig                 #F7A41D   golden orange
  ◈ Shell/Bash          #4EAA25   terminal green

GRADIENT PAIRS (start → end, left to right)
  ◈ Brand gradient      #00D4FF → #3D52A0   cyan to deep blue
  ◈ Health gradient     #00E676 → #00D4FF   emerald to cyan
  ◈ Warning gradient    #FFD93D → #FF8C42   gold to amber
  ◈ Critical gradient   #FF8C42 → #FF4D6D   amber to rose
  ◈ AI gradient         #7C3AED → #00D4FF   violet to cyan
```

### Gradient Rendering in Terminal

True gradients in terminals require per-character color interpolation. For a 40-character wide gradient from color A to color B, each character cell receives an interpolated RGB value calculated by linear interpolation across the HSL color space (not RGB — HSL interpolation produces more perceptually uniform gradients).

For terminals without true color support (256-color mode): AXAR maps the gradient to the nearest 256-color approximations, producing stepped gradients that still read as gradient rather than flat color.

For 16-color terminals: AXAR falls back to two-tone designs using the closest pair of available colors, replacing gradients with solid fills and using brightness contrast for hierarchy.

---

## Part Three — The Component Library

### The AXAR Mark and Wordmark

The AXAR mark (◈) — Unicode character U+25C8, "White Diamond Containing Black Small Diamond" — appears in Electric Cyan (#00D4FF) at every level of the UI where AXAR identifies itself. It is the visual anchor of the brand.

The full wordmark in terminal contexts uses the mark followed by spaced letters rendered with per-character color that transitions from Electric Cyan to Deep Blue along the brand gradient. The visual effect is a subtle left-to-right shine across the word.

### Borders and Surfaces

AXAR abandons the standard box-drawing character set (┌┐└┘│─) for panel borders. Instead:

**Level 1 — Structural panels:** Use a refined single-line border with rounded corners from the Unicode "rounded box" subset, combined with a 1-character color shadow beneath and to the right simulated using dimmer versions of the border color.

**Level 2 — Elevated cards:** Use a gradient border — each character cell of the border is individually colored along the border gradient (Electric Cyan at top-left, transitioning to Deep Blue at bottom-right). The effect is a glowing edge that gives the card visual depth without using actual gradients behind the content.

**Level 3 — Active/focused elements:** The border brightens to Electric Cyan, creating a visual "glow" effect. This is achieved by brightening the border character's foreground color to full #00D4FF intensity.

**Surfaces are layered:** Background (#0A0E27), Card Surface (#111526), Raised Surface (#1A2040). The three-level system creates a z-axis even in a flat terminal environment. Elements at higher levels have lighter backgrounds, creating intuitive depth perception.

### Typography in Monospace

Terminal typography is constrained to one proportional family: the user's terminal font. AXAR cannot control font choice. What it can control is weight (bold, normal), style (italic on supported terminals), and most importantly, color and spacing.

AXAR's typographic hierarchy:

**Display (Level 1) — Screen titles and numbers:**
Large metrics like "94 projects" or "67/100" use bold + Electric Cyan. These are the numbers a user's eye lands on first.

**Heading (Level 2) — Section titles:**
Bold + Text Primary. Capitalized. 1 line of space above, immediately followed by content.

**Body (Level 3) — Descriptions and labels:**
Normal weight + Text Secondary (#8899BB). This is the quiet majority of text.

**Metadata (Level 4) — Hints, timestamps, identifiers:**
Normal weight + Text Dim (#4A5680). Present but not demanding attention.

**Code (Level 5) — File paths, commands, versions:**
Normal weight + Amber (#FF8C42) or Language Identity Color. Code-flavored content gets a distinct visual identity from prose.

**Accent (decorative) — Icons, marks, separators:**
Strategic single characters (◈ ◆ ● ▸ ─ ·) in Electric Cyan or Amber create visual rhythm without weight.

### Progress Indicators — Beyond Block Characters

Standard progress bars use 10 block characters. AXAR uses a system with 24 effective fill levels per character position, produced by combining:

- Full block ██
- Seven-eighths ▉
- Three-quarters ▊
- Five-eighths ▋
- Half ▌
- Three-eighths ▍
- One-quarter ▎
- One-eighth ▏

This gives 8× the resolution of a simple full/empty block system. A 40-character-wide progress bar has 320 discrete fill levels — visually indistinguishable from a smooth analog bar.

Additionally, AXAR's progress bars use the gradient color system: the filled portion uses a gradient from the metric's "healthy" color to its current-state color. A code quality bar at 85% fills with an emerald-to-cyan gradient. The same bar at 35% fills amber-to-rose — visually communicating both value and quality without reading the number.

### Data Visualization — Braille Charts

Braille characters (U+2800–U+28FF) use a 2×4 dot grid within each character cell. AXAR uses Braille for:

**Sparklines** — inline trend graphs for metrics like "quality score over 12 months" rendered as a tiny area chart within a single row of the display. At typical terminal font metrics, a 10-character Braille sparkline encodes 20 horizontal and 32 vertical data points.

**Activity heatmaps** — the developer's productivity fingerprint rendered as a 24×7 grid of Braille cells showing activity intensity per hour per day. Each cell's dot density encodes activity level, and each cell is individually colored from dim (#4A5680) to vivid (#00D4FF) based on activity.

**Language distribution rings** — partial-circle arc segments for each language, rendered using a Braille-over-Unicode hybrid technique that approximates smooth circular arcs within the character grid. Each arc segment uses the language's identity color.

---

## Part Four — The Developer Profile Card: Complete Design

### Design Brief

The Developer Profile Card is the most visible artifact AXAR produces. It is shared on social media, embedded in GitHub profiles, shown in engineering portfolios. It must be:

- Instantly readable — the most important information in 2 seconds
- Visually distinctive — unlike any other developer card that exists
- Data-honest — every number is real, derived from actual machine analysis
- Terminal-native — beautiful in its original terminal context, not a web screenshot

### The Card — Level 1 (Full Terminal Width, Interactive)

This is the version shown inside AXAR on the Developer Identity screen. It uses the full terminal width (typically 120–200 characters) and all visual capabilities.

```
 ╭─────────────────────────────────────────────────────────────────────────────────────╮
 │                                                                                     │
 │   ◈  A X A R   ·   developer identity                             March 2024       │
 │                                                                                     │
 ╰─────────────────────────────────────────────────────────────────────────────────────╯
```

_(Above: The header uses a full-width gradient border from Electric Cyan to Deep Blue. The AXAR mark is rendered in solid Electric Cyan. "A X A R" uses per-character color along the brand gradient. The date appears in Text Dim on the right.)_

---

**ZONE A — Identity Panel (left column, ~35 chars wide)**

```
  ╭────────────────────────────────╮
  │                                │
  │          Akshar Miyani         │
  │    full-stack product engineer │
  │                                │
  │    ◈  4 years, 2 months        │
  │    ◆  94 projects              │
  │    ▸  847,000 lines written    │
  │    ●  12 active today          │
  │                                │
  │  ┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄  │
  │                                │
  │    peaks at 6pm                │
  │    best day: Tuesday           │
  │    ~1,847 hours invested       │
  │                                │
  ╰────────────────────────────────╯
```

The name renders in bold + Text Primary. The archetype in Text Secondary italic. Each stat line uses a distinct icon in Electric Cyan followed by the value in Text Primary, label in Text Secondary. The separator is a dashed line in Text Dim.

---

**ZONE B — Language Identity Ring (center, ~40 chars wide)**

The language ring is the visual centerpiece. It is built from Braille and quarter-block characters to approximate a donut chart with arc segments for each language.

Each arc segment:

- Colored in the language's identity color (TypeScript = #3178C6, Python = #4B8BBE, Rust = #CE422B)
- Length proportional to usage percentage
- Labeled with language name at the segment midpoint
- A percentage that appears at the outer edge of the arc

The center of the ring shows:

```
    ◈ AXAR
  primary dev
TypeScript
```

In Text Primary on Card Surface background.

Because this is rendered using Braille patterns at 2×4 sub-cell resolution, the arcs appear genuinely curved, not jagged block shapes.

---

**ZONE C — Metrics Grid (right column, ~40 chars wide)**

Six metric cards in a 2×3 grid. Each card uses the Raised Surface background (#1A2040) to appear elevated. Inside each card:

```
  ╭──────────────╮  ╭──────────────╮
  │ ◈            │  │ ◆            │
  │     71       │  │     84       │
  │ code quality │  │  this week   │
  ╰──────────────╯  ╰──────────────╯
```

The large number uses Display typography in the card's accent color. The icon and label use Text Dim. The six metrics: code quality average, projects this week, career hours, dependency debt (GB), languages fluent in, and the streak (days consecutive with code changes).

Each metric card has a color that reflects its status: code quality 71 = amber gradient border (needs improvement). Streak 12 days = emerald gradient border (healthy). Dependency debt 623 GB = rose gradient border (action needed).

---

**ZONE D — Timeline Spark (full width, ~12 chars tall)**

A Braille-based area chart spanning the full card width showing 24 months of activity. The x-axis is months. The y-axis is commits + file changes combined. Peaks are colored Electric Cyan. The baseline gradient is from Deep Navy to Card Surface. Active periods glow brighter. Dead periods appear in Text Dim.

Significant events are marked with labeled arrows:

- "TypeScript migration" at the inflection point where TypeScript usage surpassed JavaScript
- "Started my-startup" at the last major activity spike
- "Learning Rust" at the small but growing recent activity

---

**ZONE E — Strengths and Gaps Panel (bottom row)**

Two panels side by side. Left: "strongest skills" as horizontal bars with Language Identity Colors and percentage fills. Right: "technical gaps" as a list with dim dots where filled dots would indicate mastery — showing absence visually as unfilled space.

The gaps visualization is psychologically interesting: instead of showing what you have, it shows a full grid of skills with most cells empty — creating the visual impression of "you have a lot of room to grow" rather than just listing missing items.

---

**ZONE F — Signature Row (bottom)**

```
  ◈ generated by axar  ·  akshar miyani  ·  axar.dev  ·  March 20, 2024
```

Text Dim across the full width. Electric Cyan for the mark. This row also contains a miniature Braille-rendered QR code linking to axar.dev — approximately 20×20 characters of Braille that encodes the URL.

---

### The Card — Level 2 (Export Card, Fixed 80×32 Characters)

This is the card exported as a standalone visual for sharing. It is 80 characters wide and 32 lines tall — a fixed format that looks identical for every AXAR user while personalizing every data point.

The Level 2 card preserves all five zones but in a compact layout optimized for screenshot sharing. The gradient border is the full frame. Language ring is smaller but still uses Braille arcs. Metric cards become a single row of 6 compact numbers.

The key innovation: this card exports in three formats simultaneously:

- Raw terminal text with full ANSI escape codes (for terminals that understand them)
- A rendered PNG via the terminal's Sixel/Kitty protocol (actual pixel image captured from the ANSI render)
- A Markdown-embeddable version (the PNG) for GitHub profiles

### The Card — Level 3 (Minimal, 60×16 Characters)

For environments with limited capabilities or when embedding in other terminal output. No Braille charts. No gradient borders. Clean, precise, text-based layout with strategic color use only.

Even at this level, the card feels intentional: the Electric Cyan for the mark, the language identity colors in the bars, the amber for the quality score. Constraint becomes character.

---

## Part Five — Terminal Capability Detection System

### How AXAR Knows What to Render

On first launch, AXAR runs a 200-millisecond capability probe before displaying anything:

**True color detection:** Write a specific ANSI true-color sequence and check the response. Alternatively, check `$COLORTERM` environment variable for `truecolor` or `24bit`. Also check `$TERM_PROGRAM` for known true-color terminals (iTerm2, WezTerm, Kitty, etc.).

**Sixel support:** Write a Sixel detection sequence (device attributes request) and parse the response for Sixel capability flag. Sixel allows actual pixel images embedded in terminal output.

**Kitty graphics protocol:** Check `$TERM` for `xterm-kitty` and issue a capability query. Kitty protocol allows arbitrary PNG/JPEG images placed at arbitrary positions in the terminal.

**Unicode rendering quality:** Write several test characters — Braille patterns, quarter-blocks, combining characters — and use the terminal's response to measure reported cursor positions. If cursor positions indicate correct character widths, Braille rendering is reliable. If not, AXAR uses a simpler block approach.

**Terminal dimensions:** `TIOCGWINSZ` ioctl gives both character dimensions and pixel dimensions. The pixel dimensions divided by character dimensions gives the exact pixel size of each character cell — used for calculating precise Braille dot positions and Sixel image scaling.

### The Four Rendering Modes

**Mode 4 — AXAR Signature (WezTerm, Kitty, Ghostty with Kitty protocol):**
Full capability. Actual PNG images for the developer avatar placeholder. Pixel-perfect Sixel charts where characters can't achieve the required resolution. Per-character gradient text. Full Braille ring charts. 24-bit color throughout. This is the canonical design — the "hero" version.

**Mode 3 — AXAR Full (iTerm2, most modern terminals with true color):**
No Sixel/Kitty images but all color and Unicode features. Full Braille ring charts. Gradient text via per-character ANSI. True-color gradient borders. All metric cards. This is the version most AXAR users will see.

**Mode 2 — AXAR Refined (256-color terminals, modern but not true-color):**
Stepped gradients using 256-color approximation. No Braille ring charts — replaced with horizontal bars. Block-based progress bars at 8-level resolution. Two-tone color pairs for depth. All data still present, visual quality reduced.

**Mode 1 — AXAR Essential (16-color, SSH to older servers):**
Two foreground colors: default and bright. One emphasis color. Clean text layout with visual hierarchy through indentation and spacing rather than color. All data present, minimal visual styling. Feels intentional, not broken.

### Rendering Mode Display

AXAR shows a small indicator at the bottom of every screen:

- Mode 4: `◈ axar  ·  signature mode  ·  full visual`
- Mode 3: `◈ axar  ·  full mode  ·  true color`
- Mode 2: `◈ axar  ·  refined mode  ·  256 color`
- Mode 1: `◈ axar  ·  essential mode  ·  16 color`

This turns a technical limitation into a transparent design feature.

---

## Part Six — The AXAR Universal Visual Language

These principles apply to every screen in AXAR, not just the Developer Card.

### Spatial Rhythm

Every panel has internal padding of 2 characters horizontal and 1 character vertical. Section separators are single-character horizontal rules using the ─ character in Text Dim. Vertical separation between major zones uses 1 empty line. These are not aesthetic choices — they are a system. Consistent rhythm means the eye can predict where content lives.

### Interactive States

**Default:** Border in #2A3560. Background in Card Surface.
**Hover (cursor over):** Border brightens to #3D52A0. Subtle background brightens to Raised Surface.
**Focus (keyboard selected):** Border becomes Electric Cyan (#00D4FF) gradient. A focus indicator (▸) appears before the item label.
**Active (being pressed/activated):** Brief brightness flash for 80ms — the entire element brightens then returns to Focus state. This 80ms flash is the only animation AXAR uses for interaction feedback. It feels responsive without being distracting.
**Disabled:** Everything in Text Dim. No border color. Not interactive.

### Loading States

When data for a panel is being fetched from the engine, AXAR does not show a spinner or empty space. It shows a subtle Braille dot pattern that slowly "fills" from left to right at a rate proportional to estimated completion. This communicates both "loading" and "how much longer" without a percentage number.

When data arrives, the loading pattern dissolves into the actual content with a brief (150ms) brightness pulse — the content appears to "light up" as it lands.

### Navigation Indicators

The current screen path is always visible in the header:

```
  ◈ axar  ›  identity  ›  developer card
```

Each element separated by ›. The current location is in Text Primary. Parent levels are in Text Secondary. The whole path dims to Text Dim during background operations to avoid visual competition with loading indicators.

Available key actions appear in the footer:

```
  [E] export  [S] share  [X] card format  [←] back  [?] help
```

Keys use Amber. Labels use Text Secondary. This footer is always consistent — same format, same position, same colors. It becomes invisible when not needed and obvious when it is.

### The AXAR Animation System

AXAR uses animation sparingly and purposefully. The complete animation vocabulary:

**Brightness pulse (80ms):** Used for interaction confirmation. Element brightens and returns.

**Loading dissolve (150ms):** Used when data arrives. Loading pattern dissolves into content.

**State transition (200ms):** Used when navigating between screens. Previous screen dims to 50% brightness over 100ms, new screen brightens from 0% over 100ms. Not a slide. Not a fade in/out. A measured exchange of attention.

**Progress increment (continuous):** Progress bars and Braille charts update every 100ms. The change per update is small enough that the visual change appears smooth at the refresh rate.

**Spinner for async waits (continuous):** A single Unicode character that cycles through a 4-frame rotation: ◐ ◓ ◑ ◒. This is the only spinner in the entire application. It appears only when a specific user-triggered action is waiting for a result.

No other animations. No parallax. No slide-ins. No floating elements. Every animation has a specific communicative purpose — not visual interest for its own sake.

---

## Part Seven — The Developer Card Export System

### Export Formats

When the user presses `[E]` on the Developer Card screen, AXAR presents export options:

**Terminal ANSI (`.ans`):** The raw escape-code-bearing text that, when printed in a true-color terminal, renders the complete visual card. Can be shared with `cat card.ans` for other terminal users.

**PNG Image:** For terminals with Sixel or Kitty protocol support, AXAR renders the card to an actual PNG by capturing the terminal rendering. For terminals without this capability, AXAR renders the card using a bundled pixel-font renderer (the Zig layer contains a minimal bitmap font) and produces a PNG directly from pixel data. Dimensions: 1200×630 pixels (standard social media card ratio). The PNG retains the exact visual appearance with the terminal font rendered at 2× for Retina/HiDPI displays.

**SVG Vector:** The same content rendered as scalable SVG. Text elements use the exact monospace measurements. Gradient elements use SVG linearGradient. The result scales to any size without quality loss — suitable for printing, large displays, or high-resolution portfolio contexts.

**GitHub-Ready Markdown:** A Markdown snippet that embeds the PNG via a URL stored on AXAR's CDN (with user consent) or as a base64-encoded inline image. Can be pasted directly into a GitHub profile README.

**JSON Data:** The raw developer statistics as a structured JSON file for developers who want to consume AXAR data in their own tools.

### The PNG Render Pipeline

When AXAR generates the PNG version of the Developer Card:

The Zig layer contains a minimal bitmap font engine using a 6×12 pixel bitmap font (sourced from a public domain terminal font). This font is embedded in the AXAR binary — no external font files required. The renderer maps each terminal cell to a 12×24 pixel region in the output PNG (2× scale), colors it from the ANSI escape codes, and renders the character glyph at the appropriate position.

The gradient backgrounds that are simulated by per-character terminal coloring become actual gradients in the PNG — the renderer detects sequences of interpolated colors and replaces them with proper linear gradients in the output, which look smoother than the per-character terminal approximation.

The result: a PNG that looks exactly like the terminal card, but rendered at pixel precision with smooth gradients. The developer's identity card is professional enough to appear in a portfolio, on a resume, or as a social media header.

---

## Part Eight — Implementation: The Hybrid Rendering Framework

### Why "Hybrid"

No single TUI framework gives AXAR everything it needs:

**ratatui** is the best TUI framework for layout, diffing, widget composition, and cross-terminal compatibility. It handles the hard problems of terminal management.

**But ratatui** does not natively support: per-character gradient rendering, Braille chart composition, Sixel/Kitty image output, the sub-character precision AXAR needs for its visual language.

**Crossterm** gives raw ANSI terminal access needed for capability detection and for the few rendering operations that bypass ratatui's abstraction.

**The Zig render layer** provides: the bitmap font engine for PNG export, the Braille chart compositor, and the platform-specific terminal capability detection that goes deeper than Rust crates allow.

### The Three-Layer Rendering Stack

**Layer 1 — Layout (ratatui):**
All layout decisions — where panels are positioned, how the screen is divided, which widget occupies which area — are made by ratatui's layout engine. ratatui handles terminal resize, area calculation, and the fundamental frame buffer management.

**Layer 2 — Composition (Rust custom widgets):**
AXAR's custom widget library sits on top of ratatui. Each AXAR component — the gradient border, the Braille ring chart, the metric card, the timeline sparkline — is implemented as a ratatui-compatible widget that produces `Cell` sequences using full true-color ANSI. These widgets know nothing about layout; they just render into the area they are given.

**Layer 3 — Enhancement (Zig + terminal protocol):**
For capabilities that cannot go through ratatui's character-cell model — Sixel images, Kitty protocol graphics — the Zig layer injects raw terminal sequences at the appropriate cursor positions after ratatui has rendered its frame. The Zig layer also handles PNG export, SVG export, and the bitmap font rendering for image generation.

### The Custom Widget Catalog

The following components are built specifically for AXAR and do not exist in ratatui's standard library:

**GradientBorder** — renders any rectangular area with a border that transitions through colors along its perimeter.

**BrailleRingChart** — renders a partial-circle arc using Braille patterns, with configurable arc length, color, start angle, and label.

**GradientProgressBar** — renders a progress bar using the 8-level Unicode block system with a gradient fill color that encodes both value and quality.

**SparklineChart** — renders a Braille-based area chart for trend data, with color encoding above/below threshold.

**MetricCard** — renders an elevated card surface with an icon, large value, label, and a colored border whose gradient indicates status.

**HeatmapGrid** — renders a 2D grid using Braille dot density to encode intensity values, with individual cell coloring.

**GradientText** — renders a string with per-character color interpolation across a specified gradient.

**CapabilityIndicator** — renders the current mode indicator (Signature/Full/Refined/Essential) in the footer.

---

## Part Nine — Reference: The Full AXAR Screen Design System

These principles apply universally across every AXAR screen, not just the Developer Card.

### Screen Structure — Always Consistent

Every AXAR screen follows the same structural template:

```
Line 1:    ◈ axar  ›  [parent]  ›  [current]          [status indicator]
Line 2:    ─────────────────────────────────────────────────────────────
Lines 3-N: [content area — varies per screen]
Line N-1:  ─────────────────────────────────────────────────────────────
Line N:    [key bindings]                     [mode indicator]
```

The header and footer are always present. The content area between them is the only thing that changes. This consistency means users never have to search for navigation — it is always in the same place.

### Color Usage Rules — Enforced Across All Screens

Never use Electric Cyan for body text. Never use Rose for anything that is not a genuine error or critical risk. Never use Emerald for anything that is not genuinely healthy or successful. The semantic colors carry meaning and that meaning must be consistent everywhere.

Background colors are never lighter than Card Surface (#111526) for content areas. Lighter backgrounds are reserved for explicitly elevated interactive elements. This maintains the three-layer depth system.

Text never uses Electric Cyan for long-form content — only for marks, metrics, and emphasis on single words or numbers. Long strings of cyan text violate the hierarchy.

### The AXAR Design Consistency Principle

The most important thing about AXAR's visual design is not any individual screen. It is that when a developer spends 30 minutes using AXAR, they have internalized the design system completely. They know what every color means. They know where to look for every type of information. They know what every border style signifies. They can navigate any screen without reading instructions.

That internalization — the invisible comfort of a well-designed system — is the goal. Not visual novelty for its own sake. Not beautiful screenshots. But a tool that respects the developer's intelligence and rewards their attention with clarity.

---

_Document Version: 1.0 — Final_
_Author: Aksharbhai Miyani_
_Project: AXAR — the character of your code. the character of you._

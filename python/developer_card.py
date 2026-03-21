"""
AXAR Python Developer Card Generator — Build and style developer profile cards
From Developercard_&_Visualdesign.md: "Developer identity through code DNA"
the character of your code. the character of you.
"""

import hashlib
import json
import math
import os
import re
from collections import Counter, defaultdict
from dataclasses import dataclass, field
from datetime import datetime, timedelta
from pathlib import Path
from typing import Any, Optional


# ============================================================================
# Developer DNA Profile
# ============================================================================

@dataclass
class LanguageProfile:
    """A developer's relationship with a language."""
    name: str
    files: int = 0
    lines: int = 0
    percentage: float = 0.0
    first_used: Optional[str] = None
    last_used: Optional[str] = None
    proficiency: str = "beginner"  # beginner, intermediate, advanced, expert
    frameworks: list[str] = field(default_factory=list)
    color_hex: str = "#808080"


@dataclass
class DeveloperProfile:
    """Complete developer profile for card generation."""
    name: str
    title: str = "Software Engineer"
    bio: str = ""
    total_projects: int = 0
    total_lines: int = 0
    total_files: int = 0
    total_commits: int = 0
    active_streak_days: int = 0
    longest_streak_days: int = 0
    languages: list[LanguageProfile] = field(default_factory=list)
    top_frameworks: list[str] = field(default_factory=list)
    specializations: list[str] = field(default_factory=list)
    coding_hours_per_week: float = 0.0
    most_productive_hour: int = 14
    most_productive_day: str = "Wednesday"
    diversity_score: float = 0.0
    consistency_score: float = 0.0
    quality_score: float = 0.0
    overall_score: float = 0.0
    fingerprint: str = ""
    avatar_seed: str = ""
    generated_at: str = ""


# ============================================================================
# Language Colors (matching Rust theme)
# ============================================================================

LANGUAGE_COLORS: dict[str, str] = {
    "Rust": "#CE422B",
    "Python": "#4B8BBE",
    "JavaScript": "#F7DF1E",
    "TypeScript": "#3178C6",
    "Go": "#00ADD8",
    "Java": "#E76F00",
    "Ruby": "#CC342D",
    "PHP": "#8892BF",
    "Swift": "#FA7343",
    "Kotlin": "#7F52FF",
    "Zig": "#F7A41D",
    "Lua": "#000080",
    "C": "#555555",
    "C++": "#00599C",
    "C#": "#68217A",
    "Dart": "#54C5F8",
    "SQL": "#E38C00",
    "Shell": "#4EAA25",
    "Elixir": "#6E4A7E",
    "Haskell": "#5D4F85",
    "Scala": "#DC322F",
    "R": "#276DC3",
    "Julia": "#9558B2",
    "OCaml": "#EC6813",
    "Perl": "#0073A1",
    "Assembly": "#6E4C13",
}


# ============================================================================
# Proficiency Calculator
# ============================================================================

class ProficiencyCalculator:
    """Calculate developer proficiency in a language."""

    THRESHOLDS = {
        "beginner": 0,
        "intermediate": 1000,     # 1K+ lines
        "advanced": 10_000,       # 10K+ lines
        "expert": 50_000,         # 50K+ lines
        "master": 100_000,        # 100K+ lines
    }

    @staticmethod
    def calculate(lines: int, files: int, months_experience: int) -> str:
        score = 0.0
        # Lines contribution (40%)
        for level, threshold in sorted(
            ProficiencyCalculator.THRESHOLDS.items(),
            key=lambda x: x[1], reverse=True
        ):
            if lines >= threshold:
                score += 0.4 * (ProficiencyCalculator._level_score(level))
                break

        # Files contribution (30%)
        file_score = min(files / 100.0, 1.0)
        score += 0.3 * file_score

        # Experience contribution (30%)
        exp_score = min(months_experience / 24.0, 1.0)
        score += 0.3 * exp_score

        if score >= 0.8:
            return "expert"
        elif score >= 0.6:
            return "advanced"
        elif score >= 0.3:
            return "intermediate"
        return "beginner"

    @staticmethod
    def _level_score(level: str) -> float:
        return {
            "master": 1.0,
            "expert": 0.8,
            "advanced": 0.6,
            "intermediate": 0.4,
            "beginner": 0.2,
        }.get(level, 0.0)


# ============================================================================
# Card Renderer — SVG Card Generation
# ============================================================================

class CardRenderer:
    """Generates SVG developer cards."""

    CARD_WIDTH = 600
    CARD_HEIGHT = 400
    PADDING = 24
    BRAND_PRIMARY = "#00FFA3"
    BRAND_SECONDARY = "#00C8FF"
    BG_PRIMARY = "#0D1117"
    BG_SECONDARY = "#161B22"
    TEXT_PRIMARY = "#E6EDF3"
    TEXT_SECONDARY = "#7D8590"
    BORDER_RADIUS = 16

    def render_svg(self, profile: DeveloperProfile) -> str:
        """Generate a complete SVG developer card."""
        return f'''<?xml version="1.0" encoding="UTF-8"?>
<svg xmlns="http://www.w3.org/2000/svg" width="{self.CARD_WIDTH}" height="{self.CARD_HEIGHT}"
     viewBox="0 0 {self.CARD_WIDTH} {self.CARD_HEIGHT}">
  <defs>
    <linearGradient id="bg-gradient" x1="0%" y1="0%" x2="100%" y2="100%">
      <stop offset="0%" style="stop-color:{self.BG_PRIMARY};stop-opacity:1" />
      <stop offset="100%" style="stop-color:{self.BG_SECONDARY};stop-opacity:1" />
    </linearGradient>
    <linearGradient id="brand-gradient" x1="0%" y1="0%" x2="100%" y2="0%">
      <stop offset="0%" style="stop-color:{self.BRAND_PRIMARY};stop-opacity:1" />
      <stop offset="100%" style="stop-color:{self.BRAND_SECONDARY};stop-opacity:1" />
    </linearGradient>
    <filter id="glow">
      <feGaussianBlur stdDeviation="4" result="coloredBlur"/>
      <feMerge>
        <feMergeNode in="coloredBlur"/>
        <feMergeNode in="SourceGraphic"/>
      </feMerge>
    </filter>
  </defs>

  <!-- Background -->
  <rect width="{self.CARD_WIDTH}" height="{self.CARD_HEIGHT}" rx="{self.BORDER_RADIUS}"
        fill="url(#bg-gradient)" stroke="{self.BRAND_PRIMARY}" stroke-width="1" stroke-opacity="0.3"/>

  <!-- Brand accent line -->
  <rect x="{self.PADDING}" y="{self.PADDING}" width="3" height="32" rx="2"
        fill="url(#brand-gradient)" filter="url(#glow)"/>

  <!-- Name and title -->
  <text x="{self.PADDING + 14}" y="{self.PADDING + 18}"
        font-family="Inter, -apple-system, sans-serif" font-size="20" font-weight="700"
        fill="{self.TEXT_PRIMARY}">{self._escape(profile.name)}</text>
  <text x="{self.PADDING + 14}" y="{self.PADDING + 36}"
        font-family="Inter, -apple-system, sans-serif" font-size="12"
        fill="{self.TEXT_SECONDARY}">{self._escape(profile.title)}</text>

  <!-- Stats row -->
  {self._render_stats(profile)}

  <!-- Language bars -->
  {self._render_language_bars(profile)}

  <!-- Score ring -->
  {self._render_score_ring(profile)}

  <!-- Footer -->
  <text x="{self.PADDING}" y="{self.CARD_HEIGHT - 12}"
        font-family="Inter, -apple-system, sans-serif" font-size="9"
        fill="{self.TEXT_SECONDARY}" opacity="0.5">
    axar · the character of your code</text>
  <text x="{self.CARD_WIDTH - self.PADDING}" y="{self.CARD_HEIGHT - 12}"
        font-family="Inter, -apple-system, sans-serif" font-size="9"
        fill="{self.TEXT_SECONDARY}" opacity="0.5" text-anchor="end">
    {profile.generated_at}</text>
</svg>'''

    def _render_stats(self, profile: DeveloperProfile) -> str:
        y = self.PADDING + 70
        stats = [
            ("Projects", _format_number(profile.total_projects)),
            ("Lines", _format_number(profile.total_lines)),
            ("Files", _format_number(profile.total_files)),
            ("Streak", f"{profile.active_streak_days}d"),
        ]

        parts = []
        col_width = (self.CARD_WIDTH - 2 * self.PADDING) // len(stats)
        for i, (label, value) in enumerate(stats):
            x = self.PADDING + i * col_width
            parts.append(f'''
  <text x="{x + col_width // 2}" y="{y}"
        font-family="Inter, sans-serif" font-size="18" font-weight="700"
        fill="{self.BRAND_PRIMARY}" text-anchor="middle">{value}</text>
  <text x="{x + col_width // 2}" y="{y + 16}"
        font-family="Inter, sans-serif" font-size="10"
        fill="{self.TEXT_SECONDARY}" text-anchor="middle">{label}</text>''')

        return "\n".join(parts)

    def _render_language_bars(self, profile: DeveloperProfile) -> str:
        y_start = self.PADDING + 120
        bar_width = self.CARD_WIDTH - 2 * self.PADDING - 140  # Room for score ring
        parts = []

        # Only show top 6 languages
        langs = sorted(profile.languages, key=lambda l: l.lines, reverse=True)[:6]
        total = sum(l.lines for l in langs) or 1

        for i, lang in enumerate(langs):
            y = y_start + i * 32
            pct = lang.lines / total
            fill_width = max(1, int(pct * bar_width))
            color = LANGUAGE_COLORS.get(lang.name, "#808080")

            parts.append(f'''
  <text x="{self.PADDING}" y="{y + 4}"
        font-family="Inter, sans-serif" font-size="11" font-weight="500"
        fill="{self.TEXT_PRIMARY}">{self._escape(lang.name)}</text>
  <text x="{self.PADDING}" y="{y + 18}"
        font-family="Inter, sans-serif" font-size="9"
        fill="{self.TEXT_SECONDARY}">{_format_number(lang.lines)} lines · {lang.proficiency}</text>
  <rect x="{self.PADDING + 100}" y="{y}" width="{bar_width}" height="10" rx="5"
        fill="{self.BG_SECONDARY}"/>
  <rect x="{self.PADDING + 100}" y="{y}" width="{fill_width}" height="10" rx="5"
        fill="{color}"/>
  <text x="{self.PADDING + 105 + fill_width}" y="{y + 8}"
        font-family="Inter, sans-serif" font-size="9"
        fill="{self.TEXT_SECONDARY}">{pct * 100:.0f}%</text>''')

        return "\n".join(parts)

    def _render_score_ring(self, profile: DeveloperProfile) -> str:
        cx = self.CARD_WIDTH - self.PADDING - 50
        cy = self.PADDING + 200
        r = 40
        circumference = 2 * math.pi * r
        dash = (profile.overall_score / 100.0) * circumference

        return f'''
  <circle cx="{cx}" cy="{cy}" r="{r}" fill="none"
          stroke="{self.BG_SECONDARY}" stroke-width="6"/>
  <circle cx="{cx}" cy="{cy}" r="{r}" fill="none"
          stroke="url(#brand-gradient)" stroke-width="6"
          stroke-dasharray="{dash:.1f} {circumference:.1f}"
          stroke-linecap="round"
          transform="rotate(-90 {cx} {cy})"/>
  <text x="{cx}" y="{cy + 5}"
        font-family="Inter, sans-serif" font-size="22" font-weight="700"
        fill="{self.BRAND_PRIMARY}" text-anchor="middle">{profile.overall_score:.0f}</text>
  <text x="{cx}" y="{cy + 20}"
        font-family="Inter, sans-serif" font-size="9"
        fill="{self.TEXT_SECONDARY}" text-anchor="middle">SCORE</text>'''

    def _escape(self, text: str) -> str:
        return text.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


# ============================================================================
# Profile Builder
# ============================================================================

class ProfileBuilder:
    """Build a developer profile from scan data."""

    def __init__(self) -> None:
        self.proficiency_calc = ProficiencyCalculator()

    def build(
        self,
        name: str,
        projects: list[dict],
        activity: list[dict] | None = None,
    ) -> DeveloperProfile:
        """Build a complete profile from project data."""
        profile = DeveloperProfile(
            name=name,
            generated_at=datetime.now().strftime("%Y-%m-%d %H:%M"),
        )

        # Aggregate language stats
        lang_data: dict[str, dict] = defaultdict(lambda: {
            "files": 0, "lines": 0, "frameworks": set(),
        })

        for proj in projects:
            profile.total_projects += 1
            profile.total_files += proj.get("total_files", 0)
            profile.total_lines += proj.get("total_lines", 0)

            lang = proj.get("language", "Unknown")
            lang_data[lang]["files"] += proj.get("total_files", 0)
            lang_data[lang]["lines"] += proj.get("total_lines", 0)
            if proj.get("framework"):
                lang_data[lang]["frameworks"].add(proj["framework"])

        total_lines = max(sum(d["lines"] for d in lang_data.values()), 1)

        # Build language profiles
        for lang_name, data in lang_data.items():
            lp = LanguageProfile(
                name=lang_name,
                files=data["files"],
                lines=data["lines"],
                percentage=round(data["lines"] / total_lines * 100, 1),
                proficiency=ProficiencyCalculator.calculate(
                    data["lines"], data["files"], 12,
                ),
                frameworks=sorted(data["frameworks"]),
                color_hex=LANGUAGE_COLORS.get(lang_name, "#808080"),
            )
            profile.languages.append(lp)

        profile.languages.sort(key=lambda l: l.lines, reverse=True)

        # Compute scores
        profile.diversity_score = self._compute_diversity(profile.languages)
        profile.consistency_score = self._compute_consistency(activity or [])
        profile.quality_score = self._compute_quality(projects)
        profile.overall_score = round(
            profile.diversity_score * 0.25 +
            profile.consistency_score * 0.35 +
            profile.quality_score * 0.40,
            1,
        )

        # Determine specializations
        profile.specializations = self._determine_specializations(profile.languages)

        # Generate title
        profile.title = self._generate_title(profile)

        # Compute fingerprint
        fp_data = f"{name}:{total_lines}:{len(profile.languages)}"
        profile.fingerprint = hashlib.sha256(fp_data.encode()).hexdigest()[:16]
        profile.avatar_seed = profile.fingerprint[:8]

        # Collect frameworks
        all_fw = set()
        for lang in profile.languages:
            all_fw.update(lang.frameworks)
        profile.top_frameworks = sorted(all_fw)[:10]

        return profile

    def _compute_diversity(self, languages: list[LanguageProfile]) -> float:
        """Shannon diversity index normalized to 0-100."""
        if len(languages) <= 1:
            return 10.0
        total = sum(l.lines for l in languages) or 1
        entropy = 0.0
        for lang in languages:
            p = lang.lines / total
            if p > 0:
                entropy -= p * math.log2(p)
        max_entropy = math.log2(len(languages))
        if max_entropy == 0:
            return 10.0
        return round(min((entropy / max_entropy) * 100, 100), 1)

    def _compute_consistency(self, activity: list[dict]) -> float:
        """Score based on coding consistency."""
        if not activity:
            return 50.0
        # Simple heuristic: more days = more consistent
        unique_days = len(set(a.get("date") for a in activity))
        return round(min(unique_days / 30.0 * 100, 100), 1)

    def _compute_quality(self, projects: list[dict]) -> float:
        """Score based on project quality indicators."""
        if not projects:
            return 0.0
        total_score = 0
        for p in projects:
            score = 50
            if p.get("has_git"):
                score += 15
            if p.get("has_readme"):
                score += 10
            if p.get("has_tests"):
                score += 10
            if p.get("has_ci"):
                score += 10
            if p.get("has_license"):
                score += 5
            total_score += min(score, 100)
        return round(total_score / len(projects), 1)

    def _determine_specializations(self, languages: list[LanguageProfile]) -> list[str]:
        specs = []
        for lang in languages[:3]:
            if lang.proficiency in ("advanced", "expert"):
                specs.append(f"{lang.name} Developer")
        if not specs and languages:
            specs.append(f"{languages[0].name} Developer")
        return specs

    def _generate_title(self, profile: DeveloperProfile) -> str:
        if profile.overall_score >= 90:
            return "Principal Software Architect"
        elif profile.overall_score >= 75:
            return "Senior Software Engineer"
        elif profile.overall_score >= 50:
            return "Software Engineer"
        elif profile.overall_score >= 25:
            return "Junior Developer"
        return "Aspiring Developer"


# ============================================================================
# Card Export Formats
# ============================================================================

class CardExporter:
    """Export developer cards in multiple formats."""

    @staticmethod
    def to_json(profile: DeveloperProfile) -> str:
        """Export profile as JSON."""
        data = {
            "name": profile.name,
            "title": profile.title,
            "total_projects": profile.total_projects,
            "total_lines": profile.total_lines,
            "total_files": profile.total_files,
            "overall_score": profile.overall_score,
            "diversity_score": profile.diversity_score,
            "consistency_score": profile.consistency_score,
            "quality_score": profile.quality_score,
            "specializations": profile.specializations,
            "top_frameworks": profile.top_frameworks,
            "languages": [
                {
                    "name": l.name,
                    "lines": l.lines,
                    "files": l.files,
                    "percentage": l.percentage,
                    "proficiency": l.proficiency,
                    "color": l.color_hex,
                }
                for l in profile.languages
            ],
            "fingerprint": profile.fingerprint,
            "generated_at": profile.generated_at,
        }
        return json.dumps(data, indent=2)

    @staticmethod
    def to_markdown(profile: DeveloperProfile) -> str:
        """Export profile as Markdown."""
        lines = [
            f"# {profile.name}",
            f"**{profile.title}**",
            "",
            f"Score: **{profile.overall_score}** / 100",
            "",
            "## Stats",
            f"- Projects: {profile.total_projects}",
            f"- Total Lines: {_format_number(profile.total_lines)}",
            f"- Total Files: {_format_number(profile.total_files)}",
            "",
            "## Languages",
        ]

        for lang in profile.languages:
            bar_len = int(lang.percentage / 5)
            bar = "█" * bar_len + "░" * (20 - bar_len)
            lines.append(f"- **{lang.name}** {bar} {lang.percentage}% ({lang.proficiency})")

        if profile.specializations:
            lines.append("")
            lines.append("## Specializations")
            for spec in profile.specializations:
                lines.append(f"- {spec}")

        if profile.top_frameworks:
            lines.append("")
            lines.append("## Frameworks")
            lines.append(", ".join(profile.top_frameworks))

        lines.append("")
        lines.append(f"*Generated at {profile.generated_at} · axar*")
        return "\n".join(lines)

    @staticmethod
    def to_terminal(profile: DeveloperProfile) -> str:
        """Export profile as terminal-friendly text."""
        lines = [
            "╭────────────────────────────────────────╮",
            f"│  {profile.name:<36}  │",
            f"│  {profile.title:<36}  │",
            "├────────────────────────────────────────┤",
        ]

        # Stats
        stats = f"  {profile.total_projects} projects · {_format_number(profile.total_lines)} lines"
        lines.append(f"│{stats:<40}│")
        lines.append("├────────────────────────────────────────┤")

        # Languages
        for lang in profile.languages[:6]:
            pct = lang.percentage
            bar_width = int(pct / 5)
            bar = "█" * bar_width + "░" * (20 - bar_width)
            line = f"  {lang.name:<10} {bar} {pct:>5.1f}%"
            lines.append(f"│{line:<40}│")

        lines.append("├────────────────────────────────────────┤")
        score_line = f"  Overall Score: {profile.overall_score:.0f}/100"
        lines.append(f"│{score_line:<40}│")
        lines.append("╰────────────────────────────────────────╯")

        return "\n".join(lines)


# ============================================================================
# Utility functions
# ============================================================================

def _format_number(n: int) -> str:
    if n < 1000:
        return str(n)
    if n < 1_000_000:
        return f"{n / 1000:.1f}K"
    return f"{n / 1_000_000:.1f}M"


# ============================================================================
# Tests
# ============================================================================

def _run_tests():
    # Test ProficiencyCalculator
    assert ProficiencyCalculator.calculate(500, 10, 6) == "beginner"
    assert ProficiencyCalculator.calculate(5000, 50, 12) == "intermediate"
    assert ProficiencyCalculator.calculate(50000, 200, 36) == "expert"

    # Test ProfileBuilder
    builder = ProfileBuilder()
    projects = [
        {"language": "Python", "total_files": 50, "total_lines": 5000,
         "framework": "Django", "has_git": True, "has_readme": True,
         "has_tests": True, "has_ci": True, "has_license": True},
        {"language": "Rust", "total_files": 30, "total_lines": 3000,
         "framework": None, "has_git": True, "has_readme": True,
         "has_tests": True, "has_ci": False, "has_license": False},
        {"language": "Go", "total_files": 20, "total_lines": 2000,
         "framework": None, "has_git": True, "has_readme": False,
         "has_tests": False, "has_ci": False, "has_license": False},
    ]

    profile = builder.build("Test Developer", projects)
    assert profile.name == "Test Developer"
    assert profile.total_projects == 3
    assert profile.total_lines == 10000
    assert len(profile.languages) == 3
    assert profile.languages[0].name == "Python"
    assert profile.overall_score > 0
    assert profile.fingerprint != ""

    # Test CardRenderer
    renderer = CardRenderer()
    svg = renderer.render_svg(profile)
    assert "<?xml" in svg
    assert "Test Developer" in svg
    assert "axar" in svg.lower()

    # Test CardExporter
    json_output = CardExporter.to_json(profile)
    data = json.loads(json_output)
    assert data["name"] == "Test Developer"
    assert len(data["languages"]) == 3

    md = CardExporter.to_markdown(profile)
    assert "# Test Developer" in md
    assert "Python" in md

    term = CardExporter.to_terminal(profile)
    assert "Test Developer" in term
    assert "╭" in term

    # Test format_number
    assert _format_number(500) == "500"
    assert _format_number(1500) == "1.5K"
    assert _format_number(1_500_000) == "1.5M"

    # Test diversity score
    diversity = builder._compute_diversity(profile.languages)
    assert 0.0 <= diversity <= 100.0

    print("All Python developer card tests passed!")


if __name__ == "__main__":
    _run_tests()

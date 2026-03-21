"""
AXAR Python Report Generator — Comprehensive report production system
From PRD.md: "Report generation for scans, health, and analytics"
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
from enum import Enum
from pathlib import Path
from typing import Any, Optional


# ============================================================================
# Report Types
# ============================================================================

class ReportFormat(Enum):
    MARKDOWN = "markdown"
    JSON = "json"
    HTML = "html"
    CSV = "csv"
    TEXT = "text"
    SVG = "svg"


class ReportSection(Enum):
    SUMMARY = "summary"
    DETAILS = "details"
    METRICS = "metrics"
    CHART = "chart"
    TABLE = "table"
    ALERT = "alert"
    RECOMMENDATION = "recommendation"
    TIMELINE = "timeline"


# ============================================================================
# Chart Data Structures
# ============================================================================

@dataclass
class DataPoint:
    label: str
    value: float
    color: str = ""
    metadata: dict = field(default_factory=dict)


@dataclass
class ChartConfig:
    title: str
    chart_type: str  # bar, line, pie, sparkline, heatmap
    width: int = 60
    height: int = 20
    show_values: bool = True
    show_labels: bool = True
    color_scheme: str = "default"  # default, warm, cool, mono


@dataclass
class TableConfig:
    headers: list[str]
    alignment: list[str] = field(default_factory=list)  # left, right, center
    max_col_width: int = 30
    show_borders: bool = True
    alternating_colors: bool = True


# ============================================================================
# Report Builder
# ============================================================================

@dataclass
class ReportBlock:
    section: ReportSection
    title: str
    content: Any
    order: int = 0
    visible: bool = True


class ReportBuilder:
    """Builds comprehensive, formatted reports."""

    BRAND_COLORS = {
        "primary": "#58A6FF",
        "success": "#3FB950",
        "warning": "#D29922",
        "error": "#F85149",
        "critical": "#DA3633",
        "neutral": "#7D8590",
        "accent": "#BC8CFF",
    }

    def __init__(self, title: str, subtitle: str = ""):
        self.title = title
        self.subtitle = subtitle
        self.blocks: list[ReportBlock] = []
        self.metadata: dict = {
            "generated_at": datetime.now().isoformat(),
            "generator": "AXAR Report Engine v1.0",
        }
        self._order_counter = 0

    def add_summary(self, title: str, items: dict[str, Any]) -> "ReportBuilder":
        self._order_counter += 1
        self.blocks.append(ReportBlock(
            section=ReportSection.SUMMARY,
            title=title,
            content=items,
            order=self._order_counter,
        ))
        return self

    def add_table(self, title: str, headers: list[str], rows: list[list[Any]],
                  alignment: list[str] | None = None) -> "ReportBuilder":
        self._order_counter += 1
        self.blocks.append(ReportBlock(
            section=ReportSection.TABLE,
            title=title,
            content={"headers": headers, "rows": rows, "alignment": alignment or []},
            order=self._order_counter,
        ))
        return self

    def add_chart(self, title: str, data: list[DataPoint],
                  chart_type: str = "bar") -> "ReportBuilder":
        self._order_counter += 1
        self.blocks.append(ReportBlock(
            section=ReportSection.CHART,
            title=title,
            content={"data": data, "type": chart_type},
            order=self._order_counter,
        ))
        return self

    def add_alert(self, title: str, message: str, level: str = "info") -> "ReportBuilder":
        self._order_counter += 1
        self.blocks.append(ReportBlock(
            section=ReportSection.ALERT,
            title=title,
            content={"message": message, "level": level},
            order=self._order_counter,
        ))
        return self

    def add_metrics(self, title: str, metrics: dict[str, float]) -> "ReportBuilder":
        self._order_counter += 1
        self.blocks.append(ReportBlock(
            section=ReportSection.METRICS,
            title=title,
            content=metrics,
            order=self._order_counter,
        ))
        return self

    def add_recommendation(self, title: str, recommendations: list[dict]) -> "ReportBuilder":
        self._order_counter += 1
        self.blocks.append(ReportBlock(
            section=ReportSection.RECOMMENDATION,
            title=title,
            content=recommendations,
            order=self._order_counter,
        ))
        return self

    def add_timeline(self, title: str, events: list[dict]) -> "ReportBuilder":
        self._order_counter += 1
        self.blocks.append(ReportBlock(
            section=ReportSection.TIMELINE,
            title=title,
            content=events,
            order=self._order_counter,
        ))
        return self

    def add_details(self, title: str, text: str) -> "ReportBuilder":
        self._order_counter += 1
        self.blocks.append(ReportBlock(
            section=ReportSection.DETAILS,
            title=title,
            content=text,
            order=self._order_counter,
        ))
        return self

    # ========================================================================
    # Rendering
    # ========================================================================

    def render(self, fmt: ReportFormat = ReportFormat.MARKDOWN) -> str:
        sorted_blocks = sorted(self.blocks, key=lambda b: b.order)
        if fmt == ReportFormat.MARKDOWN:
            return self._render_markdown(sorted_blocks)
        elif fmt == ReportFormat.JSON:
            return self._render_json(sorted_blocks)
        elif fmt == ReportFormat.HTML:
            return self._render_html(sorted_blocks)
        elif fmt == ReportFormat.CSV:
            return self._render_csv(sorted_blocks)
        elif fmt == ReportFormat.TEXT:
            return self._render_text(sorted_blocks)
        else:
            return self._render_markdown(sorted_blocks)

    def _render_markdown(self, blocks: list[ReportBlock]) -> str:
        lines = []
        lines.append(f"# {self.title}")
        if self.subtitle:
            lines.append(f"*{self.subtitle}*")
        lines.append(f"\n> Generated: {self.metadata['generated_at']}")
        lines.append("")

        for block in blocks:
            if not block.visible:
                continue

            lines.append(f"## {block.title}")
            lines.append("")

            if block.section == ReportSection.SUMMARY:
                for key, value in block.content.items():
                    lines.append(f"- **{key}**: {value}")

            elif block.section == ReportSection.TABLE:
                headers = block.content["headers"]
                rows = block.content["rows"]
                lines.append("| " + " | ".join(str(h) for h in headers) + " |")
                lines.append("| " + " | ".join("---" for _ in headers) + " |")
                for row in rows:
                    lines.append("| " + " | ".join(str(c) for c in row) + " |")

            elif block.section == ReportSection.CHART:
                data = block.content["data"]
                chart_type = block.content["type"]
                if chart_type == "bar":
                    lines.extend(self._render_bar_chart(data))
                elif chart_type == "sparkline":
                    lines.extend(self._render_sparkline(data))

            elif block.section == ReportSection.ALERT:
                level = block.content["level"]
                msg = block.content["message"]
                emoji = {"info": "ℹ️", "warning": "⚠️", "error": "❌", "critical": "🔥"}.get(level, "💡")
                lines.append(f"> {emoji} **{level.upper()}**: {msg}")

            elif block.section == ReportSection.METRICS:
                for key, value in block.content.items():
                    if isinstance(value, float):
                        lines.append(f"- **{key}**: {value:.2f}")
                    else:
                        lines.append(f"- **{key}**: {value}")

            elif block.section == ReportSection.RECOMMENDATION:
                for i, rec in enumerate(block.content, 1):
                    priority = rec.get("priority", "medium")
                    msg = rec.get("message", "")
                    impact = rec.get("impact", "")
                    emoji = {"high": "🔴", "medium": "🟡", "low": "🟢"}.get(priority, "⚪")
                    lines.append(f"{i}. {emoji} **[{priority.upper()}]** {msg}")
                    if impact:
                        lines.append(f"   *Impact: {impact}*")

            elif block.section == ReportSection.TIMELINE:
                for event in block.content:
                    ts = event.get("timestamp", "")
                    desc = event.get("description", "")
                    status = event.get("status", "")
                    lines.append(f"- `{ts}` — {desc} ({status})")

            elif block.section == ReportSection.DETAILS:
                lines.append(block.content)

            lines.append("")

        return "\n".join(lines)

    def _render_bar_chart(self, data: list[DataPoint]) -> list[str]:
        if not data:
            return ["*No data available*"]

        max_val = max(d.value for d in data)
        max_label = max(len(d.label) for d in data)
        bar_width = 40
        lines = ["```"]

        for d in data:
            bar_len = int(d.value / max_val * bar_width) if max_val > 0 else 0
            bar = "█" * bar_len + "░" * (bar_width - bar_len)
            value_str = f"{d.value:>8.1f}" if isinstance(d.value, float) else f"{int(d.value):>8}"
            lines.append(f"  {d.label:<{max_label}} {bar} {value_str}")

        lines.append("```")
        return lines

    def _render_sparkline(self, data: list[DataPoint]) -> list[str]:
        blocks = " ▁▂▃▄▅▆▇█"
        values = [d.value for d in data]
        if not values:
            return ["*No data*"]

        min_v = min(values)
        max_v = max(values)
        rng = max_v - min_v if max_v != min_v else 1

        spark = ""
        for v in values:
            idx = int((v - min_v) / rng * (len(blocks) - 1))
            spark += blocks[idx]

        return [f"`{spark}` (min: {min_v:.1f}, max: {max_v:.1f})"]

    def _render_json(self, blocks: list[ReportBlock]) -> str:
        data = {
            "title": self.title,
            "subtitle": self.subtitle,
            "metadata": self.metadata,
            "sections": [],
        }
        for block in blocks:
            if not block.visible:
                continue
            section = {
                "type": block.section.value,
                "title": block.title,
            }
            if block.section == ReportSection.CHART:
                section["data"] = [
                    {"label": d.label, "value": d.value}
                    for d in block.content["data"]
                ]
                section["chart_type"] = block.content["type"]
            else:
                section["content"] = block.content
            data["sections"].append(section)
        return json.dumps(data, indent=2, default=str)

    def _render_html(self, blocks: list[ReportBlock]) -> str:
        lines = [
            "<!DOCTYPE html><html><head>",
            f"<title>{self.title}</title>",
            "<style>",
            "body{font-family:'Inter',sans-serif;max-width:900px;margin:0 auto;padding:20px;background:#0D1117;color:#C9D1D9}",
            "h1{color:#58A6FF;border-bottom:2px solid #21262D;padding-bottom:10px}",
            "h2{color:#BC8CFF;margin-top:30px}",
            "table{width:100%;border-collapse:collapse;margin:10px 0}",
            "th{background:#161B22;color:#58A6FF;padding:8px;text-align:left;border:1px solid #21262D}",
            "td{padding:8px;border:1px solid #21262D}",
            "tr:nth-child(even){background:#161B22}",
            ".alert{padding:12px;border-radius:6px;margin:10px 0}",
            ".alert-info{background:#0D2847;border-left:4px solid #58A6FF}",
            ".alert-warning{background:#3B2E00;border-left:4px solid #D29922}",
            ".alert-error{background:#3D1114;border-left:4px solid #F85149}",
            ".metric{display:inline-block;padding:10px 20px;margin:5px;background:#161B22;border-radius:8px;text-align:center}",
            ".metric-value{font-size:24px;font-weight:bold;color:#58A6FF}",
            ".metric-label{font-size:12px;color:#7D8590}",
            ".bar{background:#21262D;border-radius:4px;overflow:hidden;height:20px;margin:4px 0}",
            ".bar-fill{height:100%;background:linear-gradient(90deg,#58A6FF,#BC8CFF);border-radius:4px}",
            "</style></head><body>",
            f"<h1>{self.title}</h1>",
        ]
        if self.subtitle:
            lines.append(f"<p><em>{self.subtitle}</em></p>")

        for block in blocks:
            if not block.visible:
                continue
            lines.append(f"<h2>{block.title}</h2>")

            if block.section == ReportSection.TABLE:
                headers = block.content["headers"]
                rows = block.content["rows"]
                lines.append("<table>")
                lines.append("<tr>" + "".join(f"<th>{h}</th>" for h in headers) + "</tr>")
                for row in rows:
                    lines.append("<tr>" + "".join(f"<td>{c}</td>" for c in row) + "</tr>")
                lines.append("</table>")

            elif block.section == ReportSection.SUMMARY:
                lines.append("<ul>")
                for key, value in block.content.items():
                    lines.append(f"<li><strong>{key}:</strong> {value}</li>")
                lines.append("</ul>")

            elif block.section == ReportSection.METRICS:
                for key, value in block.content.items():
                    display = f"{value:.2f}" if isinstance(value, float) else str(value)
                    lines.append(f'<div class="metric"><div class="metric-value">{display}</div><div class="metric-label">{key}</div></div>')

            elif block.section == ReportSection.ALERT:
                level = block.content["level"]
                msg = block.content["message"]
                lines.append(f'<div class="alert alert-{level}"><strong>{level.upper()}:</strong> {msg}</div>')

            elif block.section == ReportSection.CHART:
                data = block.content["data"]
                max_val = max(d.value for d in data) if data else 1
                for d in data:
                    pct = (d.value / max_val * 100) if max_val else 0
                    lines.append(f'<div>{d.label}: {d.value:.1f}</div>')
                    lines.append(f'<div class="bar"><div class="bar-fill" style="width:{pct:.0f}%"></div></div>')

            elif block.section == ReportSection.RECOMMENDATION:
                lines.append("<ol>")
                for rec in block.content:
                    priority = rec.get("priority", "medium")
                    msg = rec.get("message", "")
                    lines.append(f"<li><strong>[{priority.upper()}]</strong> {msg}</li>")
                lines.append("</ol>")

            elif block.section == ReportSection.DETAILS:
                lines.append(f"<p>{block.content}</p>")

        lines.append("</body></html>")
        return "\n".join(lines)

    def _render_csv(self, blocks: list[ReportBlock]) -> str:
        lines = []
        for block in blocks:
            if block.section == ReportSection.TABLE:
                headers = block.content["headers"]
                rows = block.content["rows"]
                lines.append(",".join(str(h) for h in headers))
                for row in rows:
                    lines.append(",".join(str(c) for c in row))
                lines.append("")
        return "\n".join(lines)

    def _render_text(self, blocks: list[ReportBlock]) -> str:
        lines = []
        sep = "=" * 50
        lines.append(sep)
        lines.append(f"  {self.title}")
        if self.subtitle:
            lines.append(f"  {self.subtitle}")
        lines.append(sep)

        for block in blocks:
            if not block.visible:
                continue
            lines.append(f"\n--- {block.title} ---")
            if block.section == ReportSection.SUMMARY:
                for key, value in block.content.items():
                    lines.append(f"  {key}: {value}")
            elif block.section == ReportSection.METRICS:
                for key, value in block.content.items():
                    lines.append(f"  {key}: {value}")
            elif block.section == ReportSection.ALERT:
                lines.append(f"  [{block.content['level'].upper()}] {block.content['message']}")

        lines.append(f"\n{sep}")
        return "\n".join(lines)


# ============================================================================
# Pre-built Report Templates
# ============================================================================

def scan_report(projects: list[dict], duration_secs: float) -> ReportBuilder:
    """Generate a post-scan report."""
    builder = ReportBuilder("AXAR Scan Report", f"Scan completed in {duration_secs:.1f}s")

    builder.add_summary("Scan Overview", {
        "Projects Found": len(projects),
        "Duration": f"{duration_secs:.1f}s",
        "Average Health": f"{sum(p.get('health', 0) for p in projects) / max(len(projects), 1):.0f}/100",
    })

    if projects:
        lang_counts = Counter()
        for p in projects:
            lang_counts[p.get("language", "unknown")] += 1

        builder.add_chart("Language Distribution", [
            DataPoint(label=lang, value=float(count))
            for lang, count in lang_counts.most_common(10)
        ], chart_type="bar")

        builder.add_table(
            "Projects",
            ["Name", "Language", "Lines", "Health", "Status"],
            [[p.get("name", ""), p.get("language", ""), p.get("lines", 0),
              f"{p.get('health', 0)}/100", p.get("status", "")]
             for p in projects[:20]],
        )

    return builder


def health_report(scores: dict[str, float], overall: float) -> ReportBuilder:
    """Generate a health analysis report."""
    builder = ReportBuilder("AXAR Health Report")

    grade = "A" if overall >= 90 else "B" if overall >= 70 else "C" if overall >= 50 else "D" if overall >= 30 else "F"
    builder.add_summary("Overall Health", {
        "Score": f"{overall:.1f}/100",
        "Grade": grade,
        "Status": "Healthy" if overall >= 70 else "Needs Attention",
    })

    builder.add_chart("Component Scores", [
        DataPoint(label=comp, value=score)
        for comp, score in sorted(scores.items(), key=lambda x: -x[1])
    ], chart_type="bar")

    recs = []
    for comp, score in scores.items():
        if score < 50:
            recs.append({"priority": "high", "message": f"Improve {comp} (score: {score:.0f})", "impact": "Critical component at risk"})
        elif score < 70:
            recs.append({"priority": "medium", "message": f"Address {comp} issues (score: {score:.0f})"})

    if recs:
        builder.add_recommendation("Recommendations", recs)

    return builder


# ============================================================================
# Tests
# ============================================================================

def _run_tests():
    # Test ReportBuilder creation
    builder = ReportBuilder("Test Report", "Testing")
    assert builder.title == "Test Report"
    assert builder.subtitle == "Testing"

    # Test adding blocks
    builder.add_summary("Summary", {"Key1": "Value1", "Key2": 42})
    builder.add_table("Table", ["A", "B"], [[1, 2], [3, 4]])
    builder.add_chart("Chart", [DataPoint("X", 10), DataPoint("Y", 20)], "bar")
    builder.add_alert("Alert", "Test alert", "warning")
    builder.add_metrics("Metrics", {"score": 95.5, "count": 10})
    builder.add_recommendation("Recs", [{"priority": "high", "message": "Fix bugs"}])
    builder.add_timeline("Timeline", [{"timestamp": "2024-01-01", "description": "Start", "status": "done"}])
    builder.add_details("Details", "Some detailed text")

    assert len(builder.blocks) == 8

    # Test Markdown render
    md = builder.render(ReportFormat.MARKDOWN)
    assert "# Test Report" in md
    assert "Key1" in md
    assert "| A | B |" in md

    # Test JSON render
    json_out = builder.render(ReportFormat.JSON)
    parsed = json.loads(json_out)
    assert parsed["title"] == "Test Report"
    assert len(parsed["sections"]) == 8

    # Test HTML render
    html = builder.render(ReportFormat.HTML)
    assert "<h1>Test Report</h1>" in html
    assert "font-family" in html
    assert "table" in html

    # Test CSV render
    csv = builder.render(ReportFormat.CSV)
    assert "A,B" in csv
    assert "1,2" in csv

    # Test Text render
    text = builder.render(ReportFormat.TEXT)
    assert "Test Report" in text
    assert "Key1" in text

    # Test bar chart rendering
    lines = builder._render_bar_chart([DataPoint("A", 100), DataPoint("B", 50)])
    chart_text = "\n".join(lines)
    assert "█" in chart_text

    # Test sparkline rendering
    spark_lines = builder._render_sparkline([DataPoint(str(i), float(i)) for i in range(10)])
    assert "▁" in spark_lines[0] or "█" in spark_lines[0]

    # Test scan report template
    projects = [
        {"name": "proj1", "language": "Python", "lines": 5000, "health": 85, "status": "active"},
        {"name": "proj2", "language": "Rust", "lines": 3000, "health": 92, "status": "active"},
        {"name": "proj3", "language": "Python", "lines": 2000, "health": 60, "status": "stale"},
    ]
    scan = scan_report(projects, 2.5)
    scan_md = scan.render()
    assert "Scan Report" in scan_md
    assert "Python" in scan_md

    # Test health report template
    scores = {"code_quality": 85, "backup": 40, "security": 95, "dependencies": 65}
    health = health_report(scores, 72.5)
    health_md = health.render()
    assert "Health Report" in health_md
    assert "B" in health_md  # Grade B for 72.5

    # Test DataPoint
    dp = DataPoint("test", 42.0, color="#FF0000", metadata={"unit": "ms"})
    assert dp.label == "test"
    assert dp.value == 42.0

    # Test ChartConfig
    cfg = ChartConfig(title="Test", chart_type="bar", width=80)
    assert cfg.width == 80

    # Test empty report
    empty = ReportBuilder("Empty")
    empty_md = empty.render()
    assert "# Empty" in empty_md

    # Test report with no data chart
    no_data = ReportBuilder("NoData")
    no_data.add_chart("Empty Chart", [], "bar")
    result = no_data.render()
    assert "No data" in result

    print("All Python report generator tests passed!")


if __name__ == "__main__":
    _run_tests()

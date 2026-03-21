"""
AXAR Python Analytics Engine — Code intelligence and pattern analysis
From CompleteStack.md: "Python for ML/AI intelligence layer"
the character of your code. the character of you.
"""

import hashlib
import json
import math
import re
import statistics
import time
from collections import Counter, defaultdict
from dataclasses import dataclass, field
from enum import Enum
from pathlib import Path
from typing import Any, Optional


# ============================================================================
# Code Pattern Analysis
# ============================================================================

class PatternType(Enum):
    FUNCTION_STYLE = "function_style"
    NAMING_CONVENTION = "naming_convention"
    ERROR_HANDLING = "error_handling"
    IMPORT_STYLE = "import_style"
    DOCUMENTATION = "documentation"
    TESTING = "testing"
    ARCHITECTURE = "architecture"
    COMPLEXITY = "complexity"
    DEPENDENCY = "dependency"
    SECURITY = "security"


class Severity(Enum):
    INFO = "info"
    LOW = "low"
    MEDIUM = "medium"
    HIGH = "high"
    CRITICAL = "critical"


@dataclass
class CodePattern:
    pattern_type: PatternType
    name: str
    description: str
    frequency: int
    confidence: float
    examples: list[str] = field(default_factory=list)
    files: list[str] = field(default_factory=list)
    severity: Severity = Severity.INFO
    suggestion: Optional[str] = None
    language: Optional[str] = None


@dataclass
class ProjectMetrics:
    total_files: int = 0
    total_lines: int = 0
    code_lines: int = 0
    blank_lines: int = 0
    comment_lines: int = 0
    total_functions: int = 0
    total_classes: int = 0
    avg_function_length: float = 0.0
    max_function_length: int = 0
    avg_complexity: float = 0.0
    max_complexity: int = 0
    duplicate_ratio: float = 0.0
    test_ratio: float = 0.0
    comment_ratio: float = 0.0
    avg_file_length: float = 0.0
    max_file_length: int = 0
    languages: dict[str, int] = field(default_factory=dict)

    def to_dict(self) -> dict[str, Any]:
        return {
            "total_files": self.total_files,
            "total_lines": self.total_lines,
            "code_lines": self.code_lines,
            "blank_lines": self.blank_lines,
            "comment_lines": self.comment_lines,
            "total_functions": self.total_functions,
            "total_classes": self.total_classes,
            "avg_function_length": round(self.avg_function_length, 1),
            "max_function_length": self.max_function_length,
            "avg_complexity": round(self.avg_complexity, 1),
            "max_complexity": self.max_complexity,
            "duplicate_ratio": round(self.duplicate_ratio, 3),
            "test_ratio": round(self.test_ratio, 3),
            "comment_ratio": round(self.comment_ratio, 3),
            "avg_file_length": round(self.avg_file_length, 1),
            "max_file_length": self.max_file_length,
            "languages": self.languages,
        }


@dataclass
class Suggestion:
    title: str
    description: str
    category: str
    priority: Severity
    impact: str
    action: Optional[str] = None
    related_files: list[str] = field(default_factory=list)


@dataclass
class AnalysisResult:
    project_name: str
    project_path: str
    language: str
    framework: Optional[str]
    patterns: list[CodePattern]
    metrics: ProjectMetrics
    suggestions: list[Suggestion]
    quality_score: int
    analysis_duration_ms: float
    analyzed_at: str


# ============================================================================
# Code Analyzer
# ============================================================================

class CodeAnalyzer:
    """Analyzes source code for patterns, complexity, and quality."""

    COMMENT_MARKERS: dict[str, dict[str, Any]] = {
        "python": {"line": "#", "block_start": '"""', "block_end": '"""'},
        "rust": {"line": "//", "block_start": "/*", "block_end": "*/"},
        "javascript": {"line": "//", "block_start": "/*", "block_end": "*/"},
        "typescript": {"line": "//", "block_start": "/*", "block_end": "*/"},
        "go": {"line": "//", "block_start": "/*", "block_end": "*/"},
        "java": {"line": "//", "block_start": "/*", "block_end": "*/"},
        "c": {"line": "//", "block_start": "/*", "block_end": "*/"},
        "cpp": {"line": "//", "block_start": "/*", "block_end": "*/"},
        "ruby": {"line": "#", "block_start": "=begin", "block_end": "=end"},
        "php": {"line": "//", "block_start": "/*", "block_end": "*/"},
        "lua": {"line": "--", "block_start": "--[[", "block_end": "]]"},
        "sql": {"line": "--", "block_start": "/*", "block_end": "*/"},
        "shell": {"line": "#", "block_start": None, "block_end": None},
        "zig": {"line": "//", "block_start": None, "block_end": None},
    }

    EXTENSION_MAP: dict[str, str] = {
        ".py": "python", ".pyw": "python", ".pyi": "python",
        ".rs": "rust",
        ".js": "javascript", ".mjs": "javascript", ".cjs": "javascript",
        ".jsx": "javascript",
        ".ts": "typescript", ".tsx": "typescript", ".mts": "typescript",
        ".go": "go",
        ".java": "java",
        ".c": "c", ".h": "c",
        ".cpp": "cpp", ".cc": "cpp", ".cxx": "cpp", ".hpp": "cpp",
        ".rb": "ruby",
        ".php": "php",
        ".lua": "lua",
        ".sql": "sql",
        ".sh": "shell", ".bash": "shell", ".zsh": "shell",
        ".zig": "zig",
        ".cs": "csharp",
        ".swift": "swift",
        ".kt": "kotlin", ".kts": "kotlin",
        ".dart": "dart",
        ".ex": "elixir", ".exs": "elixir",
    }

    def __init__(self) -> None:
        self._function_patterns: dict[str, re.Pattern] = {
            "python": re.compile(r"^\s*def\s+(\w+)\s*\("),
            "rust": re.compile(r"^\s*(?:pub\s+)?fn\s+(\w+)\s*[(<]"),
            "javascript": re.compile(
                r"^\s*(?:export\s+)?(?:async\s+)?function\s+(\w+)\s*\("
            ),
            "typescript": re.compile(
                r"^\s*(?:export\s+)?(?:async\s+)?function\s+(\w+)\s*[(<]"
            ),
            "go": re.compile(r"^func\s+(?:\(.*?\)\s+)?(\w+)\s*\("),
            "java": re.compile(
                r"^\s*(?:public|private|protected)?\s*"
                r"(?:static\s+)?(?:\w+\s+)+(\w+)\s*\("
            ),
            "ruby": re.compile(r"^\s*def\s+(\w+)"),
            "php": re.compile(
                r"^\s*(?:public|private|protected)?\s*function\s+(\w+)\s*\("
            ),
            "lua": re.compile(r"^\s*(?:local\s+)?function\s+(\w+)\s*\("),
            "zig": re.compile(r"^\s*(?:pub\s+)?fn\s+(\w+)\s*\("),
        }

        self._class_patterns: dict[str, re.Pattern] = {
            "python": re.compile(r"^\s*class\s+(\w+)\s*[:(]"),
            "javascript": re.compile(r"^\s*(?:export\s+)?class\s+(\w+)"),
            "typescript": re.compile(r"^\s*(?:export\s+)?class\s+(\w+)"),
            "java": re.compile(r"^\s*(?:public|private)?\s*class\s+(\w+)"),
            "ruby": re.compile(r"^\s*class\s+(\w+)"),
            "php": re.compile(r"^\s*class\s+(\w+)"),
            "csharp": re.compile(
                r"^\s*(?:public|private|internal)?\s*class\s+(\w+)"
            ),
        }

    def detect_language(self, filepath: str) -> Optional[str]:
        ext = Path(filepath).suffix.lower()
        return self.EXTENSION_MAP.get(ext)

    def count_lines(self, content: str, language: str) -> dict[str, int]:
        lines = content.split("\n")
        total = len(lines)
        blank = 0
        comment = 0
        code = 0
        in_block = False

        markers = self.COMMENT_MARKERS.get(language, {})
        line_marker = markers.get("line")
        block_start = markers.get("block_start")
        block_end = markers.get("block_end")

        for line in lines:
            stripped = line.strip()
            if not stripped:
                blank += 1
                continue
            if in_block:
                comment += 1
                if block_end and block_end in stripped:
                    in_block = False
                continue
            if block_start and stripped.startswith(block_start):
                comment += 1
                if block_end and block_end not in stripped[len(block_start):]:
                    in_block = True
                continue
            if line_marker and stripped.startswith(line_marker):
                comment += 1
                continue
            code += 1

        return {"total": total, "code": code, "blank": blank, "comment": comment}

    def extract_functions(self, content: str, language: str) -> list[dict]:
        pattern = self._function_patterns.get(language)
        if not pattern:
            return []
        functions = []
        lines = content.split("\n")
        current_func = None
        for i, line in enumerate(lines):
            match = pattern.match(line)
            if match:
                if current_func:
                    current_func["end_line"] = i
                    current_func["length"] = current_func["end_line"] - current_func["start_line"]
                    functions.append(current_func)
                name = match.group(1)
                indent = len(line) - len(line.lstrip())
                current_func = {
                    "name": name, "start_line": i + 1, "end_line": 0,
                    "length": 0, "indent": indent,
                    "is_test": name.startswith("test"),
                    "has_docstring": False, "complexity": 1,
                }
        if current_func:
            current_func["end_line"] = len(lines)
            current_func["length"] = current_func["end_line"] - current_func["start_line"]
            functions.append(current_func)
        return functions

    def calculate_complexity(self, content: str, language: str) -> int:
        complexity = 1
        decision_keywords = {
            "python": [r"\bif\b", r"\belif\b", r"\bfor\b", r"\bwhile\b",
                        r"\band\b", r"\bor\b", r"\bexcept\b"],
            "rust": [r"\bif\b", r"\belse\s+if\b", r"\bfor\b", r"\bwhile\b",
                     r"\bmatch\b", r"\b&&\b", r"\b\|\|\b"],
            "javascript": [r"\bif\b", r"\belse\s+if\b", r"\bfor\b",
                           r"\bwhile\b", r"\bswitch\b", r"&&", r"\|\|"],
            "go": [r"\bif\b", r"\belse\s+if\b", r"\bfor\b", r"\bswitch\b",
                   r"\bcase\b", r"\bselect\b", r"&&", r"\|\|"],
        }
        patterns = decision_keywords.get(language, [r"\bif\b", r"\bfor\b", r"\bwhile\b"])
        for p in patterns:
            complexity += len(re.findall(p, content))
        return complexity

    def detect_naming_convention(self, names: list[str]) -> dict[str, int]:
        conventions = Counter()
        for name in names:
            if "_" in name and name == name.lower():
                conventions["snake_case"] += 1
            elif name[0].isupper() and "_" not in name:
                conventions["PascalCase"] += 1
            elif name[0].islower() and "_" not in name and any(c.isupper() for c in name):
                conventions["camelCase"] += 1
            elif name == name.upper() and "_" in name:
                conventions["SCREAMING_SNAKE"] += 1
            elif "-" in name:
                conventions["kebab-case"] += 1
            else:
                conventions["other"] += 1
        return dict(conventions)


# ============================================================================
# Developer DNA Analyzer
# ============================================================================

class DeveloperDNA:
    """Analyzes developer coding patterns and generates a DNA profile."""

    def __init__(self) -> None:
        self.traits: dict[str, float] = {}
        self.languages: dict[str, int] = {}
        self.frameworks: list[str] = []
        self.streak_days: int = 0
        self.total_projects: int = 0
        self.career_years: float = 0.0

    def compute_language_diversity(self) -> float:
        if not self.languages:
            return 0.0
        total = sum(self.languages.values())
        if total == 0:
            return 0.0
        entropy = 0.0
        for count in self.languages.values():
            if count > 0:
                p = count / total
                entropy -= p * math.log2(p)
        max_ent = math.log2(len(self.languages)) if len(self.languages) > 1 else 1.0
        return round(entropy / max_ent, 3) if max_ent > 0 else 0.0

    def compute_consistency_score(self) -> float:
        base = 50.0
        if self.streak_days > 30:
            base += 20.0
        elif self.streak_days > 7:
            base += 10.0
        if self.total_projects > 10:
            base += 10.0
        elif self.total_projects > 5:
            base += 5.0
        base += self.compute_language_diversity() * 20.0
        return min(100.0, base)

    def compute_specialization(self) -> str:
        if not self.languages:
            return "Generalist"
        total = sum(self.languages.values())
        if total == 0:
            return "Generalist"
        web = {"JavaScript", "TypeScript", "HTML", "CSS"}
        sys = {"Rust", "C", "C++", "Zig", "Go"}
        data = {"Python", "R", "Julia", "SQL"}
        mobile = {"Swift", "Kotlin", "Dart"}
        scores = {
            "Web Developer": sum(self.languages.get(l, 0) for l in web) / total,
            "Systems Engineer": sum(self.languages.get(l, 0) for l in sys) / total,
            "Data Scientist": sum(self.languages.get(l, 0) for l in data) / total,
            "Mobile Developer": sum(self.languages.get(l, 0) for l in mobile) / total,
        }
        best = max(scores, key=lambda k: scores[k])
        return best if scores[best] >= 0.3 else "Full-Stack"

    def generate_fingerprint(self) -> str:
        data = {"languages": sorted(self.languages.items()),
                "frameworks": sorted(self.frameworks),
                "projects": self.total_projects}
        return hashlib.sha256(json.dumps(data, sort_keys=True).encode()).hexdigest()[:16]

    def to_dict(self) -> dict[str, Any]:
        return {
            "languages": self.languages,
            "frameworks": self.frameworks,
            "diversity": self.compute_language_diversity(),
            "consistency": round(self.compute_consistency_score(), 1),
            "specialization": self.compute_specialization(),
            "fingerprint": self.generate_fingerprint(),
            "streak_days": self.streak_days,
            "total_projects": self.total_projects,
            "career_years": self.career_years,
        }


# ============================================================================
# Similarity Engine
# ============================================================================

class SimilarityEngine:
    @staticmethod
    def cosine_similarity(a: list[float], b: list[float]) -> float:
        dot = sum(x * y for x, y in zip(a, b))
        mag_a = math.sqrt(sum(x * x for x in a))
        mag_b = math.sqrt(sum(x * x for x in b))
        if mag_a == 0 or mag_b == 0:
            return 0.0
        return dot / (mag_a * mag_b)

    @staticmethod
    def jaccard_similarity(a: set, b: set) -> float:
        if not a and not b:
            return 0.0
        return len(a & b) / len(a | b)

    @staticmethod
    def levenshtein_distance(s1: str, s2: str) -> int:
        if len(s1) < len(s2):
            return SimilarityEngine.levenshtein_distance(s2, s1)
        if len(s2) == 0:
            return len(s1)
        prev = list(range(len(s2) + 1))
        for i, c1 in enumerate(s1):
            curr = [i + 1]
            for j, c2 in enumerate(s2):
                curr.append(min(prev[j + 1] + 1, curr[j] + 1, prev[j] + (c1 != c2)))
            prev = curr
        return prev[-1]


# ============================================================================
# Trend Analyzer
# ============================================================================

class TrendAnalyzer:
    @staticmethod
    def moving_average(values: list[float], window: int = 7) -> list[float]:
        if len(values) < window:
            return values
        return [round(sum(values[i:i+window]) / window, 2)
                for i in range(len(values) - window + 1)]

    @staticmethod
    def detect_trend(values: list[float]) -> str:
        if len(values) < 3:
            return "stable"
        n = len(values)
        x_sum = sum(range(n))
        y_sum = sum(values)
        xy_sum = sum(i * v for i, v in enumerate(values))
        x2_sum = sum(i * i for i in range(n))
        denom = n * x2_sum - x_sum * x_sum
        if denom == 0:
            return "stable"
        slope = (n * xy_sum - x_sum * y_sum) / denom
        mean = y_sum / n if n > 0 else 0
        if mean == 0:
            return "stable"
        rel = slope / abs(mean)
        if rel > 0.05:
            return "improving"
        elif rel < -0.05:
            return "declining"
        return "stable"

    @staticmethod
    def detect_anomalies(values: list[float], threshold: float = 2.0) -> list[int]:
        if len(values) < 3:
            return []
        mean = statistics.mean(values)
        stdev = statistics.stdev(values)
        if stdev == 0:
            return []
        return [i for i, v in enumerate(values) if abs((v - mean) / stdev) > threshold]

    @staticmethod
    def forecast(values: list[float], periods: int = 1) -> list[float]:
        if len(values) < 2:
            return [values[-1] if values else 0.0] * periods
        n = len(values)
        x_sum = sum(range(n))
        y_sum = sum(values)
        xy_sum = sum(i * v for i, v in enumerate(values))
        x2_sum = sum(i * i for i in range(n))
        denom = n * x2_sum - x_sum * x_sum
        if denom == 0:
            return [values[-1]] * periods
        slope = (n * xy_sum - x_sum * y_sum) / denom
        intercept = (y_sum - slope * x_sum) / n
        return [round(intercept + slope * (n + p), 2) for p in range(1, periods + 1)]


# ============================================================================
# Heatmap Generator
# ============================================================================

class HeatmapGenerator:
    @staticmethod
    def generate_weekly(timestamps: list[float]) -> dict[str, Any]:
        grid = [[0.0] * 24 for _ in range(7)]
        for ts in timestamps:
            t = time.localtime(ts)
            dow = (t.tm_wday + 1) % 7
            grid[dow][t.tm_hour] += 1
        max_val = max(max(row) for row in grid) if grid else 1.0
        return {
            "grid": grid,
            "max_value": max_val,
            "total": sum(sum(row) for row in grid),
            "labels_x": [f"{h:02d}:00" for h in range(24)],
            "labels_y": ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"],
        }


# ============================================================================
# Text Summarizer
# ============================================================================

class TextSummarizer:
    @staticmethod
    def sentence_tokenize(text: str) -> list[str]:
        return [s.strip() for s in re.split(r"(?<=[.!?])\s+", text) if len(s.strip()) > 10]

    @staticmethod
    def word_frequencies(text: str) -> dict[str, float]:
        stopwords = {"the", "a", "an", "is", "are", "was", "were", "be", "been",
                     "have", "has", "had", "do", "does", "did", "will", "would",
                     "to", "of", "in", "for", "on", "with", "at", "by", "from",
                     "it", "its", "this", "that", "and", "but", "or", "not", "so"}
        freqs = Counter(w for w in re.findall(r"\b[a-z]+\b", text.lower()) if w not in stopwords)
        mx = max(freqs.values()) if freqs else 1
        return {w: c / mx for w, c in freqs.items()}

    def summarize(self, text: str, num_sentences: int = 3) -> str:
        sentences = self.sentence_tokenize(text)
        if len(sentences) <= num_sentences:
            return text
        word_freqs = self.word_frequencies(text)
        scored = []
        for i, sent in enumerate(sentences):
            words = re.findall(r"\b[a-z]+\b", sent.lower())
            score = sum(word_freqs.get(w, 0) for w in words) / max(len(words), 1)
            if i < 2:
                score *= 1.5
            scored.append((score, i, sent))
        scored.sort(key=lambda x: x[0], reverse=True)
        top = sorted(scored[:num_sentences], key=lambda x: x[1])
        return " ".join(s[2] for s in top)


# ============================================================================
# Tests
# ============================================================================

def _run_tests():
    analyzer = CodeAnalyzer()
    content = "# Comment\nimport os\n\ndef main():\n    print('hello')\n"
    counts = analyzer.count_lines(content, "python")
    assert counts["comment"] >= 1
    assert counts["blank"] >= 1

    names = ["snake_case", "PascalCase", "camelCase"]
    conv = analyzer.detect_naming_convention(names)
    assert conv.get("snake_case") == 1

    dna = DeveloperDNA()
    dna.languages = {"Python": 5000, "Rust": 3000, "Go": 2000}
    dna.total_projects = 15
    dna.streak_days = 45
    profile = dna.to_dict()
    assert 0 < profile["diversity"] <= 1.0
    assert profile["consistency"] > 50
    assert len(profile["fingerprint"]) == 16

    sim = SimilarityEngine()
    assert abs(sim.cosine_similarity([1, 0, 1], [1, 0, 1]) - 1.0) < 0.001
    assert abs(sim.jaccard_similarity({"a", "b"}, {"b", "c"}) - 1/3) < 0.01
    assert sim.levenshtein_distance("kitten", "sitting") == 3

    trend = TrendAnalyzer()
    assert trend.detect_trend([1, 2, 3, 4, 5]) == "improving"
    assert trend.detect_trend([5, 4, 3, 2, 1]) == "declining"
    anomalies = trend.detect_anomalies([10, 11, 10, 9, 100, 10])
    assert 4 in anomalies

    print("All Python analytics tests passed!")


if __name__ == "__main__":
    _run_tests()

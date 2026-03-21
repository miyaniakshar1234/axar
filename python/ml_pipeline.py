"""
AXAR Python ML Pipeline — Machine learning pipeline for code intelligence
From CompleteStack.md: "Python for ML intelligence, code analysis, NLP"
the character of your code. the character of you.
"""

import hashlib
import json
import math
import os
import re
import string
import time
from collections import Counter, defaultdict
from dataclasses import dataclass, field
from enum import Enum
from pathlib import Path
from typing import Any, Optional


# ============================================================================
# Feature Extraction
# ============================================================================

class TokenType(Enum):
    KEYWORD = "keyword"
    IDENTIFIER = "identifier"
    OPERATOR = "operator"
    LITERAL = "literal"
    COMMENT = "comment"
    STRING = "string"
    WHITESPACE = "whitespace"
    PUNCTUATION = "punctuation"


@dataclass
class Token:
    type: TokenType
    value: str
    line: int
    column: int


class CodeTokenizer:
    """Tokenize source code for feature extraction."""

    KEYWORDS = {
        "python": {"def", "class", "import", "from", "return", "if", "else", "elif",
                   "for", "while", "try", "except", "finally", "with", "as", "yield",
                   "lambda", "pass", "break", "continue", "raise", "global", "nonlocal",
                   "assert", "del", "in", "not", "and", "or", "is", "True", "False", "None",
                   "async", "await"},
        "rust": {"fn", "let", "mut", "pub", "struct", "enum", "impl", "trait", "use",
                 "mod", "if", "else", "match", "for", "while", "loop", "return",
                 "where", "self", "Self", "super", "crate", "async", "await",
                 "move", "ref", "static", "const", "type", "unsafe", "extern"},
        "javascript": {"function", "var", "let", "const", "if", "else", "for", "while",
                       "return", "class", "extends", "new", "this", "super", "import",
                       "export", "default", "switch", "case", "break", "continue",
                       "try", "catch", "finally", "throw", "async", "await", "yield"},
        "go": {"func", "var", "const", "type", "struct", "interface", "map", "chan",
               "if", "else", "for", "range", "switch", "case", "default", "return",
               "go", "defer", "select", "package", "import", "fallthrough", "break",
               "continue", "goto"},
        "zig": {"fn", "var", "const", "pub", "if", "else", "while", "for",
                "return", "switch", "break", "continue", "defer", "errdefer",
                "comptime", "inline", "unreachable", "test", "struct", "enum",
                "union", "try", "catch", "orelse", "anytype"},
    }

    OPERATORS = {
        "+", "-", "*", "/", "%", "=", "==", "!=", "<", ">", "<=", ">=",
        "&&", "||", "!", "&", "|", "^", "~", "<<", ">>", "+=", "-=",
        "*=", "/=", "->", "=>", "::", "..", "..=", "?",
    }

    def __init__(self, language: str = "python"):
        self.language = language.lower()
        self.keywords = self.KEYWORDS.get(self.language, set())

    def tokenize(self, code: str) -> list[Token]:
        """Tokenize source code into tokens."""
        tokens: list[Token] = []
        lines = code.split("\n")

        for line_num, line in enumerate(lines, 1):
            col = 0
            i = 0
            while i < len(line):
                ch = line[i]

                # Whitespace
                if ch in " \t":
                    j = i
                    while j < len(line) and line[j] in " \t":
                        j += 1
                    tokens.append(Token(TokenType.WHITESPACE, line[i:j], line_num, col))
                    col += j - i
                    i = j
                    continue

                # Comments
                if ch == "#" and self.language in ("python", "shell"):
                    tokens.append(Token(TokenType.COMMENT, line[i:], line_num, col))
                    break
                if line[i:i+2] == "//" and self.language in ("rust", "go", "javascript", "zig"):
                    tokens.append(Token(TokenType.COMMENT, line[i:], line_num, col))
                    break

                # Strings
                if ch in ('"', "'", '`'):
                    j = i + 1
                    while j < len(line) and line[j] != ch:
                        if line[j] == "\\":
                            j += 1
                        j += 1
                    j = min(j + 1, len(line))
                    tokens.append(Token(TokenType.STRING, line[i:j], line_num, col))
                    col += j - i
                    i = j
                    continue

                # Numbers
                if ch.isdigit():
                    j = i
                    while j < len(line) and (line[j].isdigit() or line[j] in ".xXoObBeE_"):
                        j += 1
                    tokens.append(Token(TokenType.LITERAL, line[i:j], line_num, col))
                    col += j - i
                    i = j
                    continue

                # Identifiers and keywords
                if ch.isalpha() or ch == "_":
                    j = i
                    while j < len(line) and (line[j].isalnum() or line[j] == "_"):
                        j += 1
                    word = line[i:j]
                    token_type = TokenType.KEYWORD if word in self.keywords else TokenType.IDENTIFIER
                    tokens.append(Token(token_type, word, line_num, col))
                    col += j - i
                    i = j
                    continue

                # Operators (multi-char)
                if i + 1 < len(line) and line[i:i+2] in self.OPERATORS:
                    tokens.append(Token(TokenType.OPERATOR, line[i:i+2], line_num, col))
                    col += 2
                    i += 2
                    continue

                # Single char operators/punctuation
                if ch in "+-*/%=<>!&|^~?":
                    tokens.append(Token(TokenType.OPERATOR, ch, line_num, col))
                elif ch in "(){}[],:;.@":
                    tokens.append(Token(TokenType.PUNCTUATION, ch, line_num, col))
                else:
                    tokens.append(Token(TokenType.IDENTIFIER, ch, line_num, col))

                col += 1
                i += 1

        return tokens


# ============================================================================
# Feature Extraction for ML Models
# ============================================================================

@dataclass
class CodeFeatures:
    """Extracted features from source code."""
    total_lines: int = 0
    code_lines: int = 0
    comment_lines: int = 0
    blank_lines: int = 0
    comment_ratio: float = 0.0
    avg_line_length: float = 0.0
    max_line_length: int = 0
    avg_identifier_length: float = 0.0
    unique_identifiers: int = 0
    keyword_frequency: dict[str, int] = field(default_factory=dict)
    operator_frequency: dict[str, int] = field(default_factory=dict)
    nesting_depth_avg: float = 0.0
    nesting_depth_max: int = 0
    num_functions: int = 0
    num_classes: int = 0
    num_imports: int = 0
    cyclomatic_complexity: int = 0
    halstead_volume: float = 0.0
    halstead_difficulty: float = 0.0
    halstead_effort: float = 0.0
    maintainability_index: float = 0.0
    vocabulary_richness: float = 0.0
    language: str = ""
    fingerprint: str = ""


class FeatureExtractor:
    """Extract ML features from tokenized code."""

    COMPLEXITY_KEYWORDS = {
        "if", "elif", "else", "for", "while", "case", "catch", "except",
        "match", "&&", "||", "and", "or",
    }

    def extract(self, code: str, language: str = "python") -> CodeFeatures:
        """Extract comprehensive features from source code."""
        tokenizer = CodeTokenizer(language)
        tokens = tokenizer.tokenize(code)
        lines = code.split("\n")

        features = CodeFeatures(language=language)
        features.total_lines = len(lines)

        identifiers: list[str] = []
        keywords: Counter[str] = Counter()
        operators: Counter[str] = Counter()
        unique_ops: set[str] = set()
        unique_operands: set[str] = set()

        for line in lines:
            stripped = line.strip()
            if not stripped:
                features.blank_lines += 1
            elif stripped.startswith("#") or stripped.startswith("//"):
                features.comment_lines += 1
            else:
                features.code_lines += 1

        # Line length stats
        line_lengths = [len(line) for line in lines if line.strip()]
        if line_lengths:
            features.avg_line_length = sum(line_lengths) / len(line_lengths)
            features.max_line_length = max(line_lengths)

        # Token analysis
        for token in tokens:
            if token.type == TokenType.IDENTIFIER:
                identifiers.append(token.value)
                unique_operands.add(token.value)
            elif token.type == TokenType.KEYWORD:
                keywords[token.value] += 1
                if token.value in self.COMPLEXITY_KEYWORDS:
                    features.cyclomatic_complexity += 1
            elif token.type == TokenType.OPERATOR:
                operators[token.value] += 1
                unique_ops.add(token.value)
            elif token.type == TokenType.LITERAL:
                unique_operands.add(token.value)

        features.keyword_frequency = dict(keywords)
        features.operator_frequency = dict(operators)
        features.unique_identifiers = len(set(identifiers))

        if identifiers:
            features.avg_identifier_length = sum(len(i) for i in identifiers) / len(identifiers)

        # Count structures
        features.num_functions = keywords.get("def", 0) + keywords.get("fn", 0) + keywords.get("func", 0) + keywords.get("function", 0)
        features.num_classes = keywords.get("class", 0) + keywords.get("struct", 0)
        features.num_imports = keywords.get("import", 0) + keywords.get("use", 0) + keywords.get("from", 0)

        # Comment ratio
        if features.code_lines > 0:
            features.comment_ratio = features.comment_lines / (features.code_lines + features.comment_lines)

        # Nesting depth
        features.nesting_depth_avg, features.nesting_depth_max = self._compute_nesting(lines)

        # Halstead metrics
        features.halstead_volume, features.halstead_difficulty, features.halstead_effort = \
            self._compute_halstead(unique_ops, unique_operands, operators, identifiers)

        # Maintainability index
        features.maintainability_index = self._compute_maintainability(
            features.halstead_volume, features.cyclomatic_complexity, features.code_lines,
        )

        # Vocabulary richness
        all_words = identifiers
        if all_words:
            features.vocabulary_richness = len(set(all_words)) / len(all_words)

        # Fingerprint
        fp_data = f"{features.code_lines}:{features.num_functions}:{features.cyclomatic_complexity}"
        features.fingerprint = hashlib.md5(fp_data.encode()).hexdigest()[:12]

        return features

    def _compute_nesting(self, lines: list[str]) -> tuple[float, int]:
        """Compute average and max nesting depth."""
        depths = []
        for line in lines:
            if not line.strip():
                continue
            indent = len(line) - len(line.lstrip())
            depth = indent // 4  # Assuming 4-space tabs
            depths.append(depth)

        if not depths:
            return 0.0, 0
        return sum(depths) / len(depths), max(depths)

    def _compute_halstead(
        self, unique_ops: set, unique_operands: set,
        operators: Counter, identifiers: list,
    ) -> tuple[float, float, float]:
        """Compute Halstead complexity metrics."""
        n1 = len(unique_ops)      # Unique operators
        n2 = len(unique_operands) # Unique operands
        N1 = sum(operators.values())  # Total operators
        N2 = len(identifiers)         # Total operands

        vocabulary = n1 + n2
        length = N1 + N2

        if vocabulary <= 0 or length <= 0:
            return 0.0, 0.0, 0.0

        volume = length * math.log2(vocabulary) if vocabulary > 0 else 0.0
        difficulty = (n1 / 2.0) * (N2 / max(n2, 1)) if n2 > 0 else 0.0
        effort = volume * difficulty

        return round(volume, 2), round(difficulty, 2), round(effort, 2)

    def _compute_maintainability(
        self, halstead_volume: float, complexity: int, loc: int,
    ) -> float:
        """Compute maintainability index (0-100 scale)."""
        if loc <= 0:
            return 100.0

        hv = max(halstead_volume, 1.0)
        mi = 171.0 - 5.2 * math.log(hv) - 0.23 * complexity - 16.2 * math.log(loc)
        return round(max(0.0, min(100.0, mi * 100.0 / 171.0)), 1)


# ============================================================================
# Clustering — Group similar code files
# ============================================================================

class CodeClusterer:
    """Cluster code files by similarity."""

    def __init__(self, n_clusters: int = 5):
        self.n_clusters = n_clusters

    def cluster(self, features_list: list[CodeFeatures]) -> dict[int, list[int]]:
        """Simple k-means-like clustering based on code features."""
        if not features_list:
            return {}

        # Extract feature vectors
        vectors = [self._to_vector(f) for f in features_list]

        # Initialize centroids (pick first n_clusters items)
        k = min(self.n_clusters, len(vectors))
        centroids = [v[:] for v in vectors[:k]]

        # Iterate k-means
        assignments: list[int] = [0] * len(vectors)
        for _ in range(20):  # Max 20 iterations
            # Assign to nearest centroid
            changed = False
            for i, vec in enumerate(vectors):
                nearest = self._nearest_centroid(vec, centroids)
                if nearest != assignments[i]:
                    assignments[i] = nearest
                    changed = True

            if not changed:
                break

            # Update centroids
            for c in range(k):
                members = [vectors[i] for i in range(len(vectors)) if assignments[i] == c]
                if members:
                    centroids[c] = self._mean_vector(members)

        # Group by cluster
        clusters: dict[int, list[int]] = defaultdict(list)
        for i, cluster_id in enumerate(assignments):
            clusters[cluster_id].append(i)

        return dict(clusters)

    def _to_vector(self, features: CodeFeatures) -> list[float]:
        """Convert features to a numeric vector."""
        return [
            features.code_lines,
            features.comment_ratio * 100,
            features.avg_line_length,
            features.cyclomatic_complexity,
            features.num_functions,
            features.num_classes,
            features.halstead_volume / 1000,  # Normalize
            features.maintainability_index,
            features.vocabulary_richness * 100,
            features.nesting_depth_avg,
        ]

    def _nearest_centroid(self, vec: list[float], centroids: list[list[float]]) -> int:
        """Find nearest centroid using Euclidean distance."""
        min_dist = float("inf")
        nearest = 0
        for i, centroid in enumerate(centroids):
            dist = self._euclidean(vec, centroid)
            if dist < min_dist:
                min_dist = dist
                nearest = i
        return nearest

    def _euclidean(self, a: list[float], b: list[float]) -> float:
        """Euclidean distance between two vectors."""
        return math.sqrt(sum((ai - bi) ** 2 for ai, bi in zip(a, b)))

    def _mean_vector(self, vectors: list[list[float]]) -> list[float]:
        """Compute mean of a list of vectors."""
        n = len(vectors)
        dim = len(vectors[0])
        return [sum(v[d] for v in vectors) / n for d in range(dim)]


# ============================================================================
# Prediction — Code quality predictor
# ============================================================================

class QualityPredictor:
    """Predict code quality from features using a simple rule-based model."""

    @dataclass
    class Prediction:
        quality: str       # "high", "medium", "low"
        score: float       # 0-100
        confidence: float  # 0-1
        issues: list[str] = field(default_factory=list)
        suggestions: list[str] = field(default_factory=list)

    # Thresholds
    MAX_LINE_LENGTH = 120
    MAX_FUNCTION_LENGTH = 50
    MAX_COMPLEXITY = 15
    MIN_COMMENT_RATIO = 0.05
    MAX_NESTING_DEPTH = 5

    def predict(self, features: CodeFeatures) -> "QualityPredictor.Prediction":
        """Predict code quality from features."""
        score = 100.0
        issues: list[str] = []
        suggestions: list[str] = []

        # Line length
        if features.max_line_length > self.MAX_LINE_LENGTH:
            penalty = min(20, (features.max_line_length - self.MAX_LINE_LENGTH) * 0.5)
            score -= penalty
            issues.append(f"Max line length {features.max_line_length} exceeds {self.MAX_LINE_LENGTH}")
            suggestions.append("Consider wrapping long lines for readability")

        # Complexity
        if features.cyclomatic_complexity > self.MAX_COMPLEXITY:
            penalty = min(25, (features.cyclomatic_complexity - self.MAX_COMPLEXITY) * 2)
            score -= penalty
            issues.append(f"Cyclomatic complexity {features.cyclomatic_complexity} is high")
            suggestions.append("Break complex functions into smaller ones")

        # Comment ratio
        if features.comment_ratio < self.MIN_COMMENT_RATIO and features.code_lines > 50:
            score -= 15
            issues.append(f"Comment ratio {features.comment_ratio:.1%} is low")
            suggestions.append("Add documentation comments for public APIs")

        # Nesting depth
        if features.nesting_depth_max > self.MAX_NESTING_DEPTH:
            penalty = min(20, (features.nesting_depth_max - self.MAX_NESTING_DEPTH) * 5)
            score -= penalty
            issues.append(f"Max nesting depth {features.nesting_depth_max} is deep")
            suggestions.append("Use early returns and guard clauses to reduce nesting")

        # Vocabulary richness
        if features.vocabulary_richness < 0.3 and features.unique_identifiers > 20:
            score -= 10
            issues.append("Low vocabulary richness suggests repetitive code")
            suggestions.append("Consider extracting repeated patterns into functions")

        # Maintainability
        if features.maintainability_index < 40:
            score -= 15
            issues.append(f"Low maintainability index ({features.maintainability_index:.0f})")
            suggestions.append("Refactor to improve readability and reduce complexity")

        # Function count heuristic
        if features.code_lines > 100 and features.num_functions == 0:
            score -= 10
            issues.append("No functions detected in a large file")
            suggestions.append("Organize code into functions for better modularity")

        score = max(0.0, min(100.0, score))

        quality = "high" if score >= 75 else ("medium" if score >= 50 else "low")
        confidence = 0.7 + 0.3 * (features.code_lines / max(features.code_lines, 100))

        return self.Prediction(
            quality=quality,
            score=round(score, 1),
            confidence=round(min(confidence, 1.0), 2),
            issues=issues,
            suggestions=suggestions,
        )


# ============================================================================
# Anomaly Detection — Find unusual code patterns
# ============================================================================

class AnomalyDetector:
    """Detect anomalies in code metrics using z-score analysis."""

    def __init__(self, threshold: float = 2.0):
        self.threshold = threshold
        self._history: list[CodeFeatures] = []

    def add_baseline(self, features: CodeFeatures) -> None:
        """Add features to baseline for comparison."""
        self._history.append(features)

    def detect(self, features: CodeFeatures) -> list[dict]:
        """Detect anomalies relative to baseline."""
        if len(self._history) < 3:
            return []

        anomalies = []
        metrics = [
            ("code_lines", [f.code_lines for f in self._history], features.code_lines),
            ("complexity", [f.cyclomatic_complexity for f in self._history], features.cyclomatic_complexity),
            ("comment_ratio", [f.comment_ratio for f in self._history], features.comment_ratio),
            ("avg_line_length", [f.avg_line_length for f in self._history], features.avg_line_length),
            ("nesting_depth", [f.nesting_depth_avg for f in self._history], features.nesting_depth_avg),
        ]

        for name, baseline_values, current_value in metrics:
            mean = sum(baseline_values) / len(baseline_values)
            variance = sum((v - mean) ** 2 for v in baseline_values) / len(baseline_values)
            std_dev = math.sqrt(variance) if variance > 0 else 1.0

            z_score = (current_value - mean) / std_dev if std_dev > 0 else 0

            if abs(z_score) > self.threshold:
                anomalies.append({
                    "metric": name,
                    "value": current_value,
                    "mean": round(mean, 2),
                    "std_dev": round(std_dev, 2),
                    "z_score": round(z_score, 2),
                    "severity": "high" if abs(z_score) > 3.0 else "medium",
                })

        return anomalies


# ============================================================================
# Pattern Mining — Extract coding patterns
# ============================================================================

class PatternMiner:
    """Mine common coding patterns from tokenized code."""

    def mine_patterns(self, code: str, language: str = "python", min_count: int = 2) -> list[dict]:
        """Extract repeated patterns (n-grams) from code."""
        tokenizer = CodeTokenizer(language)
        tokens = tokenizer.tokenize(code)

        # Filter to meaningful tokens
        meaningful = [
            t for t in tokens
            if t.type in (TokenType.KEYWORD, TokenType.IDENTIFIER, TokenType.OPERATOR)
        ]

        patterns = []

        # Find 2-grams and 3-grams
        for n in (2, 3):
            ngrams: Counter[tuple] = Counter()
            for i in range(len(meaningful) - n + 1):
                gram = tuple(t.value for t in meaningful[i:i+n])
                ngrams[gram] += 1

            for gram, count in ngrams.most_common(20):
                if count >= min_count:
                    patterns.append({
                        "pattern": " ".join(gram),
                        "count": count,
                        "n": n,
                        "type": self._classify_pattern(gram),
                    })

        return patterns

    def _classify_pattern(self, gram: tuple) -> str:
        """Classify a pattern type."""
        joined = " ".join(gram)
        if any(kw in gram for kw in ("if", "else", "elif", "match")):
            return "conditional"
        if any(kw in gram for kw in ("for", "while", "loop")):
            return "iteration"
        if any(kw in gram for kw in ("def", "fn", "func", "function")):
            return "function_definition"
        if any(kw in gram for kw in ("return",)):
            return "return_pattern"
        if any(kw in gram for kw in ("try", "except", "catch")):
            return "error_handling"
        return "general"


# ============================================================================
# Pipeline Executor
# ============================================================================

class MLPipeline:
    """Execute the full ML analysis pipeline."""

    def __init__(self):
        self.extractor = FeatureExtractor()
        self.predictor = QualityPredictor()
        self.anomaly_detector = AnomalyDetector()
        self.pattern_miner = PatternMiner()
        self.clusterer = CodeClusterer()

    def analyze_file(self, code: str, language: str = "python") -> dict:
        """Run full analysis on a single file."""
        features = self.extractor.extract(code, language)
        prediction = self.predictor.predict(features)
        patterns = self.pattern_miner.mine_patterns(code, language)
        anomalies = self.anomaly_detector.detect(features)

        return {
            "features": features,
            "prediction": {
                "quality": prediction.quality,
                "score": prediction.score,
                "confidence": prediction.confidence,
                "issues": prediction.issues,
                "suggestions": prediction.suggestions,
            },
            "patterns": patterns,
            "anomalies": anomalies,
        }

    def analyze_batch(self, files: list[dict]) -> dict:
        """Analyze multiple files and generate aggregate report."""
        results = []
        for f in files:
            result = self.analyze_file(f["code"], f.get("language", "python"))
            result["filename"] = f.get("filename", "unknown")
            results.append(result)

        # Aggregate stats
        avg_score = sum(r["prediction"]["score"] for r in results) / max(len(results), 1)
        total_issues = sum(len(r["prediction"]["issues"]) for r in results)

        return {
            "files_analyzed": len(results),
            "avg_quality_score": round(avg_score, 1),
            "total_issues": total_issues,
            "results": results,
        }


# ============================================================================
# Tests
# ============================================================================

def _run_tests():
    # Test CodeTokenizer
    tokenizer = CodeTokenizer("python")
    tokens = tokenizer.tokenize("def hello(name):\n    return f'Hello {name}'")
    assert len(tokens) > 0
    assert any(t.type == TokenType.KEYWORD and t.value == "def" for t in tokens)
    assert any(t.type == TokenType.KEYWORD and t.value == "return" for t in tokens)

    # Test Rust tokenizer
    rust_tokenizer = CodeTokenizer("rust")
    rust_tokens = rust_tokenizer.tokenize("fn main() {\n    let x = 42;\n}")
    assert any(t.value == "fn" for t in rust_tokens)
    assert any(t.value == "let" for t in rust_tokens)

    # Test FeatureExtractor
    extractor = FeatureExtractor()
    code = """
def hello(name):
    '''Say hello.'''
    if name:
        return f"Hello {name}"
    else:
        return "Hello World"

def add(a, b):
    # Simple addition
    return a + b

class Calculator:
    def multiply(self, a, b):
        return a * b
"""
    features = extractor.extract(code, "python")
    assert features.total_lines > 0
    assert features.code_lines > 0
    assert features.num_functions >= 3
    assert features.num_classes == 1
    assert features.cyclomatic_complexity >= 1

    # Test Halstead
    assert features.halstead_volume > 0
    assert features.maintainability_index > 0

    # Test QualityPredictor
    predictor = QualityPredictor()
    pred = predictor.predict(features)
    assert pred.quality in ("high", "medium", "low")
    assert 0 <= pred.score <= 100
    assert 0 <= pred.confidence <= 1

    # Test AnomalyDetector
    detector = AnomalyDetector(threshold=2.0)
    for _ in range(5):
        detector.add_baseline(features)
    anomalies = detector.detect(features)
    assert isinstance(anomalies, list)

    # Test PatternMiner
    miner = PatternMiner()
    patterns = miner.mine_patterns(code, "python")
    assert isinstance(patterns, list)

    # Test CodeClusterer
    clusterer = CodeClusterer(n_clusters=2)
    features_list = [features, features, features]
    clusters = clusterer.cluster(features_list)
    assert isinstance(clusters, dict)
    assert sum(len(v) for v in clusters.values()) == 3

    # Test MLPipeline
    pipeline = MLPipeline()
    result = pipeline.analyze_file(code, "python")
    assert "features" in result
    assert "prediction" in result
    assert "patterns" in result

    # Test batch analysis
    batch_result = pipeline.analyze_batch([
        {"code": code, "language": "python", "filename": "test.py"},
        {"code": "fn main() {}", "language": "rust", "filename": "main.rs"},
    ])
    assert batch_result["files_analyzed"] == 2
    assert "avg_quality_score" in batch_result

    print("All Python ML pipeline tests passed!")


if __name__ == "__main__":
    _run_tests()

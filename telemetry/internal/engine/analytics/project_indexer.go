// ============================================================================
// AXAR Go Project Indexer — Full-text search index for project contents
// From PRD.md: "Project discovery, indexing, and full-text search"
// the character of your code. the character of you.
// ============================================================================

package analytics

import (
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"io"
	"math"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"sync"
	"time"
	"unicode"
)

// ============================================================================
// Document — Represents an indexed file
// ============================================================================

// Document is an indexed source file
type Document struct {
	ID          string    `json:"id"`
	Path        string    `json:"path"`
	Filename    string    `json:"filename"`
	Extension   string    `json:"extension"`
	Language    string    `json:"language"`
	Size        int64     `json:"size"`
	LineCount   int       `json:"line_count"`
	Checksum    string    `json:"checksum"`
	LastIndexed time.Time `json:"last_indexed"`
	Symbols     []Symbol  `json:"symbols,omitempty"`
}

// Symbol represents a code symbol (function, class, struct, etc.)
type Symbol struct {
	Name     string `json:"name"`
	Kind     string `json:"kind"` // function, class, struct, const, variable
	Line     int    `json:"line"`
	Exported bool   `json:"exported"`
}

// ============================================================================
// Term — Inverted index entry
// ============================================================================

// Term tracks where a word appears
type Term struct {
	Word       string
	DocFreq    int // Number of documents containing this term
	Postings   map[string][]Posting // DocID -> list of positions
}

// Posting is a single occurrence of a term in a document
type Posting struct {
	Position  int // Word position in document
	Line      int // Line number
	FieldType string // "content", "symbol", "filename", "comment"
}

// ============================================================================
// Index — Full-text search index
// ============================================================================

// Index is the main search index
type Index struct {
	mu        sync.RWMutex
	documents map[string]*Document
	terms     map[string]*Term
	stats     IndexStats
	stopWords map[string]bool
	tokenizer *Tokenizer
}

// IndexStats tracks index health
type IndexStats struct {
	DocumentCount  int       `json:"document_count"`
	TermCount      int       `json:"term_count"`
	TotalPostings  int       `json:"total_postings"`
	TotalSize      int64     `json:"total_size_bytes"`
	LastUpdated    time.Time `json:"last_updated"`
	IndexBuildTime time.Duration `json:"build_time"`
}

// NewIndex creates a new search index
func NewIndex() *Index {
	return &Index{
		documents: make(map[string]*Document),
		terms:     make(map[string]*Term),
		stopWords: defaultStopWords(),
		tokenizer: NewTokenizer(),
	}
}

func defaultStopWords() map[string]bool {
	words := []string{
		"the", "a", "an", "is", "are", "was", "were", "be", "been", "being",
		"have", "has", "had", "do", "does", "did", "will", "would", "could",
		"should", "may", "might", "can", "shall", "to", "of", "in", "for",
		"on", "with", "at", "by", "from", "as", "into", "through", "during",
		"before", "after", "above", "below", "between", "out", "off", "over",
		"under", "again", "further", "then", "once", "here", "there", "when",
		"where", "why", "how", "all", "each", "every", "both", "few", "more",
		"most", "other", "some", "such", "no", "nor", "not", "only", "own",
		"same", "so", "than", "too", "very", "just", "because", "but", "or",
		"and", "if", "while", "this", "that", "these", "those", "it", "its",
	}
	sw := make(map[string]bool, len(words))
	for _, w := range words {
		sw[w] = true
	}
	return sw
}

// ============================================================================
// Tokenizer
// ============================================================================

// Tokenizer splits text into searchable tokens
type Tokenizer struct {
	camelCaseRe *regexp.Regexp
	symbolRe    *regexp.Regexp
}

// NewTokenizer creates a new tokenizer
func NewTokenizer() *Tokenizer {
	return &Tokenizer{
		camelCaseRe: regexp.MustCompile(`[A-Z][a-z]+|[a-z]+|[A-Z]+(?=[A-Z][a-z]|\d|\b)`),
		symbolRe:    regexp.MustCompile(`[a-zA-Z_]\w*`),
	}
}

// Tokenize splits text into tokens
func (t *Tokenizer) Tokenize(text string) []string {
	words := t.symbolRe.FindAllString(text, -1)
	var tokens []string
	for _, word := range words {
		lower := strings.ToLower(word)
		tokens = append(tokens, lower)

		// Also add camelCase splits
		if containsUpper(word) && containsLower(word) {
			parts := t.camelCaseRe.FindAllString(word, -1)
			for _, p := range parts {
				lcPart := strings.ToLower(p)
				if lcPart != lower {
					tokens = append(tokens, lcPart)
				}
			}
		}

		// Add snake_case parts
		if strings.Contains(word, "_") {
			for _, part := range strings.Split(word, "_") {
				if len(part) > 1 {
					tokens = append(tokens, strings.ToLower(part))
				}
			}
		}
	}
	return tokens
}

func containsUpper(s string) bool {
	for _, r := range s {
		if unicode.IsUpper(r) {
			return true
		}
	}
	return false
}

func containsLower(s string) bool {
	for _, r := range s {
		if unicode.IsLower(r) {
			return true
		}
	}
	return false
}

// ============================================================================
// Indexing Operations
// ============================================================================

// AddDocument indexes a file
func (idx *Index) AddDocument(path string) error {
	start := time.Now()
	idx.mu.Lock()
	defer idx.mu.Unlock()

	// Read file
	info, err := os.Stat(path)
	if err != nil {
		return err
	}

	// Skip large files
	if info.Size() > 10*1024*1024 { // 10MB
		return nil
	}

	content, err := os.ReadFile(path)
	if err != nil {
		return err
	}

	// Compute checksum
	hash := sha256.Sum256(content)
	checksum := hex.EncodeToString(hash[:8])

	// Check if already indexed with same checksum
	docID := normalizeID(path)
	if existing, ok := idx.documents[docID]; ok {
		if existing.Checksum == checksum {
			return nil // Already up to date
		}
		// Remove old postings
		idx.removeDocPostings(docID)
	}

	ext := filepath.Ext(path)
	text := string(content)
	lines := strings.Split(text, "\n")

	// Extract symbols
	symbols := extractSymbols(lines, detectLanguage(ext))

	doc := &Document{
		ID:          docID,
		Path:        path,
		Filename:    filepath.Base(path),
		Extension:   ext,
		Language:    detectLanguage(ext),
		Size:        info.Size(),
		LineCount:   len(lines),
		Checksum:    checksum,
		LastIndexed: time.Now(),
		Symbols:     symbols,
	}
	idx.documents[docID] = doc

	// Index content
	tokens := idx.tokenizer.Tokenize(text)
	lineNum := 1
	pos := 0
	for _, token := range tokens {
		if idx.stopWords[token] || len(token) < 2 {
			pos++
			continue
		}

		term, ok := idx.terms[token]
		if !ok {
			term = &Term{
				Word:     token,
				Postings: make(map[string][]Posting),
			}
			idx.terms[token] = term
		}

		term.Postings[docID] = append(term.Postings[docID], Posting{
			Position:  pos,
			Line:      lineNum,
			FieldType: "content",
		})

		if !containsDocID(term, docID) {
			term.DocFreq++
		}

		pos++
	}

	// Index symbols separately with boost
	for _, sym := range symbols {
		symTokens := idx.tokenizer.Tokenize(sym.Name)
		for _, token := range symTokens {
			term, ok := idx.terms[token]
			if !ok {
				term = &Term{
					Word:     token,
					Postings: make(map[string][]Posting),
				}
				idx.terms[token] = term
			}
			term.Postings[docID] = append(term.Postings[docID], Posting{
				Position:  0,
				Line:      sym.Line,
				FieldType: "symbol",
			})
		}
	}

	// Index filename
	fnTokens := idx.tokenizer.Tokenize(filepath.Base(path))
	for _, token := range fnTokens {
		term, ok := idx.terms[token]
		if !ok {
			term = &Term{
				Word:     token,
				Postings: make(map[string][]Posting),
			}
			idx.terms[token] = term
		}
		term.Postings[docID] = append(term.Postings[docID], Posting{
			Position:  0,
			Line:      0,
			FieldType: "filename",
		})
	}

	// Update stats
	idx.stats.DocumentCount = len(idx.documents)
	idx.stats.TermCount = len(idx.terms)
	idx.stats.TotalSize += info.Size()
	idx.stats.LastUpdated = time.Now()
	idx.stats.IndexBuildTime += time.Since(start)

	return nil
}

func containsDocID(term *Term, docID string) bool {
	_, exists := term.Postings[docID]
	return exists
}

func (idx *Index) removeDocPostings(docID string) {
	for _, term := range idx.terms {
		delete(term.Postings, docID)
		term.DocFreq = len(term.Postings)
	}
}

// ============================================================================
// Search
// ============================================================================

// SearchResult represents a single search hit
type SearchResult struct {
	Document  *Document `json:"document"`
	Score     float64   `json:"score"`
	Matches   int       `json:"matches"`
	Lines     []int     `json:"matching_lines"`
	Snippet   string    `json:"snippet,omitempty"`
}

// Search performs a full-text search
func (idx *Index) Search(query string, limit int) []SearchResult {
	idx.mu.RLock()
	defer idx.mu.RUnlock()

	tokens := idx.tokenizer.Tokenize(query)
	if len(tokens) == 0 {
		return nil
	}

	// Score each document using TF-IDF
	scores := make(map[string]float64)
	matches := make(map[string]int)
	lineHits := make(map[string]map[int]bool)

	totalDocs := float64(len(idx.documents))

	for _, token := range tokens {
		term, ok := idx.terms[token]
		if !ok {
			continue
		}

		// IDF: log(totalDocs / docFreq)
		idf := math.Log(1 + totalDocs/float64(term.DocFreq))

		for docID, postings := range term.Postings {
			// TF: frequency in document
			tf := float64(len(postings))

			// Field boost
			boost := 1.0
			for _, p := range postings {
				switch p.FieldType {
				case "symbol":
					boost = math.Max(boost, 3.0) // Symbols are most important
				case "filename":
					boost = math.Max(boost, 2.0) // Filename matches are important
				}
			}

			scores[docID] += tf * idf * boost
			matches[docID] += len(postings)

			if lineHits[docID] == nil {
				lineHits[docID] = make(map[int]bool)
			}
			for _, p := range postings {
				if p.Line > 0 {
					lineHits[docID][p.Line] = true
				}
			}
		}
	}

	// Build results
	var results []SearchResult
	for docID, score := range scores {
		doc := idx.documents[docID]
		if doc == nil {
			continue
		}

		lines := make([]int, 0)
		for line := range lineHits[docID] {
			lines = append(lines, line)
		}
		sort.Ints(lines)

		results = append(results, SearchResult{
			Document: doc,
			Score:    math.Round(score*100) / 100,
			Matches:  matches[docID],
			Lines:    lines,
		})
	}

	// Sort by score descending
	sort.Slice(results, func(i, j int) bool {
		return results[i].Score > results[j].Score
	})

	if limit > 0 && len(results) > limit {
		results = results[:limit]
	}

	return results
}

// SearchBySymbol searches only symbols
func (idx *Index) SearchBySymbol(name string) []Symbol {
	idx.mu.RLock()
	defer idx.mu.RUnlock()

	var results []Symbol
	nameLower := strings.ToLower(name)
	for _, doc := range idx.documents {
		for _, sym := range doc.Symbols {
			if strings.Contains(strings.ToLower(sym.Name), nameLower) {
				results = append(results, sym)
			}
		}
	}
	return results
}

// Stats returns index statistics
func (idx *Index) Stats() IndexStats {
	idx.mu.RLock()
	defer idx.mu.RUnlock()

	total := 0
	for _, term := range idx.terms {
		for _, postings := range term.Postings {
			total += len(postings)
		}
	}
	idx.stats.TotalPostings = total
	return idx.stats
}

// ============================================================================
// Symbol Extraction
// ============================================================================

func extractSymbols(lines []string, language string) []Symbol {
	var symbols []Symbol

	patterns := getSymbolPatterns(language)
	for lineNum, line := range lines {
		trimmed := strings.TrimSpace(line)
		for _, pattern := range patterns {
			matches := pattern.re.FindStringSubmatch(trimmed)
			if len(matches) > 1 {
				name := matches[1]
				exported := isExported(name, language)
				symbols = append(symbols, Symbol{
					Name:     name,
					Kind:     pattern.kind,
					Line:     lineNum + 1,
					Exported: exported,
				})
			}
		}
	}
	return symbols
}

type symbolPattern struct {
	re   *regexp.Regexp
	kind string
}

func getSymbolPatterns(lang string) []symbolPattern {
	switch lang {
	case "go":
		return []symbolPattern{
			{regexp.MustCompile(`^func\s+(?:\([^)]+\)\s+)?(\w+)`), "function"},
			{regexp.MustCompile(`^type\s+(\w+)\s+struct`), "struct"},
			{regexp.MustCompile(`^type\s+(\w+)\s+interface`), "interface"},
			{regexp.MustCompile(`^const\s+(\w+)`), "const"},
			{regexp.MustCompile(`^var\s+(\w+)`), "variable"},
		}
	case "python":
		return []symbolPattern{
			{regexp.MustCompile(`^(?:async\s+)?def\s+(\w+)`), "function"},
			{regexp.MustCompile(`^class\s+(\w+)`), "class"},
		}
	case "rust":
		return []symbolPattern{
			{regexp.MustCompile(`^\s*(?:pub\s+)?(?:async\s+)?fn\s+(\w+)`), "function"},
			{regexp.MustCompile(`^\s*(?:pub\s+)?struct\s+(\w+)`), "struct"},
			{regexp.MustCompile(`^\s*(?:pub\s+)?enum\s+(\w+)`), "enum"},
			{regexp.MustCompile(`^\s*(?:pub\s+)?trait\s+(\w+)`), "trait"},
		}
	case "javascript", "typescript":
		return []symbolPattern{
			{regexp.MustCompile(`^(?:export\s+)?(?:async\s+)?function\s+(\w+)`), "function"},
			{regexp.MustCompile(`^(?:export\s+)?class\s+(\w+)`), "class"},
			{regexp.MustCompile(`^(?:export\s+)?const\s+(\w+)`), "const"},
		}
	default:
		return nil
	}
}

func isExported(name string, lang string) bool {
	if len(name) == 0 {
		return false
	}
	switch lang {
	case "go":
		return unicode.IsUpper(rune(name[0]))
	case "python":
		return !strings.HasPrefix(name, "_")
	default:
		return true
	}
}

// ============================================================================
// Helpers
// ============================================================================

func normalizeID(path string) string {
	abs, _ := filepath.Abs(path)
	return strings.ReplaceAll(abs, "\\", "/")
}

var langMap = map[string]string{
	".go": "go", ".py": "python", ".rs": "rust",
	".js": "javascript", ".ts": "typescript", ".tsx": "typescript",
	".lua": "lua", ".zig": "zig", ".sql": "sql",
	".rb": "ruby", ".java": "java", ".c": "c", ".cpp": "cpp",
	".cs": "csharp", ".swift": "swift", ".kt": "kotlin",
}

func detectLanguage(ext string) string {
	if lang, ok := langMap[ext]; ok {
		return lang
	}
	return "unknown"
}

// FormatReport generates a human-readable index report
func FormatReport(stats IndexStats) string {
	var sb strings.Builder
	sb.WriteString("═══════════════════════════════════════════\n")
	sb.WriteString("         AXAR SEARCH INDEX REPORT\n")
	sb.WriteString("═══════════════════════════════════════════\n\n")
	sb.WriteString(fmt.Sprintf("  Documents: %d\n", stats.DocumentCount))
	sb.WriteString(fmt.Sprintf("  Terms:     %d\n", stats.TermCount))
	sb.WriteString(fmt.Sprintf("  Postings:  %d\n", stats.TotalPostings))
	sb.WriteString(fmt.Sprintf("  Size:      %s\n", humanSize(stats.TotalSize)))
	sb.WriteString(fmt.Sprintf("  Built In:  %s\n", stats.IndexBuildTime))
	sb.WriteString("═══════════════════════════════════════════\n")
	return sb.String()
}

func humanSize(bytes int64) string {
	if bytes >= 1<<30 {
		return fmt.Sprintf("%.1f GB", float64(bytes)/(1<<30))
	} else if bytes >= 1<<20 {
		return fmt.Sprintf("%.1f MB", float64(bytes)/(1<<20))
	} else if bytes >= 1<<10 {
		return fmt.Sprintf("%.1f KB", float64(bytes)/(1<<10))
	}
	return fmt.Sprintf("%d B", bytes)
}

// Ensure io and sort are used
var _ = io.EOF
var _ = sort.Ints

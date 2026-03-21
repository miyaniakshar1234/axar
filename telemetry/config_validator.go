// ============================================================================
// AXAR Go Config Validator — Schema-based configuration validation
// From PRD.md: "Type-safe configuration with validation and defaults"
// the character of your code. the character of you.
// ============================================================================

package telemetry

import (
	"fmt"
	"regexp"
	"strings"
	"sync"
)

// ============================================================================
// Validation Types
// ============================================================================

type FieldType int

const (
	FieldString  FieldType = iota
	FieldInt
	FieldFloat
	FieldBool
	FieldList
	FieldMap
	FieldEnum
	FieldPort
	FieldURL
	FieldEmail
	FieldPath
	FieldDuration
)

func (f FieldType) String() string {
	names := [...]string{"string","int","float","bool","list","map","enum","port","url","email","path","duration"}
	if int(f) < len(names) { return names[f] }
	return "unknown"
}

// ============================================================================
// Validation Error
// ============================================================================

type ValidationSeverity int

const (
	SeverityError   ValidationSeverity = iota
	SeverityWarning
	SeverityInfo
)

func (s ValidationSeverity) String() string {
	names := [...]string{"error", "warning", "info"}
	if int(s) < len(names) { return names[s] }
	return "unknown"
}

func (s ValidationSeverity) Emoji() string {
	emojis := [...]string{"🔴", "🟡", "🔵"}
	if int(s) < len(emojis) { return emojis[s] }
	return "⚪"
}

type ValidationError struct {
	Field    string
	Message  string
	Severity ValidationSeverity
	Value    interface{}
	Expected string
}

func (e ValidationError) String() string {
	return fmt.Sprintf("%s %s: %s", e.Severity.Emoji(), e.Field, e.Message)
}

// ============================================================================
// Field Schema
// ============================================================================

type FieldSchema struct {
	Name        string
	Type        FieldType
	Required    bool
	Default     interface{}
	Description string
	EnumValues  []string
	Pattern     string
	MinLen      int
	MaxLen      int
	MinVal      float64
	MaxVal      float64
	Deprecated  bool
	DeprecatedMsg string
	Validators  []func(interface{}) *ValidationError
}

// ============================================================================
// Config Schema
// ============================================================================

type ConfigSchema struct {
	Name     string
	Version  string
	Fields   map[string]*FieldSchema
	Sections map[string]*ConfigSchema
}

func NewConfigSchema(name, version string) *ConfigSchema {
	return &ConfigSchema{
		Name:     name,
		Version:  version,
		Fields:   make(map[string]*FieldSchema),
		Sections: make(map[string]*ConfigSchema),
	}
}

func (cs *ConfigSchema) AddField(f *FieldSchema) *ConfigSchema {
	cs.Fields[f.Name] = f
	return cs
}

func (cs *ConfigSchema) AddSection(name string, section *ConfigSchema) *ConfigSchema {
	cs.Sections[name] = section
	return cs
}

// ============================================================================
// Config Validator
// ============================================================================

type ConfigValidator struct {
	mu            sync.RWMutex
	schema        *ConfigSchema
	errors        []ValidationError
	warnings      []ValidationError
	validated     int
	emailPattern  *regexp.Regexp
	urlPattern    *regexp.Regexp
}

func NewConfigValidator(schema *ConfigSchema) *ConfigValidator {
	return &ConfigValidator{
		schema:       schema,
		errors:       make([]ValidationError, 0),
		warnings:     make([]ValidationError, 0),
		emailPattern: regexp.MustCompile(`^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$`),
		urlPattern:   regexp.MustCompile(`^https?://[^\s]+$`),
	}
}

func (cv *ConfigValidator) Validate(config map[string]interface{}) []ValidationError {
	cv.mu.Lock()
	defer cv.mu.Unlock()

	cv.errors = cv.errors[:0]
	cv.warnings = cv.warnings[:0]
	cv.validated++

	cv.validateSection("", cv.schema, config)

	result := make([]ValidationError, 0, len(cv.errors)+len(cv.warnings))
	result = append(result, cv.errors...)
	result = append(result, cv.warnings...)
	return result
}

func (cv *ConfigValidator) validateSection(prefix string, schema *ConfigSchema, config map[string]interface{}) {
	// Check required fields
	for name, field := range schema.Fields {
		fullName := name
		if prefix != "" { fullName = prefix + "." + name }

		value, exists := config[name]

		if field.Deprecated {
			if exists {
				msg := fmt.Sprintf("Field is deprecated")
				if field.DeprecatedMsg != "" {
					msg = field.DeprecatedMsg
				}
				cv.addWarning(fullName, msg, value)
			}
		}

		if field.Required && !exists {
			cv.addError(fullName, "Required field is missing", nil, field.Type.String())
			continue
		}

		if !exists { continue }

		cv.validateField(fullName, field, value)
	}

	// Check for unknown fields
	for key := range config {
		if _, ok := schema.Fields[key]; !ok {
			if _, ok := schema.Sections[key]; !ok {
				fullName := key
				if prefix != "" { fullName = prefix + "." + key }
				cv.addWarning(fullName, "Unknown configuration field", config[key])
			}
		}
	}

	// Validate sections
	for name, section := range schema.Sections {
		fullName := name
		if prefix != "" { fullName = prefix + "." + name }

		if sectionMap, ok := config[name].(map[string]interface{}); ok {
			cv.validateSection(fullName, section, sectionMap)
		}
	}
}

func (cv *ConfigValidator) validateField(name string, field *FieldSchema, value interface{}) {
	switch field.Type {
	case FieldString:
		s, ok := value.(string)
		if !ok {
			cv.addError(name, "Expected string", value, "string")
			return
		}
		if field.MinLen > 0 && len(s) < field.MinLen {
			cv.addError(name, fmt.Sprintf("Must be at least %d characters", field.MinLen), value, "")
		}
		if field.MaxLen > 0 && len(s) > field.MaxLen {
			cv.addError(name, fmt.Sprintf("Must not exceed %d characters", field.MaxLen), value, "")
		}
		if field.Pattern != "" {
			re := regexp.MustCompile(field.Pattern)
			if !re.MatchString(s) {
				cv.addError(name, "Does not match pattern: "+field.Pattern, value, "")
			}
		}

	case FieldInt:
		var n float64
		switch v := value.(type) {
		case int: n = float64(v)
		case float64: n = v
		default:
			cv.addError(name, "Expected integer", value, "int")
			return
		}
		if field.MinVal != 0 && n < field.MinVal {
			cv.addError(name, fmt.Sprintf("Must be >= %.0f", field.MinVal), value, "")
		}
		if field.MaxVal != 0 && n > field.MaxVal {
			cv.addError(name, fmt.Sprintf("Must be <= %.0f", field.MaxVal), value, "")
		}

	case FieldBool:
		if _, ok := value.(bool); !ok {
			cv.addError(name, "Expected boolean", value, "bool")
		}

	case FieldEnum:
		s, ok := value.(string)
		if !ok {
			cv.addError(name, "Expected string for enum", value, "enum")
			return
		}
		found := false
		for _, v := range field.EnumValues {
			if v == s { found = true; break }
		}
		if !found {
			cv.addError(name, "Invalid value. Allowed: "+strings.Join(field.EnumValues, ", "), value, "")
		}

	case FieldPort:
		var n float64
		switch v := value.(type) {
		case int: n = float64(v)
		case float64: n = v
		default:
			cv.addError(name, "Expected port number", value, "port")
			return
		}
		if n < 1 || n > 65535 {
			cv.addError(name, "Port must be 1-65535", value, "1-65535")
		}

	case FieldURL:
		s, ok := value.(string)
		if !ok {
			cv.addError(name, "Expected URL string", value, "url")
			return
		}
		if !cv.urlPattern.MatchString(s) {
			cv.addError(name, "Invalid URL format", value, "http(s)://...")
		}

	case FieldEmail:
		s, ok := value.(string)
		if !ok {
			cv.addError(name, "Expected email string", value, "email")
			return
		}
		if !cv.emailPattern.MatchString(s) {
			cv.addError(name, "Invalid email format", value, "user@domain.com")
		}
	}

	// Custom validators
	for _, validator := range field.Validators {
		if err := validator(value); err != nil {
			err.Field = name
			cv.errors = append(cv.errors, *err)
		}
	}
}

func (cv *ConfigValidator) addError(field, message string, value interface{}, expected string) {
	cv.errors = append(cv.errors, ValidationError{
		Field: field, Message: message, Severity: SeverityError,
		Value: value, Expected: expected,
	})
}

func (cv *ConfigValidator) addWarning(field, message string, value interface{}) {
	cv.warnings = append(cv.warnings, ValidationError{
		Field: field, Message: message, Severity: SeverityWarning, Value: value,
	})
}

func (cv *ConfigValidator) IsValid(config map[string]interface{}) bool {
	errors := cv.Validate(config)
	for _, e := range errors {
		if e.Severity == SeverityError { return false }
	}
	return true
}

func (cv *ConfigValidator) ErrorCount() int {
	return len(cv.errors)
}

func (cv *ConfigValidator) WarningCount() int {
	return len(cv.warnings)
}

func FormatValidationReport(cv *ConfigValidator, config map[string]interface{}) string {
	results := cv.Validate(config)
	var sb strings.Builder
	sb.WriteString(strings.Repeat("═", 50) + "\n")
	sb.WriteString("       AXAR CONFIG VALIDATION REPORT\n")
	sb.WriteString(strings.Repeat("═", 50) + "\n\n")

	sb.WriteString(fmt.Sprintf("  Schema:   %s v%s\n", cv.schema.Name, cv.schema.Version))
	sb.WriteString(fmt.Sprintf("  Fields:   %d defined\n", len(cv.schema.Fields)))
	sb.WriteString(fmt.Sprintf("  Errors:   %d\n", cv.ErrorCount()))
	sb.WriteString(fmt.Sprintf("  Warnings: %d\n\n", cv.WarningCount()))

	if len(results) == 0 {
		sb.WriteString("  ✅ Configuration is valid!\n")
	} else {
		for _, r := range results {
			sb.WriteString(fmt.Sprintf("  %s\n", r))
		}
	}

	grade := "🟢 Valid"
	if cv.ErrorCount() > 0 { grade = "🔴 Invalid" }
	if cv.ErrorCount() == 0 && cv.WarningCount() > 0 { grade = "🟡 Valid with warnings" }
	sb.WriteString(fmt.Sprintf("\n  Result: %s\n", grade))
	sb.WriteString(strings.Repeat("═", 50) + "\n")
	return sb.String()
}

// ============================================================================
// AXAR Rust Template Engine — Dynamic template rendering system
// From PRD.md: "Template engine for reports, cards, and exports"
// the character of your code. the character of you.
// ============================================================================

use std::collections::HashMap;
use std::fmt;

// ============================================================================
// Template Token Types
// ============================================================================

#[derive(Debug, Clone, PartialEq)]
pub enum TokenKind {
    Text(String),
    Variable(String),          // {{ var }}
    IfStart(String),           // {% if expr %}
    IfElse,                    // {% else %}
    IfEnd,                     // {% endif %}
    ForStart(String, String),  // {% for item in list %}
    ForEnd,                    // {% endfor %}
    Include(String),           // {% include "file" %}
    Comment(String),           // {# comment #}
    Filter(String, String),    // {{ var | filter }}
    RawStart,                  // {% raw %}
    RawEnd,                    // {% endraw %}
}

#[derive(Debug, Clone)]
pub struct Token {
    pub kind: TokenKind,
    pub line: usize,
    pub col: usize,
}

// ============================================================================
// Template Value
// ============================================================================

#[derive(Debug, Clone)]
pub enum Value {
    Null,
    Bool(bool),
    Int(i64),
    Float(f64),
    Str(String),
    List(Vec<Value>),
    Map(HashMap<String, Value>),
}

impl Value {
    pub fn is_truthy(&self) -> bool {
        match self {
            Value::Null => false,
            Value::Bool(b) => *b,
            Value::Int(i) => *i != 0,
            Value::Float(f) => *f != 0.0,
            Value::Str(s) => !s.is_empty(),
            Value::List(l) => !l.is_empty(),
            Value::Map(m) => !m.is_empty(),
        }
    }

    pub fn as_str(&self) -> String {
        match self {
            Value::Null => "null".to_string(),
            Value::Bool(b) => b.to_string(),
            Value::Int(i) => i.to_string(),
            Value::Float(f) => format!("{:.2}", f),
            Value::Str(s) => s.clone(),
            Value::List(l) => format!("[{}]", l.iter().map(|v| v.as_str()).collect::<Vec<_>>().join(", ")),
            Value::Map(_) => "[Object]".to_string(),
        }
    }

    pub fn as_list(&self) -> Vec<Value> {
        match self {
            Value::List(l) => l.clone(),
            _ => vec![],
        }
    }

    pub fn get(&self, key: &str) -> Value {
        match self {
            Value::Map(m) => m.get(key).cloned().unwrap_or(Value::Null),
            _ => Value::Null,
        }
    }

    pub fn len(&self) -> usize {
        match self {
            Value::Str(s) => s.len(),
            Value::List(l) => l.len(),
            Value::Map(m) => m.len(),
            _ => 0,
        }
    }
}

impl fmt::Display for Value {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{}", self.as_str())
    }
}

impl From<&str> for Value {
    fn from(s: &str) -> Self { Value::Str(s.to_string()) }
}

impl From<String> for Value {
    fn from(s: String) -> Self { Value::Str(s) }
}

impl From<i64> for Value {
    fn from(i: i64) -> Self { Value::Int(i) }
}

impl From<f64> for Value {
    fn from(f: f64) -> Self { Value::Float(f) }
}

impl From<bool> for Value {
    fn from(b: bool) -> Self { Value::Bool(b) }
}

impl<T: Into<Value>> From<Vec<T>> for Value {
    fn from(v: Vec<T>) -> Self {
        Value::List(v.into_iter().map(|x| x.into()).collect())
    }
}

// ============================================================================
// Context — Template variable scope
// ============================================================================

pub struct Context {
    scopes: Vec<HashMap<String, Value>>,
}

impl Context {
    pub fn new() -> Self {
        Context {
            scopes: vec![HashMap::new()],
        }
    }

    pub fn set(&mut self, key: &str, value: Value) {
        if let Some(scope) = self.scopes.last_mut() {
            scope.insert(key.to_string(), value);
        }
    }

    pub fn get(&self, key: &str) -> Value {
        // Support dotted access: "user.name"
        let parts: Vec<&str> = key.split('.').collect();

        for scope in self.scopes.iter().rev() {
            if let Some(value) = scope.get(parts[0]) {
                if parts.len() == 1 {
                    return value.clone();
                }
                // Nested access
                let mut current = value.clone();
                for part in &parts[1..] {
                    current = current.get(part);
                }
                return current;
            }
        }
        Value::Null
    }

    pub fn push_scope(&mut self) {
        self.scopes.push(HashMap::new());
    }

    pub fn pop_scope(&mut self) {
        if self.scopes.len() > 1 {
            self.scopes.pop();
        }
    }

    pub fn has(&self, key: &str) -> bool {
        !matches!(self.get(key), Value::Null)
    }
}

impl Default for Context {
    fn default() -> Self { Self::new() }
}

// ============================================================================
// Filters — Transform template values
// ============================================================================

pub type FilterFn = fn(&Value) -> Value;

pub fn get_builtin_filters() -> HashMap<String, FilterFn> {
    let mut filters: HashMap<String, FilterFn> = HashMap::new();

    filters.insert("upper".to_string(), |v| Value::Str(v.as_str().to_uppercase()));
    filters.insert("lower".to_string(), |v| Value::Str(v.as_str().to_lowercase()));
    filters.insert("trim".to_string(), |v| Value::Str(v.as_str().trim().to_string()));
    filters.insert("length".to_string(), |v| Value::Int(v.len() as i64));
    filters.insert("reverse".to_string(), |v| Value::Str(v.as_str().chars().rev().collect()));
    filters.insert("capitalize".to_string(), |v| {
        let s = v.as_str();
        let mut chars = s.chars();
        match chars.next() {
            None => Value::Str(String::new()),
            Some(c) => Value::Str(format!("{}{}", c.to_uppercase(), chars.as_str())),
        }
    });
    filters.insert("title".to_string(), |v| {
        Value::Str(v.as_str().split_whitespace()
            .map(|word| {
                let mut chars = word.chars();
                match chars.next() {
                    None => String::new(),
                    Some(c) => format!("{}{}", c.to_uppercase(), chars.as_str().to_lowercase()),
                }
            })
            .collect::<Vec<_>>()
            .join(" "))
    });
    filters.insert("default".to_string(), |v| {
        if v.is_truthy() { v.clone() } else { Value::Str("".to_string()) }
    });
    filters.insert("first".to_string(), |v| {
        match v {
            Value::List(l) => l.first().cloned().unwrap_or(Value::Null),
            Value::Str(s) => Value::Str(s.chars().next().map(|c| c.to_string()).unwrap_or_default()),
            _ => Value::Null,
        }
    });
    filters.insert("last".to_string(), |v| {
        match v {
            Value::List(l) => l.last().cloned().unwrap_or(Value::Null),
            Value::Str(s) => Value::Str(s.chars().last().map(|c| c.to_string()).unwrap_or_default()),
            _ => Value::Null,
        }
    });
    filters.insert("join".to_string(), |v| {
        match v {
            Value::List(l) => Value::Str(l.iter().map(|x| x.as_str()).collect::<Vec<_>>().join(", ")),
            _ => v.clone(),
        }
    });
    filters.insert("sort".to_string(), |v| {
        match v {
            Value::List(l) => {
                let mut sorted = l.clone();
                sorted.sort_by(|a, b| a.as_str().cmp(&b.as_str()));
                Value::List(sorted)
            }
            _ => v.clone(),
        }
    });
    filters.insert("unique".to_string(), |v| {
        match v {
            Value::List(l) => {
                let mut seen = std::collections::HashSet::new();
                let unique: Vec<Value> = l.iter()
                    .filter(|item| seen.insert(item.as_str()))
                    .cloned()
                    .collect();
                Value::List(unique)
            }
            _ => v.clone(),
        }
    });
    filters.insert("abs".to_string(), |v| {
        match v {
            Value::Int(i) => Value::Int(i.abs()),
            Value::Float(f) => Value::Float(f.abs()),
            _ => v.clone(),
        }
    });
    filters.insert("replace".to_string(), |v| {
        // Simple replacement - replaces underscores with spaces
        Value::Str(v.as_str().replace('_', " "))
    });
    filters.insert("truncate".to_string(), |v| {
        let s = v.as_str();
        if s.len() > 50 {
            Value::Str(format!("{}...", &s[..50]))
        } else {
            Value::Str(s)
        }
    });
    filters.insert("escape_html".to_string(), |v| {
        Value::Str(v.as_str()
            .replace('&', "&amp;")
            .replace('<', "&lt;")
            .replace('>', "&gt;")
            .replace('"', "&quot;")
            .replace('\'', "&#39;"))
    });
    filters.insert("slug".to_string(), |v| {
        let s = v.as_str().to_lowercase();
        let slug: String = s.chars()
            .map(|c| if c.is_alphanumeric() || c == '-' { c } else { '-' })
            .collect();
        Value::Str(slug.trim_matches('-').to_string())
    });

    filters
}

// ============================================================================
// Lexer — Tokenize template source
// ============================================================================

pub fn tokenize(source: &str) -> Vec<Token> {
    let mut tokens = Vec::new();
    let chars: Vec<char> = source.chars().collect();
    let mut i = 0;
    let mut line = 1;
    let mut col = 1;
    let mut text_buf = String::new();

    while i < chars.len() {
        // Check for template tags
        if i + 1 < chars.len() {
            let two = format!("{}{}", chars[i], chars[i + 1]);

            if two == "{{" {
                // Variable tag
                if !text_buf.is_empty() {
                    tokens.push(Token { kind: TokenKind::Text(text_buf.clone()), line, col });
                    text_buf.clear();
                }
                let end = find_closing(source, i + 2, "}}");
                let content = source[i + 2..end].trim().to_string();

                if content.contains('|') {
                    let parts: Vec<&str> = content.splitn(2, '|').collect();
                    tokens.push(Token {
                        kind: TokenKind::Filter(parts[0].trim().to_string(), parts[1].trim().to_string()),
                        line, col,
                    });
                } else {
                    tokens.push(Token { kind: TokenKind::Variable(content), line, col });
                }
                i = end + 2;
                continue;
            }

            if two == "{%" {
                if !text_buf.is_empty() {
                    tokens.push(Token { kind: TokenKind::Text(text_buf.clone()), line, col });
                    text_buf.clear();
                }
                let end = find_closing(source, i + 2, "%}");
                let content = source[i + 2..end].trim().to_string();
                let token = parse_block_tag(&content, line, col);
                tokens.push(token);
                i = end + 2;
                continue;
            }

            if two == "{#" {
                if !text_buf.is_empty() {
                    tokens.push(Token { kind: TokenKind::Text(text_buf.clone()), line, col });
                    text_buf.clear();
                }
                let end = find_closing(source, i + 2, "#}");
                let content = source[i + 2..end].trim().to_string();
                tokens.push(Token { kind: TokenKind::Comment(content), line, col });
                i = end + 2;
                continue;
            }
        }

        if chars[i] == '\n' {
            line += 1;
            col = 1;
        } else {
            col += 1;
        }
        text_buf.push(chars[i]);
        i += 1;
    }

    if !text_buf.is_empty() {
        tokens.push(Token { kind: TokenKind::Text(text_buf), line, col });
    }

    tokens
}

fn find_closing(source: &str, start: usize, closing: &str) -> usize {
    source[start..].find(closing).map(|p| start + p).unwrap_or(source.len())
}

fn parse_block_tag(content: &str, line: usize, col: usize) -> Token {
    let parts: Vec<&str> = content.split_whitespace().collect();
    let kind = match parts.first().copied() {
        Some("if") => TokenKind::IfStart(parts[1..].join(" ")),
        Some("else") => TokenKind::IfElse,
        Some("endif") => TokenKind::IfEnd,
        Some("for") => {
            let var = parts.get(1).unwrap_or(&"item").to_string();
            let list = parts.get(3).unwrap_or(&"items").to_string();
            TokenKind::ForStart(var, list)
        }
        Some("endfor") => TokenKind::ForEnd,
        Some("include") => {
            let name = parts.get(1).unwrap_or(&"").trim_matches('"').to_string();
            TokenKind::Include(name)
        }
        Some("raw") => TokenKind::RawStart,
        Some("endraw") => TokenKind::RawEnd,
        _ => TokenKind::Text(content.to_string()),
    };
    Token { kind, line, col }
}

// ============================================================================
// Template Engine — Render templates with context
// ============================================================================

pub struct Engine {
    filters: HashMap<String, FilterFn>,
    templates: HashMap<String, String>,  // Named templates for includes
}

impl Engine {
    pub fn new() -> Self {
        Engine {
            filters: get_builtin_filters(),
            templates: HashMap::new(),
        }
    }

    pub fn register_filter(&mut self, name: &str, filter: FilterFn) {
        self.filters.insert(name.to_string(), filter);
    }

    pub fn register_template(&mut self, name: &str, source: &str) {
        self.templates.insert(name.to_string(), source.to_string());
    }

    pub fn render(&self, source: &str, context: &Context) -> Result<String, TemplateError> {
        let tokens = tokenize(source);
        self.render_tokens(&tokens, context, 0).map(|(output, _)| output)
    }

    fn render_tokens(
        &self,
        tokens: &[Token],
        context: &Context,
        start: usize,
    ) -> Result<(String, usize), TemplateError> {
        let mut output = String::new();
        let mut i = start;

        while i < tokens.len() {
            match &tokens[i].kind {
                TokenKind::Text(text) => {
                    output.push_str(text);
                    i += 1;
                }
                TokenKind::Variable(name) => {
                    let value = context.get(name);
                    output.push_str(&value.as_str());
                    i += 1;
                }
                TokenKind::Filter(var, filter_name) => {
                    let value = context.get(var);
                    if let Some(filter) = self.filters.get(filter_name) {
                        output.push_str(&filter(&value).as_str());
                    } else {
                        output.push_str(&value.as_str());
                    }
                    i += 1;
                }
                TokenKind::IfStart(expr) => {
                    let value = context.get(expr);
                    let (body, end) = self.render_if(tokens, context, i + 1, value.is_truthy())?;
                    output.push_str(&body);
                    i = end;
                }
                TokenKind::ForStart(var, list) => {
                    let items = context.get(list);
                    let (body, end) = self.render_for(tokens, context, i + 1, var, &items)?;
                    output.push_str(&body);
                    i = end;
                }
                TokenKind::Include(name) => {
                    if let Some(template) = self.templates.get(name) {
                        let rendered = self.render(template, context)?;
                        output.push_str(&rendered);
                    }
                    i += 1;
                }
                TokenKind::Comment(_) => {
                    i += 1; // Skip comments
                }
                _ => {
                    i += 1;
                }
            }
        }

        Ok((output, i))
    }

    fn render_if(
        &self,
        tokens: &[Token],
        context: &Context,
        start: usize,
        condition: bool,
    ) -> Result<(String, usize), TemplateError> {
        let mut true_body = String::new();
        let mut false_body = String::new();
        let mut in_else = false;
        let mut i = start;
        let mut depth = 1;

        while i < tokens.len() {
            match &tokens[i].kind {
                TokenKind::IfStart(_) => {
                    depth += 1;
                    if depth > 1 {
                        if in_else { false_body.push_str(&self.render_token_text(tokens, context, i)?); }
                        else { true_body.push_str(&self.render_token_text(tokens, context, i)?); }
                    }
                }
                TokenKind::IfElse if depth == 1 => {
                    in_else = true;
                }
                TokenKind::IfEnd => {
                    depth -= 1;
                    if depth == 0 {
                        return Ok((if condition { true_body } else { false_body }, i + 1));
                    }
                }
                _ => {
                    if !in_else && condition {
                        true_body.push_str(&self.render_token_text(tokens, context, i)?);
                    } else if in_else && !condition {
                        false_body.push_str(&self.render_token_text(tokens, context, i)?);
                    }
                }
            }
            i += 1;
        }

        Ok((if condition { true_body } else { false_body }, i))
    }

    fn render_for(
        &self,
        tokens: &[Token],
        context: &Context,
        start: usize,
        var_name: &str,
        items: &Value,
    ) -> Result<(String, usize), TemplateError> {
        // Find {% endfor %}
        let mut end = start;
        let mut depth = 1;
        while end < tokens.len() {
            match &tokens[end].kind {
                TokenKind::ForStart(_, _) => depth += 1,
                TokenKind::ForEnd => {
                    depth -= 1;
                    if depth == 0 { break; }
                }
                _ => {}
            }
            end += 1;
        }

        let body_tokens = &tokens[start..end];
        let list = items.as_list();
        let mut output = String::new();

        for (idx, item) in list.iter().enumerate() {
            let mut local_ctx = Context::new();
            // Copy parent scope variables
            for scope in &context.scopes {
                for (k, v) in scope {
                    local_ctx.set(k, v.clone());
                }
            }
            local_ctx.set(var_name, item.clone());
            local_ctx.set("loop.index", Value::Int(idx as i64));
            local_ctx.set("loop.index1", Value::Int((idx + 1) as i64));
            local_ctx.set("loop.first", Value::Bool(idx == 0));
            local_ctx.set("loop.last", Value::Bool(idx == list.len() - 1));
            local_ctx.set("loop.length", Value::Int(list.len() as i64));

            let (rendered, _) = self.render_tokens(body_tokens, &local_ctx, 0)?;
            output.push_str(&rendered);
        }

        Ok((output, end + 1))
    }

    fn render_token_text(&self, tokens: &[Token], context: &Context, idx: usize) -> Result<String, TemplateError> {
        match &tokens[idx].kind {
            TokenKind::Text(t) => Ok(t.clone()),
            TokenKind::Variable(name) => Ok(context.get(name).as_str()),
            TokenKind::Filter(var, filter) => {
                let value = context.get(var);
                if let Some(f) = self.filters.get(filter) {
                    Ok(f(&value).as_str())
                } else {
                    Ok(value.as_str())
                }
            }
            _ => Ok(String::new()),
        }
    }
}

impl Default for Engine {
    fn default() -> Self { Self::new() }
}

// ============================================================================
// Template Error
// ============================================================================

#[derive(Debug)]
pub struct TemplateError {
    pub message: String,
    pub line: usize,
}

impl fmt::Display for TemplateError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "Template error at line {}: {}", self.line, self.message)
    }
}

// ============================================================================
// Tests
// ============================================================================

#[cfg(test)]
mod tests {
    use super::*;

    fn engine() -> Engine { Engine::new() }
    fn ctx() -> Context { Context::new() }

    #[test]
    fn test_plain_text() {
        let result = engine().render("Hello, World!", &ctx()).unwrap();
        assert_eq!(result, "Hello, World!");
    }

    #[test]
    fn test_variable() {
        let mut c = ctx();
        c.set("name", Value::Str("AXAR".to_string()));
        let result = engine().render("Hello, {{ name }}!", &c).unwrap();
        assert_eq!(result, "Hello, AXAR!");
    }

    #[test]
    fn test_if_true() {
        let mut c = ctx();
        c.set("show", Value::Bool(true));
        let result = engine().render("{% if show %}visible{% endif %}", &c).unwrap();
        assert_eq!(result, "visible");
    }

    #[test]
    fn test_if_false() {
        let mut c = ctx();
        c.set("show", Value::Bool(false));
        let result = engine().render("{% if show %}visible{% endif %}", &c).unwrap();
        assert_eq!(result, "");
    }

    #[test]
    fn test_if_else() {
        let mut c = ctx();
        c.set("show", Value::Bool(false));
        let result = engine().render("{% if show %}yes{% else %}no{% endif %}", &c).unwrap();
        assert_eq!(result, "no");
    }

    #[test]
    fn test_for_loop() {
        let mut c = ctx();
        c.set("items", Value::List(vec![Value::from("a"), Value::from("b"), Value::from("c")]));
        let result = engine().render("{% for item in items %}{{ item }} {% endfor %}", &c).unwrap();
        assert_eq!(result, "a b c ");
    }

    #[test]
    fn test_filter_upper() {
        let mut c = ctx();
        c.set("name", Value::from("axar"));
        let result = engine().render("{{ name | upper }}", &c).unwrap();
        assert_eq!(result, "AXAR");
    }

    #[test]
    fn test_filter_lower() {
        let mut c = ctx();
        c.set("name", Value::from("AXAR"));
        let result = engine().render("{{ name | lower }}", &c).unwrap();
        assert_eq!(result, "axar");
    }

    #[test]
    fn test_value_types() {
        assert!(Value::Bool(true).is_truthy());
        assert!(!Value::Bool(false).is_truthy());
        assert!(Value::Int(1).is_truthy());
        assert!(!Value::Int(0).is_truthy());
        assert!(!Value::Null.is_truthy());
        assert!(Value::Str("hello".to_string()).is_truthy());
        assert!(!Value::Str(String::new()).is_truthy());
    }

    #[test]
    fn test_context_scoping() {
        let mut c = ctx();
        c.set("x", Value::Int(1));
        c.push_scope();
        c.set("y", Value::Int(2));
        assert!(c.has("x"));
        assert!(c.has("y"));
        c.pop_scope();
        assert!(c.has("x"));
        assert!(!c.has("y"));
    }

    #[test]
    fn test_comment() {
        let result = engine().render("before{# comment #}after", &ctx()).unwrap();
        assert_eq!(result, "beforeafter");
    }

    #[test]
    fn test_value_conversions() {
        let v: Value = "hello".into();
        assert_eq!(v.as_str(), "hello");
        let v2: Value = 42_i64.into();
        assert_eq!(v2.as_str(), "42");
        let v3: Value = true.into();
        assert_eq!(v3.as_str(), "true");
    }

    #[test]
    fn test_filter_length() {
        let mut c = ctx();
        c.set("name", Value::from("axar"));
        let result = engine().render("{{ name | length }}", &c).unwrap();
        assert_eq!(result, "4");
    }

    #[test]
    fn test_escape_html() {
        let filters = get_builtin_filters();
        let input = Value::Str("<div class=\"test\">A & B</div>".to_string());
        let result = filters["escape_html"](&input);
        assert!(result.as_str().contains("&lt;"));
        assert!(result.as_str().contains("&amp;"));
    }
}

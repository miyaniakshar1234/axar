use tree_sitter::{Parser, Query, QueryCursor, Language};
use std::collections::HashMap;

pub struct PolyglotAstEngine {
    parsers: HashMap<&'static str, Language>,
    queries: HashMap<&'static str, String>,
}

impl PolyglotAstEngine {
    pub fn new() -> Self {
        let mut parsers = HashMap::new();
        let mut queries = HashMap::new();

        // 1. Rust Integration
        parsers.insert("rs", tree_sitter_rust::language());
        queries.insert("rs", "(function_item name: (identifier) @name)".to_string());

        // 2. JavaScript / TypeScript Integration
        parsers.insert("js", tree_sitter_javascript::language());
        queries.insert("js", "(lexical_declaration (variable_declarator name: (identifier) @name))".to_string());
        
        // Typescript uses tsx language binding usually
        parsers.insert("ts", tree_sitter_typescript::language_typescript());
        queries.insert("ts", "(lexical_declaration (variable_declarator name: (identifier) @name))".to_string());

        // 3. Python Integration
        parsers.insert("py", tree_sitter_python::language());
        queries.insert("py", "(function_definition name: (identifier) @name)".to_string());

        // 4. Go Integration
        parsers.insert("go", tree_sitter_go::language());
        queries.insert("go", "(method_declaration name: (field_identifier) @name)".to_string());

        // 5. C/C++ Integration
        parsers.insert("c", tree_sitter_c::language());
        queries.insert("c", "(function_declarator declarator: (identifier) @name)".to_string());

        parsers.insert("cpp", tree_sitter_cpp::language());
        queries.insert("cpp", "(function_declarator declarator: (identifier) @name)".to_string());

        // 6. Java Integration
        parsers.insert("java", tree_sitter_java::language());
        queries.insert("java", "(method_declaration name: (identifier) @name)".to_string());

        Self { parsers, queries }
    }

    /// Dynamically parses a file payload based on its strict file extension rules
    pub fn extract_ast_signatures(&self, extension: &str, source_code: &[u8]) -> Result<Vec<String>, String> {
        let language = self.parsers.get(extension).ok_or("Unsupported AST language extension")?;
        let query_source = self.queries.get(extension).unwrap();

        let mut parser = Parser::new();
        parser.set_language(*language).map_err(|e| e.to_string())?;

        let tree = parser.parse(source_code, None).ok_or("Failed to parse AST tree")?;
        let query = Query::new(*language, query_source).map_err(|e| e.to_string())?;
        
        let mut cursor = QueryCursor::new();
        let matches = cursor.matches(&query, tree.root_node(), source_code);

        let mut signatures = Vec::new();
        for m in matches {
            for capture in m.captures {
                if let Ok(text) = capture.node.utf8_text(source_code) {
                    signatures.push(text.to_string());
                }
            }
        }

        Ok(signatures)
    }
}

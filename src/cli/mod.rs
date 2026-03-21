// ============================================================================
// AXAR Rust CLI Framework — Command-line interface argument parser and dispatcher
// From PRD.md: "Complete CLI interface for all AXAR operations"
// the character of your code. the character of you.
// ============================================================================

use std::collections::HashMap;
use std::fmt;

// ============================================================================
// Argument Types
// ============================================================================

#[derive(Debug, Clone, PartialEq)]
pub enum ArgType {
    String,
    Integer,
    Float,
    Boolean,
    Flag,
    List,
    Path,
    Enum(Vec<String>),
}

#[derive(Debug, Clone)]
pub enum ArgValue {
    None,
    Str(String),
    Int(i64),
    Float(f64),
    Bool(bool),
    List(Vec<String>),
}

impl ArgValue {
    pub fn as_str(&self) -> Option<&str> {
        match self { ArgValue::Str(s) => Some(s), _ => None }
    }
    pub fn as_int(&self) -> Option<i64> {
        match self { ArgValue::Int(i) => Some(*i), _ => None }
    }
    pub fn as_float(&self) -> Option<f64> {
        match self { ArgValue::Float(f) => Some(*f), _ => None }
    }
    pub fn as_bool(&self) -> bool {
        match self { ArgValue::Bool(b) => *b, ArgValue::None => false, _ => true }
    }
    pub fn as_list(&self) -> Vec<String> {
        match self { ArgValue::List(l) => l.clone(), ArgValue::Str(s) => vec![s.clone()], _ => vec![] }
    }
    pub fn is_none(&self) -> bool {
        matches!(self, ArgValue::None)
    }
}

impl fmt::Display for ArgValue {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            ArgValue::None => write!(f, ""),
            ArgValue::Str(s) => write!(f, "{}", s),
            ArgValue::Int(i) => write!(f, "{}", i),
            ArgValue::Float(v) => write!(f, "{:.2}", v),
            ArgValue::Bool(b) => write!(f, "{}", b),
            ArgValue::List(l) => write!(f, "{}", l.join(", ")),
        }
    }
}

// ============================================================================
// Argument Definition
// ============================================================================

#[derive(Debug, Clone)]
pub struct ArgDef {
    pub name: String,
    pub short: Option<char>,
    pub long: Option<String>,
    pub description: String,
    pub arg_type: ArgType,
    pub required: bool,
    pub default: ArgValue,
    pub env_var: Option<String>,
    pub hidden: bool,
    pub group: Option<String>,
}

impl ArgDef {
    pub fn new(name: &str) -> ArgDefBuilder {
        ArgDefBuilder {
            def: ArgDef {
                name: name.to_string(),
                short: None,
                long: Some(name.to_string()),
                description: String::new(),
                arg_type: ArgType::String,
                required: false,
                default: ArgValue::None,
                env_var: None,
                hidden: false,
                group: None,
            },
        }
    }
}

pub struct ArgDefBuilder {
    def: ArgDef,
}

impl ArgDefBuilder {
    pub fn short(mut self, c: char) -> Self { self.def.short = Some(c); self }
    pub fn long(mut self, s: &str) -> Self { self.def.long = Some(s.to_string()); self }
    pub fn description(mut self, s: &str) -> Self { self.def.description = s.to_string(); self }
    pub fn arg_type(mut self, t: ArgType) -> Self { self.def.arg_type = t; self }
    pub fn required(mut self) -> Self { self.def.required = true; self }
    pub fn default_value(mut self, v: ArgValue) -> Self { self.def.default = v; self }
    pub fn env(mut self, s: &str) -> Self { self.def.env_var = Some(s.to_string()); self }
    pub fn hidden(mut self) -> Self { self.def.hidden = true; self }
    pub fn group(mut self, s: &str) -> Self { self.def.group = Some(s.to_string()); self }
    pub fn build(self) -> ArgDef { self.def }
}

// ============================================================================
// Command Definition
// ============================================================================

pub type CommandHandler = fn(&ParsedArgs) -> Result<(), String>;

#[derive(Clone)]
pub struct Command {
    pub name: String,
    pub description: String,
    pub long_description: String,
    pub args: Vec<ArgDef>,
    pub subcommands: Vec<Command>,
    pub handler: Option<CommandHandler>,
    pub aliases: Vec<String>,
    pub examples: Vec<String>,
    pub hidden: bool,
}

impl Command {
    pub fn new(name: &str, description: &str) -> Self {
        Command {
            name: name.to_string(),
            description: description.to_string(),
            long_description: String::new(),
            args: Vec::new(),
            subcommands: Vec::new(),
            handler: None,
            aliases: Vec::new(),
            examples: Vec::new(),
            hidden: false,
        }
    }

    pub fn long_desc(mut self, desc: &str) -> Self {
        self.long_description = desc.to_string();
        self
    }

    pub fn arg(mut self, arg: ArgDef) -> Self {
        self.args.push(arg);
        self
    }

    pub fn subcommand(mut self, cmd: Command) -> Self {
        self.subcommands.push(cmd);
        self
    }

    pub fn handler(mut self, h: CommandHandler) -> Self {
        self.handler = Some(h);
        self
    }

    pub fn alias(mut self, a: &str) -> Self {
        self.aliases.push(a.to_string());
        self
    }

    pub fn example(mut self, e: &str) -> Self {
        self.examples.push(e.to_string());
        self
    }

    pub fn hidden(mut self) -> Self {
        self.hidden = true;
        self
    }

    pub fn find_subcommand(&self, name: &str) -> Option<&Command> {
        self.subcommands.iter().find(|c| {
            c.name == name || c.aliases.contains(&name.to_string())
        })
    }

    pub fn find_arg(&self, name: &str) -> Option<&ArgDef> {
        self.args.iter().find(|a| {
            a.name == name || a.long.as_deref() == Some(name) || a.short == name.chars().next()
        })
    }
}

impl fmt::Debug for Command {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("Command")
            .field("name", &self.name)
            .field("description", &self.description)
            .field("args", &self.args.len())
            .field("subcommands", &self.subcommands.len())
            .finish()
    }
}

// ============================================================================
// Parsed Arguments
// ============================================================================

#[derive(Debug)]
pub struct ParsedArgs {
    pub command: Vec<String>,  // Command path: ["scan", "start"]
    pub args: HashMap<String, ArgValue>,
    pub positional: Vec<String>,
    pub raw: Vec<String>,
}

impl ParsedArgs {
    pub fn new() -> Self {
        ParsedArgs {
            command: Vec::new(),
            args: HashMap::new(),
            positional: Vec::new(),
            raw: Vec::new(),
        }
    }

    pub fn get(&self, name: &str) -> ArgValue {
        self.args.get(name).cloned().unwrap_or(ArgValue::None)
    }

    pub fn get_str(&self, name: &str) -> Option<String> {
        self.args.get(name).and_then(|v| v.as_str().map(|s| s.to_string()))
    }

    pub fn get_int(&self, name: &str) -> Option<i64> {
        self.args.get(name).and_then(|v| v.as_int())
    }

    pub fn get_float(&self, name: &str) -> Option<f64> {
        self.args.get(name).and_then(|v| v.as_float())
    }

    pub fn get_bool(&self, name: &str) -> bool {
        self.args.get(name).map(|v| v.as_bool()).unwrap_or(false)
    }

    pub fn has(&self, name: &str) -> bool {
        self.args.contains_key(name)
    }
}

impl Default for ParsedArgs {
    fn default() -> Self { Self::new() }
}

// ============================================================================
// CLI App — Main entry point
// ============================================================================

pub struct App {
    pub name: String,
    pub version: String,
    pub description: String,
    pub author: String,
    pub root: Command,
    pub global_args: Vec<ArgDef>,
    pub before_hooks: Vec<fn(&ParsedArgs) -> Result<(), String>>,
    pub after_hooks: Vec<fn(&ParsedArgs) -> Result<(), String>>,
    pub color_enabled: bool,
}

impl App {
    pub fn new(name: &str, version: &str) -> Self {
        App {
            name: name.to_string(),
            version: version.to_string(),
            description: String::new(),
            author: String::new(),
            root: Command::new(name, ""),
            global_args: Vec::new(),
            before_hooks: Vec::new(),
            after_hooks: Vec::new(),
            color_enabled: true,
        }
    }

    pub fn description(mut self, desc: &str) -> Self {
        self.description = desc.to_string();
        self
    }

    pub fn author(mut self, author: &str) -> Self {
        self.author = author.to_string();
        self
    }

    pub fn command(mut self, cmd: Command) -> Self {
        self.root.subcommands.push(cmd);
        self
    }

    pub fn global_arg(mut self, arg: ArgDef) -> Self {
        self.global_args.push(arg);
        self
    }

    pub fn before(mut self, hook: fn(&ParsedArgs) -> Result<(), String>) -> Self {
        self.before_hooks.push(hook);
        self
    }

    pub fn after(mut self, hook: fn(&ParsedArgs) -> Result<(), String>) -> Self {
        self.after_hooks.push(hook);
        self
    }

    // ========================================================================
    // Parsing
    // ========================================================================

    pub fn parse(&self, args: Vec<String>) -> Result<ParsedArgs, String> {
        let mut parsed = ParsedArgs::new();
        parsed.raw = args.clone();

        let mut i = 0;
        let mut current_cmd = &self.root;
        let mut cmd_path = Vec::new();

        // Parse subcommands
        while i < args.len() {
            let arg = &args[i];
            if arg.starts_with('-') {
                break; // Start of flags
            }
            if let Some(subcmd) = current_cmd.find_subcommand(arg) {
                cmd_path.push(arg.clone());
                current_cmd = subcmd;
                i += 1;
            } else {
                break; // Positional arg
            }
        }
        parsed.command = cmd_path;

        // Parse flags and options
        while i < args.len() {
            let arg = &args[i];

            if arg == "--" {
                // Everything after -- is positional
                parsed.positional.extend_from_slice(&args[i + 1..]);
                break;
            }

            if arg.starts_with("--") {
                let name = &arg[2..];
                if let Some((key, val)) = name.split_once('=') {
                    parsed.args.insert(key.to_string(), ArgValue::Str(val.to_string()));
                } else if let Some(def) = current_cmd.find_arg(name) {
                    match def.arg_type {
                        ArgType::Flag | ArgType::Boolean => {
                            parsed.args.insert(def.name.clone(), ArgValue::Bool(true));
                        }
                        _ => {
                            i += 1;
                            if i < args.len() {
                                let value = self.parse_value(&args[i], &def.arg_type)?;
                                parsed.args.insert(def.name.clone(), value);
                            }
                        }
                    }
                } else {
                    // Unknown flag, store as string
                    i += 1;
                    if i < args.len() {
                        parsed.args.insert(name.to_string(), ArgValue::Str(args[i].clone()));
                    } else {
                        parsed.args.insert(name.to_string(), ArgValue::Bool(true));
                    }
                }
            } else if arg.starts_with('-') && arg.len() == 2 {
                let ch = arg.chars().nth(1).unwrap();
                if let Some(def) = current_cmd.args.iter().find(|a| a.short == Some(ch)) {
                    match def.arg_type {
                        ArgType::Flag | ArgType::Boolean => {
                            parsed.args.insert(def.name.clone(), ArgValue::Bool(true));
                        }
                        _ => {
                            i += 1;
                            if i < args.len() {
                                let value = self.parse_value(&args[i], &def.arg_type)?;
                                parsed.args.insert(def.name.clone(), value);
                            }
                        }
                    }
                }
            } else {
                parsed.positional.push(arg.clone());
            }

            i += 1;
        }

        // Apply defaults
        for arg_def in &current_cmd.args {
            if !parsed.args.contains_key(&arg_def.name) && !arg_def.default.is_none() {
                parsed.args.insert(arg_def.name.clone(), arg_def.default.clone());
            }
        }

        // Validate required args
        for arg_def in &current_cmd.args {
            if arg_def.required && !parsed.args.contains_key(&arg_def.name) {
                return Err(format!("Missing required argument: --{}", arg_def.name));
            }
        }

        Ok(parsed)
    }

    fn parse_value(&self, s: &str, arg_type: &ArgType) -> Result<ArgValue, String> {
        match arg_type {
            ArgType::String | ArgType::Path => Ok(ArgValue::Str(s.to_string())),
            ArgType::Integer => s.parse::<i64>()
                .map(ArgValue::Int)
                .map_err(|_| format!("Invalid integer: {}", s)),
            ArgType::Float => s.parse::<f64>()
                .map(ArgValue::Float)
                .map_err(|_| format!("Invalid float: {}", s)),
            ArgType::Boolean | ArgType::Flag => Ok(ArgValue::Bool(
                matches!(s.to_lowercase().as_str(), "true" | "1" | "yes" | "on")
            )),
            ArgType::List => {
                let items: Vec<String> = s.split(',').map(|x| x.trim().to_string()).collect();
                Ok(ArgValue::List(items))
            }
            ArgType::Enum(options) => {
                if options.contains(&s.to_string()) {
                    Ok(ArgValue::Str(s.to_string()))
                } else {
                    Err(format!("Invalid value '{}'. Must be one of: {}", s, options.join(", ")))
                }
            }
        }
    }

    // ========================================================================
    // Help Generation
    // ========================================================================

    pub fn help(&self) -> String {
        self.help_for_command(&self.root, &[])
    }

    pub fn help_for_command(&self, cmd: &Command, path: &[String]) -> String {
        let mut lines = Vec::new();

        // Header
        if path.is_empty() {
            lines.push(format!("{} v{}", self.name, self.version));
            if !self.description.is_empty() {
                lines.push(self.description.clone());
            }
        } else {
            lines.push(format!("{} {}", self.name, path.join(" ")));
            lines.push(cmd.description.clone());
        }
        lines.push(String::new());

        // Usage
        let cmd_path = if path.is_empty() {
            self.name.clone()
        } else {
            format!("{} {}", self.name, path.join(" "))
        };

        if !cmd.subcommands.is_empty() {
            lines.push(format!("USAGE: {} [command] [options]", cmd_path));
        } else {
            lines.push(format!("USAGE: {} [options]", cmd_path));
        }
        lines.push(String::new());

        // Subcommands
        if !cmd.subcommands.is_empty() {
            lines.push("COMMANDS:".to_string());
            let max_name = cmd.subcommands.iter()
                .filter(|c| !c.hidden)
                .map(|c| c.name.len())
                .max()
                .unwrap_or(10);

            for subcmd in &cmd.subcommands {
                if subcmd.hidden { continue; }
                lines.push(format!("  {:<width$}  {}", subcmd.name, subcmd.description, width = max_name));
            }
            lines.push(String::new());
        }

        // Arguments
        let visible_args: Vec<&ArgDef> = cmd.args.iter().filter(|a| !a.hidden).collect();
        if !visible_args.is_empty() {
            // Group args
            let mut groups: HashMap<String, Vec<&ArgDef>> = HashMap::new();
            for arg in &visible_args {
                let group = arg.group.clone().unwrap_or_else(|| "OPTIONS".to_string());
                groups.entry(group).or_default().push(arg);
            }

            for (group, args) in &groups {
                lines.push(format!("{}:", group));
                for arg in args {
                    let short = arg.short.map(|c| format!("-{}, ", c)).unwrap_or_else(|| "    ".to_string());
                    let long = arg.long.as_deref().unwrap_or(&arg.name);
                    let required_tag = if arg.required { " (required)" } else { "" };
                    lines.push(format!("  {}--{:<20} {}{}", short, long, arg.description, required_tag));
                }
                lines.push(String::new());
            }
        }

        // Examples
        if !cmd.examples.is_empty() {
            lines.push("EXAMPLES:".to_string());
            for example in &cmd.examples {
                lines.push(format!("  $ {}", example));
            }
        }

        lines.join("\n")
    }

    pub fn version(&self) -> String {
        format!("{} v{}", self.name, self.version)
    }
}

// ============================================================================
// Tests
// ============================================================================

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_arg_value_types() {
        assert_eq!(ArgValue::Str("test".into()).as_str(), Some("test"));
        assert_eq!(ArgValue::Int(42).as_int(), Some(42));
        assert_eq!(ArgValue::Float(3.14).as_float(), Some(3.14));
        assert!(ArgValue::Bool(true).as_bool());
        assert!(!ArgValue::Bool(false).as_bool());
        assert!(ArgValue::None.is_none());
    }

    #[test]
    fn test_arg_def_builder() {
        let arg = ArgDef::new("output")
            .short('o')
            .description("Output directory")
            .arg_type(ArgType::Path)
            .required()
            .build();

        assert_eq!(arg.name, "output");
        assert_eq!(arg.short, Some('o'));
        assert!(arg.required);
    }

    #[test]
    fn test_command_creation() {
        let cmd = Command::new("scan", "Scan directory")
            .alias("s")
            .example("axar scan /path/to/dir")
            .arg(ArgDef::new("path").description("Target path").build());

        assert_eq!(cmd.name, "scan");
        assert_eq!(cmd.aliases, vec!["s"]);
        assert_eq!(cmd.args.len(), 1);
    }

    #[test]
    fn test_simple_parse() {
        let app = App::new("test", "1.0")
            .command(Command::new("scan", "Scan")
                .arg(ArgDef::new("verbose").short('v').arg_type(ArgType::Flag).build())
                .arg(ArgDef::new("output").short('o').arg_type(ArgType::String).build()));

        let result = app.parse(vec!["scan".into(), "-v".into(), "-o".into(), "out.txt".into()]);
        assert!(result.is_ok());
        let parsed = result.unwrap();
        assert_eq!(parsed.command, vec!["scan"]);
        assert!(parsed.get_bool("verbose"));
        assert_eq!(parsed.get_str("output"), Some("out.txt".into()));
    }

    #[test]
    fn test_long_flags() {
        let app = App::new("test", "1.0")
            .command(Command::new("run", "Run")
                .arg(ArgDef::new("count").arg_type(ArgType::Integer).build()));

        let result = app.parse(vec!["run".into(), "--count".into(), "42".into()]);
        assert!(result.is_ok());
        assert_eq!(result.unwrap().get_int("count"), Some(42));
    }

    #[test]
    fn test_equals_syntax() {
        let app = App::new("test", "1.0")
            .command(Command::new("run", "Run"));

        let result = app.parse(vec!["run".into(), "--name=value".into()]);
        assert!(result.is_ok());
        assert_eq!(result.unwrap().get_str("name"), Some("value".into()));
    }

    #[test]
    fn test_required_missing() {
        let app = App::new("test", "1.0")
            .command(Command::new("run", "Run")
                .arg(ArgDef::new("input").required().build()));

        let result = app.parse(vec!["run".into()]);
        assert!(result.is_err());
    }

    #[test]
    fn test_default_value() {
        let app = App::new("test", "1.0")
            .command(Command::new("run", "Run")
                .arg(ArgDef::new("format")
                    .default_value(ArgValue::Str("json".into()))
                    .build()));

        let parsed = app.parse(vec!["run".into()]).unwrap();
        assert_eq!(parsed.get_str("format"), Some("json".into()));
    }

    #[test]
    fn test_help_generation() {
        let app = App::new("axar", "1.0.0")
            .description("the character of your code")
            .command(Command::new("scan", "Scan projects")
                .arg(ArgDef::new("path").short('p').description("Target dir").build()));

        let help = app.help();
        assert!(help.contains("axar"));
        assert!(help.contains("COMMANDS"));
        assert!(help.contains("scan"));
    }

    #[test]
    fn test_subcommands() {
        let app = App::new("axar", "1.0")
            .command(Command::new("backup", "Backup ops")
                .subcommand(Command::new("create", "Create backup"))
                .subcommand(Command::new("restore", "Restore backup")));

        let parsed = app.parse(vec!["backup".into(), "create".into()]).unwrap();
        assert_eq!(parsed.command, vec!["backup", "create"]);
    }

    #[test]
    fn test_positional_args() {
        let app = App::new("test", "1.0")
            .command(Command::new("run", "Run"));

        let parsed = app.parse(vec!["run".into(), "file1.txt".into(), "file2.txt".into()]).unwrap();
        assert_eq!(parsed.positional, vec!["file1.txt", "file2.txt"]);
    }

    #[test]
    fn test_parsed_args_has() {
        let mut pa = ParsedArgs::new();
        pa.args.insert("key".into(), ArgValue::Str("val".into()));
        assert!(pa.has("key"));
        assert!(!pa.has("missing"));
    }

    #[test]
    fn test_version() {
        let app = App::new("axar", "2.1.0");
        assert_eq!(app.version(), "axar v2.1.0");
    }
}

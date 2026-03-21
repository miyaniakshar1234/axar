use mlua::{Lua, Result, Function};
use std::fs;
use std::path::Path;

pub struct PluginEngine {
    lua: Lua,
}

impl PluginEngine {
    pub fn new() -> Result<Self> {
        let lua = Lua::new();
        
        // Register Rust callbacks that Lua plugins can invoke
        let globals = lua.globals();
        
        let print_log = lua.create_function(|_, msg: String| {
            println!("[LUA PLUGIN]: {}", msg);
            Ok(())
        })?;
        globals.set("print_log", print_log)?;
        
        // Expose SearchResult Constructor
        let create_search_result = lua.create_function(|_, (name, path, score): (String, String, f32)| {
            Ok(crate::engine::search::SearchResult {
                name,
                path,
                score,
                metadata: std::collections::HashMap::new(),
            })
        })?;
        globals.set("SearchResult", create_search_result)?;
        
        drop(globals);
        
        Ok(Self { lua })
    }
    
    pub fn load_plugin<P: AsRef<Path>>(&self, path: P) -> Result<()> {
        let script = fs::read_to_string(path)?;
        self.lua.load(&script).exec()?;
        Ok(())
    }
    
    pub fn emit_event(&self, event_name: &str, payload: &str) -> Result<()> {
        let globals = self.lua.globals();
        if let Ok(handler) = globals.get::<_, Function>("on_axar_event") {
            handler.call::<_, ()>((event_name, payload))?;
        }
        Ok(())
    }
}

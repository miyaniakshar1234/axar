use serde::{Serialize, Deserialize};
use std::io::{Read, Write};

#[derive(Serialize, Deserialize, Debug)]
pub enum SearchRequest {
    Query(String),
    Filter { lang: String },
}

use std::collections::HashMap;

#[derive(Serialize, Deserialize, Debug, Clone)]
pub struct SearchResult {
    pub name: String,
    pub path: String,
    pub score: f32,
    pub metadata: HashMap<String, String>,
}

impl mlua::UserData for SearchResult {
    fn add_fields<'lua, F: mlua::UserDataFields<'lua, Self>>(fields: &mut F) {
        fields.add_field_method_get("name", |_, this| Ok(this.name.clone()));
        fields.add_field_method_set("name", |_, this, val: String| {
            this.name = val;
            Ok(())
        });
        fields.add_field_method_get("path", |_, this| Ok(this.path.clone()));
        fields.add_field_method_get("score", |_, this| Ok(this.score));
    }

    fn add_methods<'lua, M: mlua::UserDataMethods<'lua, Self>>(methods: &mut M) {
        methods.add_method_mut("set_meta", |_, this, (k, v): (String, String)| {
            this.metadata.insert(k, v);
            Ok(())
        });
    }
}

/// IPC Channel 2: Sockets + MessagePack
/// Used for millisecond-latency search and real-time AI requests.
pub struct SearchEngine;

impl SearchEngine {
    pub fn handle_client<R: Read, W: Write>(mut reader: R, mut writer: W) -> Result<(), Box<dyn std::error::Error>> {
        let mut buf = [0u8; 1024];
        let n = reader.read(&mut buf)?;
        
        let request: SearchRequest = rmp_serde::from_slice(&buf[..n])?;
        println!("◈ titan  ·  search request received: {:?}", request);

        let response = vec![
            SearchResult { 
                name: "axar-core".to_string(), 
                path: "/v7/axar".to_string(), 
                score: 0.95,
                metadata: HashMap::new()
            },
        ];
        
        let encoded = rmp_serde::to_vec(&response)?;
        writer.write_all(&encoded)?;
        Ok(())
    }
}

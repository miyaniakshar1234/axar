use std::collections::HashMap;

/// Embeds all Lua plugin files natively into the binary
pub fn load_embedded_plugins() -> HashMap<&'static str, &'static [u8]> {
    let mut plugins = HashMap::new();
    plugins.insert("init.lua", include_bytes!("../plugins/core/init.lua").as_slice());
    plugins.insert("health_check.lua", include_bytes!("../plugins/health/health_check.lua").as_slice());
    plugins.insert("lint_crawler.lua", include_bytes!("../plugins/linting/lint_crawler.lua").as_slice());
    plugins.insert("git_blame_viz.lua", include_bytes!("../plugins/git/git_blame_viz.lua").as_slice());
    plugins.insert("debt_scanner.lua", include_bytes!("../plugins/linting/debt_scanner.lua").as_slice());
    // In a fully deployed environment, a build script (`build.rs`) 
    // would auto-generate this file to avoid hardcoding all 40 scripts.
    plugins
}

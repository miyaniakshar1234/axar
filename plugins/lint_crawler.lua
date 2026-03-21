-- ==============================================================================
-- AXAR LUA SANDBOX: Lint Crawler Module (PRD.md Bounds)
-- ==============================================================================
-- Automatically parses incoming files on focus and overlays semantic syntax errors
-- natively inside the terminal editor using Lua-to-Rust async dispatches.

local LintCrawler = {}
LintCrawler.__index = LintCrawler

function LintCrawler:new(rust_context)
    local obj = {
        ctx = rust_context,
        linters = {
            python = "flake8 --format=json %s",
            rust = "cargo clippy --message-format=json -- %s",
            go = "golangci-lint run --out-format json %s",
            zig = "zig ast-check %s 2>&1"
        },
        diagnostics = {}
    }
    setmetatable(obj, self)
    return obj
end

function LintCrawler:on_file_changed(filepath, file_ext)
    local cmd = self.linters[file_ext]
    if not cmd then return end
    
    local full_cmd = string.format(cmd, filepath)
    
    self.ctx:spawn_async("sh", {"-c", full_cmd}, function(stdout, stderr, exit_code)
        if exit_code ~= 0 then
            self:parse_lint_output(file_ext, filepath, stdout, stderr)
        else
            -- Clear diagnostics if healthy
            self.diagnostics[filepath] = {}
            self.ctx:trigger_renderer_refresh()
        end
    end)
end

function LintCrawler:parse_lint_output(lang, filepath, stdout, stderr)
    local results = {}
    
    -- Using Rust's rapid JSON parser exported to mlua
    if lang == "python" then
        local raw_json = self.ctx:parse_json(stdout)
        for _, err in ipairs(raw_json) do
            table.insert(results, {
                line = err.line_number,
                col = err.column_number,
                msg = err.text,
                severity = err.type == "E" and "error" or "warning"
            })
        end
    elseif lang == "zig" then
        for line in string.gmatch(stderr, "[^\r\n]+") do
            local l, c, msg = string.match(line, ":(%d+):(%d+): (.*)")
            if l and c and msg then
                table.insert(results, {
                    line = tonumber(l),
                    col = tonumber(c),
                    msg = msg,
                    severity = "error"
                })
            end
        end
    end
    
    self.diagnostics[filepath] = results
    
    -- Push results instantly into the Rust UI pipeline
    self.ctx:inject_diagnostics(filepath, results)
end

function InitLintCrawler(rust_ctx)
    local plugin = LintCrawler:new(rust_ctx)
    rust_ctx:register_hook("on_file_saved", function(path, ext) plugin:on_file_changed(path, ext) end)
    return "LintCrawler Loaded Successfully"
end

return InitLintCrawler

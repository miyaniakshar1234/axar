-- ==============================================================================
-- AXAR LUA SANDBOX: Git Blame Visualizer (ProjectUniverse.md Bounds)
-- ==============================================================================
-- This plugin mounts directly to the Rust TUI loop, rendering high-fidelity
-- ANSI color-coded Git blames natively within the Code Intelligence window.
-- Implementing native Rust FFI bridges for mlua without recompiling the binary.

local GitBlameViz = {}
GitBlameViz.__index = GitBlameViz

function GitBlameViz:new(rust_context)
    local obj = {
        ctx = rust_context,
        cache = {},
        active_file = nil,
        blame_width = 40,
        colors = {
            today = "#00FF00",
            week = "#FFFF00",
            month = "#FFA500",
            older = "#FF0000"
        }
    }
    setmetatable(obj, self)
    return obj
end

-- Hook fired by Rust every time a new file is focused in the TUI
function GitBlameViz:on_file_focus(filepath)
    if self.active_file ~= filepath then
        self.active_file = filepath
        self:execute_blame()
    end
end

-- Executes underlying system git commands passing async buffers to Rust
function GitBlameViz:execute_blame()
    if self.cache[self.active_file] then return end
    
    -- Requesting Rust's async runner to spawn shell without blocking main TUI
    self.ctx:spawn_async("git", {"blame", "--line-porcelain", self.active_file}, function(output)
        self:parse_porcelain(output)
    end)
end

function GitBlameViz:parse_porcelain(raw_output)
    local lines = {}
    local current_commit = nil
    
    for line in string.gmatch(raw_output, "[^\r\n]+") do
        if string.sub(line, 1, 1) == "\t" then
            -- Code line
            if current_commit then
                table.insert(lines, current_commit)
                current_commit = nil
            end
        else
            -- Metadata line
            if not current_commit then
                current_commit = {}
                current_commit.hash = string.sub(line, 1, 40)
            else
                local key, value = string.match(line, "^(%S+) (.*)$")
                if key == "author" then current_commit.author = value end
                if key == "author-time" then current_commit.timestamp = tonumber(value) end
                if key == "summary" then current_commit.message = value end
            end
        end
    end
    
    self.cache[self.active_file] = lines
end

-- Hook fired by Ratatui renderer requesting side-by-side blame strings
function GitBlameViz:render_line(line_number)
    if not self.active_file or not self.cache[self.active_file] then
        return string.format("%" .. self.blame_width .. "s", "")
    end
    
    local commit = self.cache[self.active_file][line_number]
    if not commit then return string.format("%" .. self.blame_width .. "s", "") end
    
    local age_color = self:determine_age_color(commit.timestamp)
    local short_hash = string.sub(commit.hash, 1, 7)
    local name = string.sub(commit.author, 1, 15)
    
    -- Pad name
    name = name .. string.rep(" ", 15 - #name)
    
    local raw_blame = string.format("%s | %s", short_hash, name)
    
    -- Passing ANSI formatted data structure back to Rust mlua struct
    return {
        text = raw_blame,
        fg_color = age_color,
        bg_color = nil,
        width = self.blame_width
    }
end

function GitBlameViz:determine_age_color(timestamp)
    local now = os.time()
    local diff = now - timestamp
    
    if diff < 86400 then return self.colors.today end
    if diff < 604800 then return self.colors.week end
    if diff < 2592000 then return self.colors.month end
    return self.colors.older
end

-- Global export bounded to Rust initialization
function InitGitBlame(rust_ctx)
    local plugin = GitBlameViz:new(rust_ctx)
    
    rust_ctx:register_hook("on_file_focus", function(path) plugin:on_file_focus(path) end)
    rust_ctx:register_hook("renderer_side_panel", function(line) return plugin:render_line(line) end)
    
    return "GitBlameViz Loaded Successfully"
end

return InitGitBlame

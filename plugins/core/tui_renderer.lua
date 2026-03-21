-- ============================================================================
-- AXAR Lua TUI Renderer — Terminal UI component library
-- From Developercard_&_Visualdesign.md: "Braille canvas, box drawing, charts"
-- the character of your code. the character of you.
-- ============================================================================

local TUI = {}

-- ============================================================================
-- ANSI Color System
-- ============================================================================

local Color = {}
Color.__index = Color

-- 256-color palette shortcuts
Color.RESET = "\27[0m"
Color.BOLD = "\27[1m"
Color.DIM = "\27[2m"
Color.ITALIC = "\27[3m"
Color.UNDERLINE = "\27[4m"
Color.BLINK = "\27[5m"
Color.REVERSE = "\27[7m"

-- AXAR Brand Colors
Color.BRAND_PRIMARY = "\27[38;2;0;255;163m"     -- #00FFA3
Color.BRAND_SECONDARY = "\27[38;2;0;214;255m"   -- #00D6FF
Color.BRAND_ACCENT = "\27[38;2;255;77;166m"      -- #FF4DA6
Color.BG_DARK = "\27[48;2;13;17;23m"             -- #0D1117
Color.BG_CARD = "\27[48;2;22;27;34m"             -- #161B22
Color.TEXT_PRIMARY = "\27[38;2;230;237;243m"      -- #E6EDF3
Color.TEXT_SECONDARY = "\27[38;2;125;133;144m"    -- #7D8590
Color.SUCCESS = "\27[38;2;63;185;80m"             -- #3FB950
Color.WARNING = "\27[38;2;210;153;34m"            -- #D29922
Color.ERROR = "\27[38;2;248;81;73m"               -- #F85149
Color.INFO = "\27[38;2;88;166;255m"               -- #58A6FF

function Color.rgb(r, g, b)
    return string.format("\27[38;2;%d;%d;%dm", r, g, b)
end

function Color.bg_rgb(r, g, b)
    return string.format("\27[48;2;%d;%d;%dm", r, g, b)
end

function Color.wrap(text, color)
    return color .. text .. Color.RESET
end

-- Language colors
local LANG_COLORS = {
    Rust = Color.rgb(206, 66, 43),
    Python = Color.rgb(75, 139, 190),
    Go = Color.rgb(0, 173, 216),
    JavaScript = Color.rgb(247, 223, 30),
    TypeScript = Color.rgb(49, 120, 198),
    Zig = Color.rgb(247, 164, 29),
    Lua = Color.rgb(0, 0, 128),
    SQL = Color.rgb(227, 140, 0),
    Ruby = Color.rgb(204, 52, 45),
    Swift = Color.rgb(250, 115, 67),
}

TUI.Color = Color
TUI.LANG_COLORS = LANG_COLORS

-- ============================================================================
-- Box Drawing Characters
-- ============================================================================

local Box = {
    -- Single line
    H_SINGLE = "─",
    V_SINGLE = "│",
    TL_SINGLE = "┌",
    TR_SINGLE = "┐",
    BL_SINGLE = "└",
    BR_SINGLE = "┘",
    T_SINGLE = "┬",
    B_SINGLE = "┴",
    L_SINGLE = "├",
    R_SINGLE = "┤",
    CROSS_SINGLE = "┼",

    -- Double line
    H_DOUBLE = "═",
    V_DOUBLE = "║",
    TL_DOUBLE = "╔",
    TR_DOUBLE = "╗",
    BL_DOUBLE = "╚",
    BR_DOUBLE = "╝",

    -- Rounded
    TL_ROUND = "╭",
    TR_ROUND = "╮",
    BL_ROUND = "╰",
    BR_ROUND = "╯",

    -- Block characters
    FULL_BLOCK = "█",
    LIGHT_SHADE = "░",
    MEDIUM_SHADE = "▒",
    DARK_SHADE = "▓",
    UPPER_HALF = "▀",
    LOWER_HALF = "▄",
    LEFT_HALF = "▌",
    RIGHT_HALF = "▐",

    -- Progress
    PROGRESS_FILLED = "█",
    PROGRESS_MID = "▓",
    PROGRESS_LIGHT = "░",
    PROGRESS_EMPTY = "·",

    -- Indicators
    BULLET = "●",
    CIRCLE = "○",
    DIAMOND = "◆",
    TRIANGLE_R = "▶",
    TRIANGLE_D = "▼",
    CHECK = "✓",
    CROSS = "✗",
    STAR = "★",
    ARROW_R = "→",
    ARROW_D = "↓",
    ELLIPSIS = "…",
}

TUI.Box = Box

-- ============================================================================
-- Braille Canvas — Sub-character-cell plotting
-- ============================================================================

local BrailleCanvas = {}
BrailleCanvas.__index = BrailleCanvas

-- Braille dot patterns (2×4 grid per character)
local BRAILLE_BASE = 0x2800
local BRAILLE_DOTS = {
    [0] = {0, 0}, [1] = {1, 0}, [2] = {0, 1}, [3] = {1, 1},
    [4] = {0, 2}, [5] = {1, 2}, [6] = {0, 3}, [7] = {1, 3},
}

local BRAILLE_OFFSETS = {
    [1] = 0x01, [2] = 0x02, [3] = 0x04,
    [4] = 0x08, [5] = 0x10, [6] = 0x20,
    [7] = 0x40, [8] = 0x80,
}

function BrailleCanvas.new(width, height)
    local self = setmetatable({}, BrailleCanvas)
    self.w = width      -- character cells width
    self.h = height     -- character cells height
    self.pw = width * 2  -- pixel width
    self.ph = height * 4 -- pixel height
    self.grid = {}
    for y = 0, self.ph - 1 do
        self.grid[y] = {}
        for x = 0, self.pw - 1 do
            self.grid[y][x] = false
        end
    end
    return self
end

function BrailleCanvas:set(x, y)
    if x >= 0 and x < self.pw and y >= 0 and y < self.ph then
        self.grid[y][x] = true
    end
end

function BrailleCanvas:clear(x, y)
    if x >= 0 and x < self.pw and y >= 0 and y < self.ph then
        self.grid[y][x] = false
    end
end

function BrailleCanvas:line(x1, y1, x2, y2)
    -- Bresenham's line algorithm
    local dx = math.abs(x2 - x1)
    local dy = math.abs(y2 - y1)
    local sx = x1 < x2 and 1 or -1
    local sy = y1 < y2 and 1 or -1
    local err = dx - dy
    while true do
        self:set(x1, y1)
        if x1 == x2 and y1 == y2 then break end
        local e2 = 2 * err
        if e2 > -dy then err = err - dy; x1 = x1 + sx end
        if e2 < dx then err = err + dx; y1 = y1 + sy end
    end
end

function BrailleCanvas:rect(x, y, w, h)
    self:line(x, y, x + w - 1, y)
    self:line(x + w - 1, y, x + w - 1, y + h - 1)
    self:line(x + w - 1, y + h - 1, x, y + h - 1)
    self:line(x, y + h - 1, x, y)
end

function BrailleCanvas:circle(cx, cy, r)
    for angle = 0, 360 do
        local rad = angle * math.pi / 180
        local x = math.floor(cx + r * math.cos(rad) + 0.5)
        local y = math.floor(cy + r * math.sin(rad) + 0.5)
        self:set(x, y)
    end
end

function BrailleCanvas:render()
    local lines = {}
    for cy = 0, self.h - 1 do
        local row = {}
        for cx = 0, self.w - 1 do
            local code = BRAILLE_BASE
            local px = cx * 2
            local py = cy * 4
            -- Map dots to braille pattern
            if self.grid[py] and self.grid[py][px] then code = code + 0x01 end
            if self.grid[py] and self.grid[py][px + 1] then code = code + 0x08 end
            if self.grid[py + 1] and self.grid[py + 1][px] then code = code + 0x02 end
            if self.grid[py + 1] and self.grid[py + 1][px + 1] then code = code + 0x10 end
            if self.grid[py + 2] and self.grid[py + 2][px] then code = code + 0x04 end
            if self.grid[py + 2] and self.grid[py + 2][px + 1] then code = code + 0x20 end
            if self.grid[py + 3] and self.grid[py + 3][px] then code = code + 0x40 end
            if self.grid[py + 3] and self.grid[py + 3][px + 1] then code = code + 0x80 end
            -- Convert code to UTF-8 braille character
            table.insert(row, utf8_encode(code))
        end
        table.insert(lines, table.concat(row))
    end
    return table.concat(lines, "\n")
end

-- UTF-8 encoding helper
function utf8_encode(codepoint)
    if codepoint <= 0x7F then
        return string.char(codepoint)
    elseif codepoint <= 0x7FF then
        return string.char(
            0xC0 + math.floor(codepoint / 64),
            0x80 + (codepoint % 64)
        )
    elseif codepoint <= 0xFFFF then
        return string.char(
            0xE0 + math.floor(codepoint / 4096),
            0x80 + (math.floor(codepoint / 64) % 64),
            0x80 + (codepoint % 64)
        )
    end
    return "?"
end

TUI.BrailleCanvas = BrailleCanvas

-- ============================================================================
-- Progress Bar
-- ============================================================================

local ProgressBar = {}
ProgressBar.__index = ProgressBar

function ProgressBar.new(opts)
    local self = setmetatable({}, ProgressBar)
    self.width = opts.width or 40
    self.label = opts.label or ""
    self.color = opts.color or Color.BRAND_PRIMARY
    self.bg_color = opts.bg_color or Color.TEXT_SECONDARY
    self.show_percentage = opts.show_percentage ~= false
    self.show_value = opts.show_value or false
    return self
end

function ProgressBar:render(value, max_value)
    max_value = max_value or 100
    local pct = math.min(value / math.max(max_value, 1), 1.0)
    local filled = math.floor(pct * self.width)
    local empty = self.width - filled

    local bar = self.color .. string.rep(Box.FULL_BLOCK, filled)
             .. self.bg_color .. string.rep(Box.LIGHT_SHADE, empty)
             .. Color.RESET

    local suffix = ""
    if self.show_percentage then
        suffix = string.format(" %5.1f%%", pct * 100)
    end
    if self.show_value then
        suffix = suffix .. string.format(" (%d/%d)", value, max_value)
    end

    local label_str = ""
    if self.label ~= "" then
        label_str = string.format("%-12s ", self.label)
    end

    return label_str .. bar .. suffix
end

TUI.ProgressBar = ProgressBar

-- ============================================================================
-- Sparkline — Mini inline chart
-- ============================================================================

local Sparkline = {}
Sparkline.__index = Sparkline

local SPARK_CHARS = {"▁", "▂", "▃", "▄", "▅", "▆", "▇", "█"}

function Sparkline.new(opts)
    local self = setmetatable({}, Sparkline)
    self.color = opts and opts.color or Color.BRAND_PRIMARY
    self.max_width = opts and opts.max_width or 40
    return self
end

function Sparkline:render(data)
    if not data or #data == 0 then return "" end

    local min_val = math.huge
    local max_val = -math.huge
    for _, v in ipairs(data) do
        if v < min_val then min_val = v end
        if v > max_val then max_val = v end
    end

    local range = max_val - min_val
    if range == 0 then range = 1 end

    local chars = {}
    local count = math.min(#data, self.max_width)
    local start = #data - count + 1

    for i = start, #data do
        local normalized = (data[i] - min_val) / range
        local idx = math.floor(normalized * 7) + 1
        idx = math.max(1, math.min(8, idx))
        table.insert(chars, SPARK_CHARS[idx])
    end

    return self.color .. table.concat(chars) .. Color.RESET
end

TUI.Sparkline = Sparkline

-- ============================================================================
-- Table Renderer — Formatted terminal tables
-- ============================================================================

local Table = {}
Table.__index = Table

function Table.new(opts)
    local self = setmetatable({}, Table)
    self.columns = opts.columns or {}  -- {name, width, align}
    self.rows = {}
    self.header_color = opts.header_color or Color.BRAND_PRIMARY
    self.border_color = opts.border_color or Color.TEXT_SECONDARY
    self.alt_row_color = opts.alt_row or false
    return self
end

function Table:addRow(row)
    table.insert(self.rows, row)
end

function Table:render()
    local lines = {}

    -- Calculate column widths
    local widths = {}
    for i, col in ipairs(self.columns) do
        widths[i] = col.width or #col.name
    end
    for _, row in ipairs(self.rows) do
        for i, cell in ipairs(row) do
            local len = #tostring(cell)
            if i <= #widths and len > widths[i] then
                widths[i] = math.min(len, 40)
            end
        end
    end

    -- Top border
    local border_parts = {}
    for i, w in ipairs(widths) do
        if i == 1 then table.insert(border_parts, Box.TL_SINGLE) end
        table.insert(border_parts, string.rep(Box.H_SINGLE, w + 2))
        if i < #widths then
            table.insert(border_parts, Box.T_SINGLE)
        else
            table.insert(border_parts, Box.TR_SINGLE)
        end
    end
    table.insert(lines, self.border_color .. table.concat(border_parts) .. Color.RESET)

    -- Header
    local header_parts = {}
    for i, col in ipairs(self.columns) do
        local cell = self:_pad(col.name, widths[i], col.align or "left")
        table.insert(header_parts, self.border_color .. Box.V_SINGLE .. Color.RESET
            .. " " .. self.header_color .. cell .. Color.RESET .. " ")
    end
    table.insert(header_parts, self.border_color .. Box.V_SINGLE .. Color.RESET)
    table.insert(lines, table.concat(header_parts))

    -- Header separator
    local sep_parts = {}
    for i, w in ipairs(widths) do
        if i == 1 then table.insert(sep_parts, Box.L_SINGLE) end
        table.insert(sep_parts, string.rep(Box.H_SINGLE, w + 2))
        if i < #widths then
            table.insert(sep_parts, Box.CROSS_SINGLE)
        else
            table.insert(sep_parts, Box.R_SINGLE)
        end
    end
    table.insert(lines, self.border_color .. table.concat(sep_parts) .. Color.RESET)

    -- Data rows
    for row_idx, row in ipairs(self.rows) do
        local row_parts = {}
        local row_color = ""
        if self.alt_row_color and row_idx % 2 == 0 then
            row_color = Color.DIM
        end

        for i, col in ipairs(self.columns) do
            local cell_value = tostring(row[i] or "")
            local cell = self:_pad(cell_value, widths[i], col.align or "left")
            table.insert(row_parts, self.border_color .. Box.V_SINGLE .. Color.RESET
                .. " " .. row_color .. cell .. Color.RESET .. " ")
        end
        table.insert(row_parts, self.border_color .. Box.V_SINGLE .. Color.RESET)
        table.insert(lines, table.concat(row_parts))
    end

    -- Bottom border
    local bottom_parts = {}
    for i, w in ipairs(widths) do
        if i == 1 then table.insert(bottom_parts, Box.BL_SINGLE) end
        table.insert(bottom_parts, string.rep(Box.H_SINGLE, w + 2))
        if i < #widths then
            table.insert(bottom_parts, Box.B_SINGLE)
        else
            table.insert(bottom_parts, Box.BR_SINGLE)
        end
    end
    table.insert(lines, self.border_color .. table.concat(bottom_parts) .. Color.RESET)

    return table.concat(lines, "\n")
end

function Table:_pad(text, width, align)
    local len = #text
    if len >= width then return text:sub(1, width) end
    local padding = width - len
    if align == "right" then
        return string.rep(" ", padding) .. text
    elseif align == "center" then
        local left = math.floor(padding / 2)
        local right = padding - left
        return string.rep(" ", left) .. text .. string.rep(" ", right)
    else
        return text .. string.rep(" ", padding)
    end
end

TUI.Table = Table

-- ============================================================================
-- Card Widget — Bordered information card
-- ============================================================================

local Card = {}
Card.__index = Card

function Card.new(opts)
    local self = setmetatable({}, Card)
    self.title = opts.title or ""
    self.width = opts.width or 50
    self.color = opts.color or Color.BRAND_PRIMARY
    self.border = opts.border or "round"  -- round, single, double
    self.content_lines = {}
    return self
end

function Card:addLine(text)
    table.insert(self.content_lines, text)
end

function Card:addSeparator()
    table.insert(self.content_lines, "__SEP__")
end

function Card:addKeyValue(key, value)
    self:addLine(string.format("  %-16s %s", key, tostring(value)))
end

function Card:render()
    local lines = {}
    local tl, tr, bl, br, h, v

    if self.border == "double" then
        tl, tr, bl, br = Box.TL_DOUBLE, Box.TR_DOUBLE, Box.BL_DOUBLE, Box.BR_DOUBLE
        h, v = Box.H_DOUBLE, Box.V_DOUBLE
    elseif self.border == "round" then
        tl, tr, bl, br = Box.TL_ROUND, Box.TR_ROUND, Box.BL_ROUND, Box.BR_ROUND
        h, v = Box.H_SINGLE, Box.V_SINGLE
    else
        tl, tr, bl, br = Box.TL_SINGLE, Box.TR_SINGLE, Box.BL_SINGLE, Box.BR_SINGLE
        h, v = Box.H_SINGLE, Box.V_SINGLE
    end

    local inner_w = self.width - 2

    -- Top border with title
    if self.title ~= "" then
        local title_str = " " .. self.title .. " "
        local remaining = inner_w - #title_str
        local left_bar = math.floor(remaining / 2)
        local right_bar = remaining - left_bar
        table.insert(lines, self.color .. tl .. string.rep(h, left_bar)
            .. Color.BOLD .. title_str .. Color.RESET .. self.color
            .. string.rep(h, right_bar) .. tr .. Color.RESET)
    else
        table.insert(lines, self.color .. tl .. string.rep(h, inner_w) .. tr .. Color.RESET)
    end

    -- Content lines
    for _, line in ipairs(self.content_lines) do
        if line == "__SEP__" then
            table.insert(lines, self.color .. Box.L_SINGLE
                .. string.rep(Box.H_SINGLE, inner_w) .. Box.R_SINGLE .. Color.RESET)
        else
            local padded = line .. string.rep(" ", math.max(0, inner_w - #line))
            table.insert(lines, self.color .. v .. Color.RESET
                .. padded:sub(1, inner_w) .. self.color .. v .. Color.RESET)
        end
    end

    -- Bottom border
    table.insert(lines, self.color .. bl .. string.rep(h, inner_w) .. br .. Color.RESET)

    return table.concat(lines, "\n")
end

TUI.Card = Card

-- ============================================================================
-- Dashboard Layout — Multi-panel terminal layout
-- ============================================================================

local Dashboard = {}
Dashboard.__index = Dashboard

function Dashboard.new(opts)
    local self = setmetatable({}, Dashboard)
    self.title = opts.title or "AXAR"
    self.width = opts.width or 80
    self.panels = {}
    return self
end

function Dashboard:addPanel(content)
    table.insert(self.panels, content)
end

function Dashboard:render()
    local lines = {}

    -- Header
    local header_pad = math.floor((self.width - #self.title - 4) / 2)
    table.insert(lines, Color.BRAND_PRIMARY .. string.rep(Box.H_DOUBLE, header_pad)
        .. " " .. Color.BOLD .. self.title .. Color.RESET
        .. Color.BRAND_PRIMARY .. " " .. string.rep(Box.H_DOUBLE, header_pad) .. Color.RESET)
    table.insert(lines, "")

    -- Panels
    for _, panel in ipairs(self.panels) do
        table.insert(lines, panel)
        table.insert(lines, "")
    end

    -- Footer
    local footer = "axar v1.0.0 • " .. os.date("%Y-%m-%d %H:%M")
    local footer_pad = self.width - #footer
    table.insert(lines, Color.TEXT_SECONDARY
        .. string.rep(Box.H_SINGLE, math.floor(footer_pad / 2))
        .. " " .. footer .. " "
        .. string.rep(Box.H_SINGLE, math.ceil(footer_pad / 2))
        .. Color.RESET)

    return table.concat(lines, "\n")
end

TUI.Dashboard = Dashboard

-- ============================================================================
-- Tests
-- ============================================================================

local function run_tests()
    -- Test Color
    assert(Color.RESET == "\27[0m")
    local colored = Color.wrap("hello", Color.ERROR)
    assert(type(colored) == "string")
    assert(colored:find("hello"))

    local rgb = Color.rgb(255, 0, 0)
    assert(rgb:find("255"))

    -- Test ProgressBar
    local pb = ProgressBar.new({width = 20, label = "Scan"})
    local bar1 = pb:render(50, 100)
    assert(bar1:find("50.0%%"))
    local bar2 = pb:render(0, 100)
    assert(bar2:find("0.0%%"))
    local bar3 = pb:render(100, 100)
    assert(bar3:find("100.0%%"))

    -- Test Sparkline
    local spark = Sparkline.new()
    local sparkline = spark:render({1, 3, 5, 7, 9, 7, 5, 3, 1})
    assert(#sparkline > 0)

    local empty_spark = spark:render({})
    assert(empty_spark == "")

    -- Test Table
    local tbl = Table.new({
        columns = {
            {name = "Name", width = 15},
            {name = "Lines", width = 10, align = "right"},
            {name = "Status", width = 8, align = "center"},
        },
    })
    tbl:addRow({"Rust", "9511", "OK"})
    tbl:addRow({"Python", "3493", "WIP"})
    local rendered_table = tbl:render()
    assert(rendered_table:find("Rust"))
    assert(rendered_table:find("Python"))

    -- Test Card
    local card = Card.new({title = "Project Health", width = 40, border = "round"})
    card:addKeyValue("Score:", "85/100")
    card:addKeyValue("Grade:", "A")
    card:addSeparator()
    card:addLine("  All checks passed")
    local rendered_card = card:render()
    assert(rendered_card:find("Project Health"))
    assert(rendered_card:find("Score:"))

    -- Test BrailleCanvas
    local canvas = BrailleCanvas.new(10, 5)
    canvas:set(0, 0)
    canvas:set(1, 1)
    canvas:line(0, 0, 19, 19)
    canvas:rect(2, 2, 6, 6)
    local braille_output = canvas:render()
    assert(#braille_output > 0)

    -- Test Dashboard
    local dash = Dashboard.new({title = "AXAR Dashboard", width = 60})
    dash:addPanel(rendered_card)
    dash:addPanel(bar1)
    local dash_output = dash:render()
    assert(dash_output:find("AXAR Dashboard"))

    -- Test different border styles
    local card_double = Card.new({title = "Double", border = "double", width = 30})
    card_double:addLine("  Test")
    local double_rendered = card_double:render()
    assert(#double_rendered > 0)

    local card_single = Card.new({title = "Single", border = "single", width = 30})
    card_single:addLine("  Test")
    assert(#card_single:render() > 0)

    print("All Lua TUI renderer tests passed!")
end

run_tests()

return TUI

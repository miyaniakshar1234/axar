-- AXAR Lua Diff Engine — Text comparison and patch generation
-- From PRD.md: "Change detection for configuration and file monitoring"

local DiffEngine = {}
DiffEngine.__index = DiffEngine

-- Diff Operation Types
local DiffOp = {
    EQUAL = "equal",
    ADD = "add",
    REMOVE = "remove",
    MODIFY = "modify",
}

-- Diff Chunk
local DiffChunk = {}
DiffChunk.__index = DiffChunk

function DiffChunk.new(op, line_num_old, line_num_new, content_old, content_new)
    return setmetatable({
        op = op,
        line_num_old = line_num_old or 0,
        line_num_new = line_num_new or 0,
        content_old = content_old or "",
        content_new = content_new or "",
    }, DiffChunk)
end

function DiffChunk:isChange()
    return self.op ~= DiffOp.EQUAL
end

function DiffChunk:display()
    if self.op == DiffOp.ADD then
        return string.format("+ %3d | %s", self.line_num_new, self.content_new)
    elseif self.op == DiffOp.REMOVE then
        return string.format("- %3d | %s", self.line_num_old, self.content_old)
    elseif self.op == DiffOp.MODIFY then
        return string.format("~ %3d | %s → %s", self.line_num_old, self.content_old, self.content_new)
    else
        return string.format("  %3d | %s", self.line_num_old, self.content_old)
    end
end

-- Diff Result
local DiffResult = {}
DiffResult.__index = DiffResult

function DiffResult.new()
    return setmetatable({
        chunks = {},
        additions = 0,
        removals = 0,
        modifications = 0,
        unchanged = 0,
    }, DiffResult)
end

function DiffResult:addChunk(chunk)
    table.insert(self.chunks, chunk)
    if chunk.op == DiffOp.ADD then
        self.additions = self.additions + 1
    elseif chunk.op == DiffOp.REMOVE then
        self.removals = self.removals + 1
    elseif chunk.op == DiffOp.MODIFY then
        self.modifications = self.modifications + 1
    else
        self.unchanged = self.unchanged + 1
    end
end

function DiffResult:totalChanges()
    return self.additions + self.removals + self.modifications
end

function DiffResult:changeRate()
    local total = self.additions + self.removals + self.modifications + self.unchanged
    if total == 0 then return 0 end
    return (self.additions + self.removals + self.modifications) / total * 100
end

function DiffResult:display()
    local lines = {}
    for _, chunk in ipairs(self.chunks) do
        table.insert(lines, chunk:display())
    end
    return table.concat(lines, "\n")
end

-- LCS-based diff algorithm
local function splitLines(text)
    local lines = {}
    for line in text:gmatch("([^\n]*)\n?") do
        if line ~= "" or #lines < 1 then
            table.insert(lines, line)
        end
    end
    -- Remove trailing empty string
    if #lines > 0 and lines[#lines] == "" then
        table.remove(lines)
    end
    return lines
end

local function lcsTable(a, b)
    local m = #a
    local n = #b
    local dp = {}
    for i = 0, m do
        dp[i] = {}
        for j = 0, n do
            if i == 0 or j == 0 then
                dp[i][j] = 0
            elseif a[i] == b[j] then
                dp[i][j] = dp[i-1][j-1] + 1
            else
                dp[i][j] = math.max(dp[i-1][j], dp[i][j-1])
            end
        end
    end
    return dp
end

local function backtrack(dp, a, b, i, j, result)
    if i == 0 and j == 0 then return end

    if i > 0 and j > 0 and a[i] == b[j] then
        backtrack(dp, a, b, i-1, j-1, result)
        result:addChunk(DiffChunk.new(DiffOp.EQUAL, i, j, a[i], b[j]))
    elseif j > 0 and (i == 0 or dp[i][j-1] >= dp[i-1][j]) then
        backtrack(dp, a, b, i, j-1, result)
        result:addChunk(DiffChunk.new(DiffOp.ADD, 0, j, "", b[j]))
    elseif i > 0 and (j == 0 or dp[i][j-1] < dp[i-1][j]) then
        backtrack(dp, a, b, i-1, j, result)
        result:addChunk(DiffChunk.new(DiffOp.REMOVE, i, 0, a[i], ""))
    end
end

-- Diff Engine
function DiffEngine.new()
    return setmetatable({
        total_diffs = 0,
        total_changes = 0,
        created_at = os.clock(),
    }, DiffEngine)
end

function DiffEngine:diff(old_text, new_text)
    self.total_diffs = self.total_diffs + 1
    local old_lines = splitLines(old_text)
    local new_lines = splitLines(new_text)

    local dp = lcsTable(old_lines, new_lines)
    local result = DiffResult.new()
    backtrack(dp, old_lines, new_lines, #old_lines, #new_lines, result)

    self.total_changes = self.total_changes + result:totalChanges()
    return result
end

function DiffEngine:diffLines(old_lines, new_lines)
    self.total_diffs = self.total_diffs + 1
    local dp = lcsTable(old_lines, new_lines)
    local result = DiffResult.new()
    backtrack(dp, old_lines, new_lines, #old_lines, #new_lines, result)
    self.total_changes = self.total_changes + result:totalChanges()
    return result
end

-- Patch generation
function DiffEngine:generatePatch(old_text, new_text, filename)
    filename = filename or "file"
    local result = self:diff(old_text, new_text)
    local lines = {}
    table.insert(lines, "--- a/" .. filename)
    table.insert(lines, "+++ b/" .. filename)
    for _, chunk in ipairs(result.chunks) do
        if chunk.op == DiffOp.REMOVE then
            table.insert(lines, "-" .. chunk.content_old)
        elseif chunk.op == DiffOp.ADD then
            table.insert(lines, "+" .. chunk.content_new)
        else
            table.insert(lines, " " .. chunk.content_old)
        end
    end
    return table.concat(lines, "\n")
end

-- Apply patch (simple forward apply)
function DiffEngine:applyChunks(base_text, chunks)
    local base_lines = splitLines(base_text)
    local result = {}
    local base_idx = 1

    for _, chunk in ipairs(chunks) do
        if chunk.op == DiffOp.EQUAL then
            table.insert(result, chunk.content_old)
            base_idx = base_idx + 1
        elseif chunk.op == DiffOp.ADD then
            table.insert(result, chunk.content_new)
        elseif chunk.op == DiffOp.REMOVE then
            base_idx = base_idx + 1
        end
    end

    return table.concat(result, "\n")
end

function DiffEngine:getStats()
    return {
        total_diffs = self.total_diffs,
        total_changes = self.total_changes,
        uptime = os.clock() - self.created_at,
    }
end

function DiffEngine:formatReport()
    local st = self:getStats()
    local lines = {}
    table.insert(lines, string.rep("=", 50))
    table.insert(lines, "       AXAR DIFF ENGINE REPORT")
    table.insert(lines, string.rep("=", 50))
    table.insert(lines, string.format("  Diffs:    %d", st.total_diffs))
    table.insert(lines, string.format("  Changes:  %d", st.total_changes))
    table.insert(lines, string.format("  Uptime:   %.3fs", st.uptime))
    table.insert(lines, string.rep("=", 50))
    return table.concat(lines, "\n")
end

-- Tests
local function run_tests()
    local de = DiffEngine.new()

    -- Basic diff
    local r1 = de:diff("a\nb\nc", "a\nb\nc")
    assert(r1:totalChanges() == 0)
    assert(r1.unchanged == 3)

    -- Addition
    local r2 = de:diff("a\nb", "a\nb\nc")
    assert(r2.additions == 1)
    assert(r2.unchanged == 2)

    -- Removal
    local r3 = de:diff("a\nb\nc", "a\nc")
    assert(r3.removals == 1)

    -- Multiple changes
    local r4 = de:diff("a\nb\nc\nd", "a\nx\nc\ny")
    assert(r4:totalChanges() > 0)

    -- Change rate
    local r5 = de:diff("a\nb", "a\nc")
    assert(r5:changeRate() > 0)

    -- Display
    local display = r2:display()
    assert(#display > 0)

    -- Patch generation
    local patch = de:generatePatch("a\nb", "a\nb\nc", "test.txt")
    assert(patch:find("---"))
    assert(patch:find("+++"))

    -- DiffLines
    local r6 = de:diffLines({"hello", "world"}, {"hello", "earth"})
    assert(r6:totalChanges() > 0)

    -- Empty diff
    local r7 = de:diff("", "")
    assert(r7:totalChanges() == 0)

    -- Single line diff
    local r8 = de:diff("hello", "world")
    assert(r8:totalChanges() > 0)

    -- Stats
    local st = de:getStats()
    assert(st.total_diffs > 0)

    -- Report
    local report = de:formatReport()
    assert(report:find("DIFF ENGINE"))

    -- Chunk display
    local chunk = DiffChunk.new(DiffOp.ADD, 0, 1, "", "new line")
    assert(chunk:isChange())
    assert(chunk:display():find("+"))

    print("All Lua diff engine tests passed!")
end

run_tests()
return DiffEngine

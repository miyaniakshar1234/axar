-- AXAR Lua Caching Layer — Multi-strategy cache with TTL and eviction
-- From PRD.md: "High-performance caching for scanner and plugin data"

local CacheLayer = {}
CacheLayer.__index = CacheLayer

-- Cache Entry
local CacheEntry = {}
CacheEntry.__index = CacheEntry

function CacheEntry.new(key, value, opts)
    opts = opts or {}
    local now = os.clock()
    return setmetatable({
        key = key,
        value = value,
        created_at = now,
        accessed_at = now,
        updated_at = now,
        ttl = opts.ttl or 0,
        access_count = 0,
        size = opts.size or 1,
        tags = opts.tags or {},
        priority = opts.priority or 0,
    }, CacheEntry)
end

function CacheEntry:isExpired()
    if self.ttl <= 0 then return false end
    return (os.clock() - self.created_at) > self.ttl
end

function CacheEntry:touch()
    self.accessed_at = os.clock()
    self.access_count = self.access_count + 1
end

function CacheEntry:age()
    return os.clock() - self.created_at
end

function CacheEntry:idleTime()
    return os.clock() - self.accessed_at
end

-- Eviction Strategies
local EvictionStrategy = {
    LRU = "lru",        -- Least Recently Used
    LFU = "lfu",        -- Least Frequently Used
    FIFO = "fifo",      -- First In First Out
    TTL = "ttl",        -- By expiration time
    SIZE = "size",      -- Largest first
    PRIORITY = "priority", -- Lowest priority first
}

CacheLayer.EvictionStrategy = EvictionStrategy

-- Cache
function CacheLayer.new(opts)
    opts = opts or {}
    return setmetatable({
        entries = {},
        max_entries = opts.max_entries or 1000,
        max_size = opts.max_size or 0,
        default_ttl = opts.default_ttl or 0,
        strategy = opts.strategy or EvictionStrategy.LRU,
        current_size = 0,
        entry_count = 0,

        -- Stats
        hits = 0,
        misses = 0,
        evictions = 0,
        expirations = 0,
        sets = 0,
        deletes = 0,

        -- Event hooks
        on_evict = opts.on_evict,
        on_expire = opts.on_expire,
        on_hit = opts.on_hit,
        on_miss = opts.on_miss,
    }, CacheLayer)
end

function CacheLayer:get(key)
    local entry = self.entries[key]
    if not entry then
        self.misses = self.misses + 1
        if self.on_miss then self.on_miss(key) end
        return nil
    end

    if entry:isExpired() then
        self:_removeEntry(key, "expired")
        self.expirations = self.expirations + 1
        self.misses = self.misses + 1
        if self.on_expire then self.on_expire(key, entry.value) end
        return nil
    end

    entry:touch()
    self.hits = self.hits + 1
    if self.on_hit then self.on_hit(key, entry.value) end
    return entry.value
end

function CacheLayer:set(key, value, opts)
    opts = opts or {}
    self.sets = self.sets + 1

    -- Remove existing
    if self.entries[key] then
        self:_removeEntry(key, "replaced")
    end

    -- Evict if needed
    while self.entry_count >= self.max_entries do
        self:_evictOne()
    end

    local ttl = opts.ttl or self.default_ttl
    local entry = CacheEntry.new(key, value, {
        ttl = ttl, size = opts.size or 1,
        tags = opts.tags or {}, priority = opts.priority or 0,
    })

    self.entries[key] = entry
    self.entry_count = self.entry_count + 1
    self.current_size = self.current_size + entry.size
end

function CacheLayer:has(key)
    local entry = self.entries[key]
    if not entry then return false end
    if entry:isExpired() then
        self:_removeEntry(key, "expired")
        return false
    end
    return true
end

function CacheLayer:delete(key)
    if self.entries[key] then
        self:_removeEntry(key, "deleted")
        self.deletes = self.deletes + 1
        return true
    end
    return false
end

function CacheLayer:clear()
    self.entries = {}
    self.entry_count = 0
    self.current_size = 0
end

function CacheLayer:size() return self.entry_count end

function CacheLayer:keys()
    local result = {}
    for k, entry in pairs(self.entries) do
        if not entry:isExpired() then
            table.insert(result, k)
        end
    end
    return result
end

function CacheLayer:getOrSet(key, compute_fn, opts)
    local value = self:get(key)
    if value ~= nil then return value end
    value = compute_fn(key)
    self:set(key, value, opts)
    return value
end

function CacheLayer:getByTag(tag)
    local results = {}
    for _, entry in pairs(self.entries) do
        if not entry:isExpired() then
            for _, t in ipairs(entry.tags) do
                if t == tag then
                    results[entry.key] = entry.value
                    break
                end
            end
        end
    end
    return results
end

function CacheLayer:deleteByTag(tag)
    local count = 0
    local to_delete = {}
    for key, entry in pairs(self.entries) do
        for _, t in ipairs(entry.tags) do
            if t == tag then
                table.insert(to_delete, key)
                break
            end
        end
    end
    for _, key in ipairs(to_delete) do
        self:_removeEntry(key, "tag_delete")
        count = count + 1
    end
    return count
end

function CacheLayer:pruneExpired()
    local pruned = 0
    local to_delete = {}
    for key, entry in pairs(self.entries) do
        if entry:isExpired() then
            table.insert(to_delete, key)
        end
    end
    for _, key in ipairs(to_delete) do
        self:_removeEntry(key, "expired")
        pruned = pruned + 1
    end
    self.expirations = self.expirations + pruned
    return pruned
end

function CacheLayer:_removeEntry(key, reason)
    local entry = self.entries[key]
    if entry then
        self.current_size = self.current_size - entry.size
        self.entry_count = self.entry_count - 1
        self.entries[key] = nil
    end
end

function CacheLayer:_evictOne()
    local victim_key = nil
    local victim_entry = nil

    for key, entry in pairs(self.entries) do
        -- Skip expired (they'll be cleaned up naturally)
        if entry:isExpired() then
            self:_removeEntry(key, "expired")
            self.expirations = self.expirations + 1
            return
        end

        if not victim_key then
            victim_key = key
            victim_entry = entry
        else
            local evict = false
            if self.strategy == EvictionStrategy.LRU then
                evict = entry.accessed_at < victim_entry.accessed_at
            elseif self.strategy == EvictionStrategy.LFU then
                evict = entry.access_count < victim_entry.access_count
            elseif self.strategy == EvictionStrategy.FIFO then
                evict = entry.created_at < victim_entry.created_at
            elseif self.strategy == EvictionStrategy.SIZE then
                evict = entry.size > victim_entry.size
            elseif self.strategy == EvictionStrategy.PRIORITY then
                evict = entry.priority < victim_entry.priority
            end
            if evict then
                victim_key = key
                victim_entry = entry
            end
        end
    end

    if victim_key then
        if self.on_evict then self.on_evict(victim_key, victim_entry.value) end
        self:_removeEntry(victim_key, "evicted")
        self.evictions = self.evictions + 1
    end
end

function CacheLayer:hitRate()
    local total = self.hits + self.misses
    if total == 0 then return 0 end
    return self.hits / total * 100
end

function CacheLayer:getStats()
    return {
        entries = self.entry_count,
        max_entries = self.max_entries,
        current_size = self.current_size,
        strategy = self.strategy,
        hits = self.hits,
        misses = self.misses,
        hit_rate = self:hitRate(),
        evictions = self.evictions,
        expirations = self.expirations,
        sets = self.sets,
        deletes = self.deletes,
    }
end

function CacheLayer:formatReport()
    local st = self:getStats()
    local lines = {}
    table.insert(lines, string.rep("=", 50))
    table.insert(lines, "       AXAR CACHING LAYER REPORT")
    table.insert(lines, string.rep("=", 50))
    table.insert(lines, string.format("  Strategy:    %s", st.strategy))
    table.insert(lines, string.format("  Entries:     %d / %d", st.entries, st.max_entries))
    table.insert(lines, string.format("  Hit Rate:    %.1f%%", st.hit_rate))
    table.insert(lines, string.format("  Hits:        %d", st.hits))
    table.insert(lines, string.format("  Misses:      %d", st.misses))
    table.insert(lines, string.format("  Evictions:   %d", st.evictions))
    table.insert(lines, string.format("  Expirations: %d", st.expirations))
    table.insert(lines, string.format("  Sets:        %d", st.sets))
    table.insert(lines, string.format("  Deletes:     %d", st.deletes))
    local health = "🟢 Healthy"
    if st.hit_rate < 50 then health = "🟡 Low Hit Rate" end
    if st.hit_rate < 20 then health = "🔴 Poor Performance" end
    table.insert(lines, string.format("\n  Health: %s", health))
    table.insert(lines, string.rep("=", 50))
    return table.concat(lines, "\n")
end

-- Tests
local function run_tests()
    local cache = CacheLayer.new({max_entries = 5})

    -- Set and get
    cache:set("a", 1)
    assert(cache:get("a") == 1)
    assert(cache:has("a"))

    -- Miss
    assert(cache:get("missing") == nil)
    assert(cache.misses == 1)

    -- Delete
    cache:set("b", 2)
    assert(cache:delete("b"))
    assert(cache:get("b") == nil)

    -- Eviction
    cache:set("c1", 1)
    cache:set("c2", 2)
    cache:set("c3", 3)
    cache:set("c4", 4)
    cache:set("c5", 5)
    cache:set("c6", 6) -- should evict
    assert(cache:size() <= 5)
    assert(cache.evictions > 0)

    -- getOrSet
    local val = cache:getOrSet("computed", function(k) return k .. "_value" end)
    assert(val == "computed_value")
    val = cache:getOrSet("computed", function(k) return "other" end)
    assert(val == "computed_value") -- cached

    -- Tags
    local tagged_cache = CacheLayer.new({max_entries = 100})
    tagged_cache:set("user:1", {name="Alice"}, {tags={"user"}})
    tagged_cache:set("user:2", {name="Bob"}, {tags={"user"}})
    tagged_cache:set("config:1", {key="val"}, {tags={"config"}})
    local users = tagged_cache:getByTag("user")
    assert(users["user:1"] ~= nil)
    assert(users["user:2"] ~= nil)

    -- Delete by tag
    local n = tagged_cache:deleteByTag("user")
    assert(n == 2)
    assert(tagged_cache:get("user:1") == nil)

    -- Clear
    tagged_cache:clear()
    assert(tagged_cache:size() == 0)

    -- Keys
    local kc = CacheLayer.new({max_entries = 10})
    kc:set("x", 1)
    kc:set("y", 2)
    local keys = kc:keys()
    assert(#keys == 2)

    -- Stats
    local st = cache:getStats()
    assert(st.hits > 0)
    assert(st.sets > 0)

    -- Report
    local report = cache:formatReport()
    assert(report:find("CACHING LAYER"))

    -- Hit rate
    local hr_cache = CacheLayer.new({max_entries = 10})
    hr_cache:set("k", "v")
    hr_cache:get("k")
    hr_cache:get("k")
    hr_cache:get("miss")
    assert(hr_cache:hitRate() > 60)

    print("All Lua caching layer tests passed!")
end

run_tests()
return CacheLayer

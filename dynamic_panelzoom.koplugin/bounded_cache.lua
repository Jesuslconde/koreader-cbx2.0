--[[--
A tiny least-recently-used cache.

The plugin keeps two kinds of derived data that would otherwise grow with the
number of pages read: parsed CBXY documents and the panel layout computed for
each page. On low-memory e-ink devices that growth matters, so both live in
bounded caches with a small, fixed capacity.

Values may be `false`: the CBXY reader uses that to remember that a page
document is malformed. `nil` means "not present in the cache".
--]]

local BoundedCache = {}
BoundedCache.__index = BoundedCache

local function newNode(key, value)
    return { key = key, value = value, prev = nil, next = nil }
end

function BoundedCache:new(capacity)
    capacity = tonumber(capacity) or 1
    if capacity < 1 then capacity = 1 end

    return setmetatable({
        capacity = capacity,
        map = {},   -- key -> node
        head = nil, -- most recently used
        tail = nil, -- least recently used
        count = 0,
    }, BoundedCache)
end

function BoundedCache:_unlink(node)
    if node.prev then
        node.prev.next = node.next
    else
        self.head = node.next
    end
    if node.next then
        node.next.prev = node.prev
    else
        self.tail = node.prev
    end
    node.prev = nil
    node.next = nil
end

function BoundedCache:_prepend(node)
    node.prev = nil
    node.next = self.head
    if self.head then
        self.head.prev = node
    else
        self.tail = node
    end
    self.head = node
end

function BoundedCache:get(key)
    local node = self.map[key]
    if not node then return nil end

    if self.head ~= node then
        self:_unlink(node)
        self:_prepend(node)
    end
    return node.value
end

function BoundedCache:set(key, value)
    local node = self.map[key]
    if node then
        node.value = value
        if self.head ~= node then
            self:_unlink(node)
            self:_prepend(node)
        end
        return
    end

    node = newNode(key, value)
    self.map[key] = node
    self:_prepend(node)
    self.count = self.count + 1

    if self.count > self.capacity then
        local evicted = self.tail
        if evicted then
            self:_unlink(evicted)
            self.map[evicted.key] = nil
            self.count = self.count - 1
        end
    end
end

function BoundedCache:clear()
    self.map = {}
    self.head = nil
    self.tail = nil
    self.count = 0
end

function BoundedCache:size()
    return self.count
end

return BoundedCache

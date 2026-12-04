--[[--
Bounded LRU cache tests.

The cache backs both parsed CBXY documents and computed panel layouts. These
tests pin down eviction order, recency updates and the `false` value used for
malformed documents.
--]]

local BoundedCache = require("bounded_cache")

test("stores and retrieves values", function()
    local cache = BoundedCache:new(4)
    cache:set("a", 1)
    cache:set("b", { x = 2 })
    assert_eq(1, cache:get("a"), "a")
    assert_eq(2, cache:get("b").x, "b")
    assert_eq(2, cache:size(), "size")
    assert_nil(cache:get("missing"), "missing")
end)

test("evicts the least recently used entry", function()
    local cache = BoundedCache:new(2)
    cache:set("a", 1)
    cache:set("b", 2)
    cache:get("a") -- a is now the most recent
    cache:set("c", 3)

    assert_eq(1, cache:get("a"), "a kept")
    assert_eq(3, cache:get("c"), "c kept")
    assert_nil(cache:get("b"), "b evicted")
    assert_eq(2, cache:size(), "bounded")
end)

test("updating an existing entry refreshes it", function()
    local cache = BoundedCache:new(2)
    cache:set("a", 1)
    cache:set("b", 2)
    cache:set("a", 3)
    cache:set("c", 4)

    assert_eq(3, cache:get("a"), "updated value")
    assert_eq(4, cache:get("c"), "new value")
    assert_nil(cache:get("b"), "b evicted")
    assert_eq(2, cache:size(), "still bounded")
end)

test("stores false as a real value", function()
    local cache = BoundedCache:new(2)
    cache:set("malformed", false)
    assert_true(cache:get("malformed") == false, "false is cached")
    assert_nil(cache:get("absent"), "absent is nil")
end)

test("a capacity of one keeps only the newest entry", function()
    local cache = BoundedCache:new(1)
    cache:set("a", 1)
    cache:set("b", 2)
    assert_nil(cache:get("a"), "a evicted")
    assert_eq(2, cache:get("b"), "b kept")
    assert_eq(1, cache:size(), "size")
end)

test("clear empties the cache", function()
    local cache = BoundedCache:new(2)
    cache:set("a", 1)
    cache:set("b", 2)
    cache:clear()
    assert_eq(0, cache:size(), "size")
    assert_nil(cache:get("a"), "a gone")
    assert_nil(cache:get("b"), "b gone")
end)

test("invalid capacities fall back to one", function()
    local cache = BoundedCache:new(0)
    cache:set("a", 1)
    cache:set("b", 2)
    assert_eq(1, cache:size(), "minimum capacity")
end)

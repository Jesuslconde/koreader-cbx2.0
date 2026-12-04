local Cbxy = require("cbxy")

local fixture = function(name)
    local here = (debug.getinfo(1, "S").source:sub(2):match("(.*)[/\\]") or ".")
    local file = io.open(here .. "/fixtures/" .. name, "r")
    if not file then return nil end
    local content = file:read("*all")
    file:close()
    return content
end

-- === Page ordering (must match MuPDF's cbz_strnatcmp) =======================

test("orders embedded numbers numerically", function()
    assert_true(Cbxy.comparePageNames("page2.jpg", "page10.jpg") < 0, "page2 < page10")
    assert_true(Cbxy.comparePageNames("page10.jpg", "page2.jpg") > 0, "page10 > page2")
    assert_true(Cbxy.comparePageNames("page-001.png", "page-002.png") < 0, "001 < 002")
    assert_true(Cbxy.comparePageNames("9.jpg", "10.jpg") < 0, "9 < 10")
end)

test("compares case-insensitively, like MuPDF", function()
    assert_eq(0, Cbxy.comparePageNames("Page2.jpg", "page2.jpg"), "case only")
    assert_true(Cbxy.comparePageNames("Art/page-003.png", "page-001.png") < 0, "folder sorts first")
end)

test("equal names compare equal", function()
    assert_eq(0, Cbxy.comparePageNames("page-001.jpg", "page-001.jpg"), "identical")
    assert_true(not Cbxy.pageOrderLess("page-001.jpg", "page-001.jpg"), "not less than itself")
    assert_true(Cbxy.pageOrderLess("page-001.jpg", "page-002.jpg"), "less predicate")
end)

-- === Which entries are pages ===============================================

test("accepts the extensions MuPDF renders", function()
    assert_true(Cbxy.isPageEntry("page-001.jpg"))
    assert_true(Cbxy.isPageEntry("page-001.JPEG"))
    assert_true(Cbxy.isPageEntry("a/b/page-001.png"))
    assert_true(Cbxy.isPageEntry("page-001.tiff"))
    -- KOReader 2026.07.1's MuPDF accepts webp even though upstream cbz_ext_list
    -- does not list it; a library of webp comics must still find its pages.
    assert_true(Cbxy.isPageEntry("page-001.webp"))
    assert_true(Cbxy.isPageEntry("001.WEBP"))
end)

test("rejects non-page entries", function()
    assert_true(not Cbxy.isPageEntry("cbxy/page-001.json"), "metadata is not a page")
    assert_true(not Cbxy.isPageEntry("ComicInfo.xml"), "sidecar xml is not a page")
    assert_true(not Cbxy.isPageEntry("README"), "no extension")
    -- Formats this MuPDF build does not open.
    assert_true(not Cbxy.isPageEntry("page-001.avif"), "avif")
    assert_true(not Cbxy.isPageEntry("page-001.jxl"), "jxl")
end)

test("mirrors MuPDF's last-dot rule for dotted folders", function()
    -- MuPDF takes everything after the last dot of the whole path, so an entry
    -- whose last dot lives in a folder name has no usable extension.
    assert_true(not Cbxy.isPageEntry("v1.2/page-001"), "dotted folder, no extension")
    assert_true(Cbxy.isPageEntry("v1.2/page-001.jpg"), "the file's own dot wins")
end)

-- === Metadata path mapping =================================================

test("mirrors the page path into cbxy/", function()
    assert_eq("cbxy/page-001.json", Cbxy.metadataNameFor("page-001.jpg"), "flat page")
    assert_eq("cbxy/Art/page-003.json", Cbxy.metadataNameFor("Art/page-003.png"), "nested page")
    assert_eq("cbxy/a.b/c.json", Cbxy.metadataNameFor("a.b/c.jpg"), "dotted folder")
    assert_eq("cbxy/noext.json", Cbxy.metadataNameFor("noext"), "no extension")
    assert_eq("cbxy/Art/page-003.json", Cbxy.metadataNameFor("Art\\page-003.png"), "windows separators")
end)

test("recognises metadata entries", function()
    assert_true(Cbxy.isMetadataEntry("cbxy/page-001.json"))
    assert_true(Cbxy.isMetadataEntry("CBXY/page-001.JSON"))
    assert_true(not Cbxy.isMetadataEntry("cbxy/page-001.json.bak"))
    assert_true(not Cbxy.isMetadataEntry("other/page-001.json"))
end)

-- === Panel validation ======================================================

test("keeps authored order and geometry", function()
    local doc = Cbxy.fromTable({ panels = {
        { x = 0.55, y = 0.50, w = 0.45, h = 0.45 },
        { x = 0.00, y = 0.00, w = 0.45, h = 0.40 },
    } })
    assert_true(doc ~= nil, "doc")
    assert_eq(2, #doc.panels, "count")
    assert_near(0.55, doc.panels[1].x, "first panel stays first")
    assert_near(0.45, doc.panels[1].w, "width")
    assert_near(0.00, doc.panels[2].x, "second panel")
end)

test("keeps the optional reading direction", function()
    local doc = Cbxy.fromTable({
        readingDirection = "rtl",
        panels = { { x = 0, y = 0, w = 1, h = 1 } },
    })
    assert_eq("rtl", doc.reading_direction, "rtl")

    doc = Cbxy.fromTable({ panels = {} })
    assert_nil(doc.reading_direction, "absent")
    assert_eq(0, #doc.panels, "whole page still valid")

    doc = Cbxy.fromTable({ readingDirection = "ttb", panels = {} })
    assert_eq("ttb", doc.reading_direction, "ttb")

    doc = Cbxy.fromTable({ readingDirection = "sideways", panels = {} })
    assert_nil(doc.reading_direction, "unknown value ignored")
end)

test("clamps boxes to the page", function()
    local doc = Cbxy.fromTable({ panels = { { x = -0.2, y = 0.9, w = 1.5, h = 0.5 } } })
    local p = doc.panels[1]
    assert_near(0.0, p.x, "left clamped")
    assert_near(0.9, p.y, "top kept")
    assert_near(1.0, p.w, "width clamped to the page")
    assert_near(0.1, p.h, "height clamped to the page")
end)

test("an explicit empty array means whole page", function()
    local doc = Cbxy.fromTable({ panels = {} })
    assert_true(doc ~= nil, "doc")
    assert_eq(0, #doc.panels, "no panels")
end)

test("missing panels is malformed", function()
    assert_nil(Cbxy.fromTable({}), "no panels field")
    assert_nil(Cbxy.fromTable({ panels = "nope" }), "wrong type")
    assert_nil(Cbxy.fromTable("nope"), "not a table")
    assert_nil(Cbxy.fromTable(nil), "nil")
end)

test("a non-empty array of unusable boxes is malformed", function()
    assert_nil(Cbxy.fromTable({ panels = { { x = 0, y = 0, w = 0, h = 0 } } }), "zero size")
    assert_nil(Cbxy.fromTable({ panels = { { x = 0, y = 0, w = 1 } } }), "missing h")
    assert_nil(Cbxy.fromTable({ panels = { { x = "0", y = 0, w = 1, h = 1 } } }), "string coordinate")
    assert_nil(Cbxy.fromTable({ panels = { 42 } }), "not a table")
end)

test("drops only the unusable boxes", function()
    local doc = Cbxy.fromTable({ panels = {
        { x = 0, y = 0, w = 0.5, h = 0.5 },
        { x = 0, y = 0, w = 0, h = 0 },
        { x = 0.5, y = 0.5, w = 0.5, h = 0.5 },
    } })
    assert_eq(2, #doc.panels, "kept the good ones")
end)

-- === Real documents ========================================================

test("parses a real CBXY page document", function()
    if not _G.HAS_JSON then skip("parses a real CBXY page document", "no JSON library") return end
    local text = fixture("page-001.json")
    assert_true(text ~= nil, "fixture missing")
    local doc = Cbxy.parse(text)
    assert_true(doc ~= nil, "parsed")
    assert_eq(2, #doc.panels, "two panels")
    assert_near(0.05, doc.panels[1].x, "first x")
    assert_near(0.45, doc.panels[1].y + doc.panels[1].h, "first bottom")
end)

test("rejects malformed JSON text", function()
    if not _G.HAS_JSON then skip("rejects malformed JSON text", "no JSON library") return end
    assert_nil(Cbxy.parse("{not json"), "garbage")
    assert_nil(Cbxy.parse(""), "empty")
    assert_nil(Cbxy.parse(nil), "nil")
end)

-- === Archive reader (stubbed archiver) =====================================

local ENTRIES = {
    -- Deliberately unordered, with a folder entry and non-page files.
    { path = "page-002.png", mode = "file" },
    { path = "cbxy/", mode = "directory" },
    { path = "page-010.png", mode = "file" },
    { path = "page-001.png", mode = "file" },
    { path = "ComicInfo.xml", mode = "file" },
    { path = "cbxy/page-001.json", mode = "file" },
    { path = "cbxy/page-003.json", mode = "file" },
    { path = "page-003.png", mode = "file" },
    { path = "cbxy/page-002.json", mode = "file" },
}

local CONTENT = {
    ["cbxy/page-001.json"] = fixture("page-001.json"),
    ["cbxy/page-002.json"] = '{"panels": []}',
    ["cbxy/page-003.json"] = '{"panels": [{"x": 0.1, "y": 0.1, "w": 0.8, "h": 0.3}]}',
    ["ComicInfo.xml"] = "<ComicInfo><Manga>YesAndRightToLeft</Manga></ComicInfo>",
}

local EXTRACT_COUNT = {}

package.preload["ffi/archiver"] = function()
    return {
        Reader = {
            new = function()
                return {
                    open = function(self, path) return path == "/books/fake.cbz" end,
                    iterate = function()
                        local i = 0
                        return function()
                            i = i + 1
                            return ENTRIES[i]
                        end
                    end,
                    extractToMemory = function(_, path)
                        EXTRACT_COUNT[path] = (EXTRACT_COUNT[path] or 0) + 1
                        return CONTENT[path]
                    end,
                    close = function() end,
                }
            end,
        },
    }
end

test("reader builds the page list the way MuPDF does", function()
    local reader = Cbxy.Reader:new()
    assert_true(reader:open("/books/fake.cbz"), "open")
    assert_eq(4, reader:pageCount(), "only image pages, sorted")
    assert_eq("page-001.png", reader:pageName(1), "first")
    assert_eq("page-002.png", reader:pageName(2), "second")
    assert_eq("page-003.png", reader:pageName(3), "third")
    assert_eq("page-010.png", reader:pageName(4), "numeric order, not lexicographic")
    reader:close()
end)

test("reader does not open a missing archive", function()
    local reader = Cbxy.Reader:new()
    assert_true(not reader:open("/books/other.cbz"), "open failed")
end)

test("reader resolves authored panels per page", function()
    if not _G.HAS_JSON then skip("reader resolves authored panels per page", "no JSON library") return end
    local reader = Cbxy.Reader:new()
    reader:open("/books/fake.cbz")

    local first = reader:panelsForPage(1)
    assert_eq(2, #first, "page 1 authored panels")

    assert_eq(0, #reader:panelsForPage(2), "page 2 asks for whole page")

    assert_eq(1, #reader:panelsForPage(3), "page 3 one panel")

    assert_nil(reader:panelsForPage(4), "page without metadata falls back")
    reader:close()
end)

test("reader caches a malformed document once", function()
    if not _G.HAS_JSON then skip("reader caches a malformed document once", "no JSON library") return end
    local original = CONTENT["cbxy/page-003.json"]
    CONTENT["cbxy/page-003.json"] = "{broken"
    local reader = Cbxy.Reader:new()
    reader:open("/books/fake.cbz")
    assert_nil(reader:panelsForPage(3), "malformed -> nil")
    assert_nil(reader:panelsForPage(3), "still nil")
    CONTENT["cbxy/page-003.json"] = original
    reader:close()
end)

local function with_content(key, value, fn)
    local original = CONTENT[key]
    CONTENT[key] = value
    local ok, err = pcall(fn)
    CONTENT[key] = original
    if not ok then error(err, 0) end
end

test("reader exposes a page reading direction without touching panel order", function()
    if not _G.HAS_JSON then skip("reader exposes a page reading direction without touching panel order", "no JSON library") return end
    with_content("cbxy/page-001.json",
        '{"readingDirection":"rtl","panels":[' ..
        '{"x":0.55,"y":0.5,"w":0.45,"h":0.45},' ..
        '{"x":0.0,"y":0.0,"w":0.45,"h":0.4}]}', function()
            local reader = Cbxy.Reader:new()
            reader:open("/books/fake.cbz")
            assert_eq("rtl", reader:directionForPage(1), "page direction")
            local panels = reader:panelsForPage(1)
            assert_eq(2, #panels, "panels kept")
            assert_near(0.55, panels[1].x, "authored order kept")
            reader:close()
        end)
end)

test("reader derives a document-wide direction from page documents", function()
    if not _G.HAS_JSON then skip("reader derives a document-wide direction from page documents", "no JSON library") return end
    with_content("cbxy/page-001.json", '{"panels":[{"x":0,"y":0,"w":1,"h":1}]}', function()
        with_content("cbxy/page-002.json", '{"readingDirection":"rtl","panels":[]}', function()
            local reader = Cbxy.Reader:new()
            reader:open("/books/fake.cbz")
            assert_eq("rtl", reader:documentReadingDirection(), "default")
            assert_nil(reader:directionForPage(1), "page 1 has no direction")
            assert_eq("rtl", reader:directionForPage(2), "page 2 direction")
            assert_eq("rtl", reader:documentReadingDirection(), "cached")
            reader:close()
        end)
    end)
end)

test("reader ignores unknown page directions", function()
    if not _G.HAS_JSON then skip("reader ignores unknown page directions", "no JSON library") return end
    with_content("cbxy/page-001.json", '{"readingDirection":"sideways","panels":[]}', function()
        local reader = Cbxy.Reader:new()
        reader:open("/books/fake.cbz")
        assert_nil(reader:directionForPage(1), "unknown -> nil")
        assert_nil(reader:documentReadingDirection(), "no document default")
        reader:close()
    end)
end)

test("reader reads a ComicInfo fallback", function()
    local reader = Cbxy.Reader:new()
    reader:open("/books/fake.cbz")
    assert_eq("rtl", reader:comicInfoDirection(), "YesAndRightToLeft")
    assert_eq("rtl", reader:comicInfoDirection(), "cached")
    reader:close()
end)

test("reader uses a bounded default document cache", function()
    local reader = Cbxy.Reader:new()
    assert_eq(Cbxy.DOC_CACHE_CAPACITY, reader._cache.capacity, "capacity")
    assert_eq(8, reader._cache.capacity, "default capacity")
end)

test("reader bounds its document cache", function()
    if not _G.HAS_JSON then skip("reader bounds its document cache", "no JSON library") return end
    local reader = Cbxy.Reader:new({ doc_cache_capacity = 2 })
    reader:open("/books/fake.cbz")

    reader:panelsForPage(1)
    reader:panelsForPage(2)
    reader:panelsForPage(3)

    assert_eq(2, reader._cache:size(), "bounded")
    reader:close()
end)

test("reader re-parses an evicted document", function()
    if not _G.HAS_JSON then skip("reader re-parses an evicted document", "no JSON library") return end
    local reader = Cbxy.Reader:new({ doc_cache_capacity = 1 })
    reader:open("/books/fake.cbz")

    reader:panelsForPage(1)
    local before = EXTRACT_COUNT["cbxy/page-001.json"] or 0
    reader:panelsForPage(2) -- evicts page 1
    reader:panelsForPage(1)

    assert_true((EXTRACT_COUNT["cbxy/page-001.json"] or 0) > before, "re-parsed")
    assert_eq(1, reader._cache:size(), "still bounded")
    reader:close()
end)

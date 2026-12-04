--[[--
CBXY embedded panel metadata.

A comic can ship authored panel geometry as CBXY v0.2 page documents inside a
reserved `cbxy/` directory of the archive, mirroring each page path:

    MyComic.cbz
    ├── page-001.jpg
    ├── page-002.jpg
    ├── Art/page-003.png
    └── cbxy/
        ├── page-001.json
        ├── page-002.json
        └── Art/page-003.json

Each document looks like:

    {"page": "page-001.jpg", "width": 1680, "height": 2583,
     "readingDirection": "rtl",
     "panels": [{"x": 0.035, "y": 0.058, "w": 0.388, "h": 0.286}, ...]}

Coordinates are normalized fractions with the origin at the top-left, and the
array order is the reading order. `readingDirection` is an optional, advisory
hint (`ltr`, `rtl` or `ttb`): it never changes the authored panel order, but it
tells the plugin which edge advances and how pages without authored panels
should be sorted. Panels are returned exactly as authored — no re-ordering,
merging or dividing — in the `{x, y, w, h}` form this plugin already uses, so
nothing needs converting.

A missing document means "detect with the built-in engine"; an explicit
`"panels": []` means "show the whole page" and suppresses detection for that
page.

The page list is built to match MuPDF's CBZ reader exactly (same extension list,
same natural-sort comparator), because a page index only maps to the right file
name if both agree.
--]]

local logger = require("logger")
local Direction = require("reading_direction")
local BoundedCache = require("bounded_cache")

local Cbxy = {}

-- Keep only a handful of parsed page documents in memory. Reading a page turns
-- to its neighbours, so eight is plenty; evicted pages are simply re-parsed
-- from the archive.
Cbxy.DOC_CACHE_CAPACITY = 8

-- Extensions MuPDF treats as pages.
--
-- The first 21 come from mupdf: source/cbz/mucbz.c (`cbz_ext_list`). `.webp` is
-- NOT in that upstream list, but the MuPDF bundled with KOReader 2026.07.1 does
-- accept it — verified by opening a CBZ with one page per candidate extension:
-- 22 accepted, avif/heic/heif/jxl/jfif rejected. Missing `.webp` here is what
-- silently disabled CBXY for a whole library of webp comics, so keep this list
-- in sync with the reader and let the page-count guard in main.lua catch drift.
local PAGE_EXTENSIONS = {
    "bmp", "gif", "hdp", "j2k", "jb2", "jbig2", "jp2", "jpeg", "jpg", "jpx",
    "jxr", "pam", "pbm", "pgm", "pkm", "png", "pnm", "ppm", "tif", "tiff", "wdp",
    "webp",
}

local METADATA_DIR = "cbxy/"
local COMIC_INFO_NAME = "comicinfo.xml"
-- Bounded scan for the document-wide default. Producers should put
-- `readingDirection` on every page document, so a handful is enough to find it
-- without parsing a whole library page at document open.
local DIRECTION_SCAN_LIMIT = 8

-- MuPDF's `cbz_strnatcmp`: case-insensitive natural comparison, where runs of
-- digits compare as numbers. Reimplemented so our ordering is identical to the
-- one the reader uses. Note it compares the *whole path*, so "Art/page-003.png"
-- sorts by "Art/..." first.
local function is_digit(c)
    return c >= "0" and c <= "9"
end

local function to_upper(c)
    if c >= "a" and c <= "z" then
        return string.char(c:byte() - 32)
    end
    return c
end

function Cbxy.comparePageNames(a, b)
    local i, j = 1, 1
    while i <= #a or j <= #b do
        local ca, cb = a:sub(i, i), b:sub(j, j)
        local x, y
        if is_digit(ca) and is_digit(cb) then
            x = 0
            while i <= #a and is_digit(a:sub(i, i)) do
                x = x * 10 + tonumber(a:sub(i, i))
                i = i + 1
            end
            y = 0
            while j <= #b and is_digit(b:sub(j, j)) do
                y = y * 10 + tonumber(b:sub(j, j))
                j = j + 1
            end
        else
            x, y = to_upper(ca), to_upper(cb)
            i, j = i + 1, j + 1
        end
        if x < y then return -1 end
        if x > y then return 1 end
    end
    return 0
end

--[[--
Boolean predicate for `table.sort`, which expects `is_less(a, b)` rather than a
C-style -1/0/1 result. (In Lua, 0 is truthy, so passing comparePageNames
directly makes every element "less than" every other one and the sort aborts
with "invalid order function".)
--]]
function Cbxy.pageOrderLess(a, b)
    return Cbxy.comparePageNames(a, b) < 0
end

--[[--
Mirrors MuPDF's extension check, which looks at the last dot of the *whole*
path (`strrchr`), not just of the basename. Returns the lowercase extension
including the dot, or nil.
--]]
local function extension_of(name)
    local dot = name:match(".*()%.")
    if not dot then return nil end
    return name:sub(dot):lower()
end

function Cbxy.isPageEntry(name)
    local ext = extension_of(name)
    if not ext then return false end
    for _i, candidate in ipairs(PAGE_EXTENSIONS) do
        if ext == "." .. candidate then return true end
    end
    return false
end

function Cbxy.normalizePath(path)
    local parts = {}
    for part in path:gsub("\\", "/"):gmatch("[^/]+") do
        if part ~= "." then parts[#parts + 1] = part end
    end
    return table.concat(parts, "/")
end

function Cbxy.isMetadataEntry(name)
    local normalized = Cbxy.normalizePath(name):lower()
    return normalized:sub(1, #METADATA_DIR) == METADATA_DIR
        and normalized:sub(-5) == ".json"
end

--[[--
Metadata entry name for a page path: `Art/page-003.png` -> `cbxy/Art/page-003.json`.
--]]
function Cbxy.metadataNameFor(page_name)
    local normalized = Cbxy.normalizePath(page_name)
    local slash = normalized:match(".*()/") or 0
    local dot = normalized:match(".*()%.")
    local stem
    if dot and dot > slash then
        stem = normalized:sub(1, dot - 1)
    else
        stem = normalized
    end
    return METADATA_DIR .. stem .. ".json"
end

local function as_number(value)
    if type(value) == "number" and value == value then return value end -- reject NaN
    return nil
end

--[[--
Validates and clamps one authored panel. Returns nil when the box is unusable,
matching the reference parser's behaviour.
--]]
function Cbxy.sanitizePanel(panel)
    if type(panel) ~= "table" then return nil end
    local x, y, w, h = as_number(panel.x), as_number(panel.y), as_number(panel.w), as_number(panel.h)
    if not (x and y and w and h) then return nil end
    if w <= 0 or h <= 0 then return nil end

    local left = math.max(0, math.min(1, x))
    local top = math.max(0, math.min(1, y))
    local right = math.max(0, math.min(1, x + w))
    local bottom = math.max(0, math.min(1, y + h))
    if right <= left or bottom <= top then return nil end

    return { x = left, y = top, w = right - left, h = bottom - top }
end

--[[--
Turns a decoded CBXY document into `{panels = {...}}`.

Returns nil when the document is malformed (so the caller falls back to
detection). An explicitly empty `panels` array is valid and returns
`{panels = {}}`: the author asked for the whole page.
--]]
function Cbxy.fromTable(dto)
    if type(dto) ~= "table" then return nil end
    local raw = dto.panels
    if type(raw) ~= "table" then return nil end

    local reading_direction = Direction.normalize(dto.readingDirection)

    if next(raw) == nil then
        return { panels = {}, reading_direction = reading_direction }
    end

    local panels = {}
    for _i, entry in ipairs(raw) do
        local panel = Cbxy.sanitizePanel(entry)
        if panel then panels[#panels + 1] = panel end
    end

    -- A non-empty array whose boxes are all unusable is malformed metadata, not an
    -- intentional "whole page": let the caller fall back to detection.
    if #panels == 0 then return nil end
    return { panels = panels, reading_direction = reading_direction }
end

--[[--
Parses CBXY JSON text. [decode] is injectable for tests; it defaults to
KOReader's bundled `json` module, loaded lazily so the rest of this file can be
unit-tested without it.
--]]
function Cbxy.parse(text, decode)
    if type(text) ~= "string" or text == "" then return nil end

    if not decode then
        local ok, json = pcall(require, "json")
        if not ok or not json or not json.decode then return nil end
        decode = json.decode
    end

    local ok, dto = pcall(decode, text)
    if not ok or type(dto) ~= "table" then return nil end
    return Cbxy.fromTable(dto)
end

--[[--
Reads CBXY metadata out of one archive.

Usage:

    local reader = Cbxy.Reader:new()
    if reader:open(path) and reader:hasMetadata() then
        local panels = reader:panelsForPage(page_index)  -- nil = no metadata
    end

`panelsForPage` returns nil when the page has no document (detect), or a list
(when the document says `"panels": []`). Parsed documents are cached.
--]]
Cbxy.Reader = {}
Cbxy.Reader.__index = Cbxy.Reader

function Cbxy.Reader:new(o)
    local reader = o or {}
    reader.page_names = {}
    reader.metadata = {}  -- lowercased normalized path -> real entry path
    reader._cache = BoundedCache:new(reader.doc_cache_capacity or Cbxy.DOC_CACHE_CAPACITY)
    reader.comicinfo_entry = nil
    reader._document_direction = nil
    reader._document_direction_checked = false
    reader._comicinfo_direction = nil
    reader._comicinfo_direction_checked = false
    return setmetatable(reader, Cbxy.Reader)
end

function Cbxy.Reader:open(path)
    local ok, Archiver = pcall(require, "ffi/archiver")
    if not ok or not Archiver then
        logger.warn("CBXY: ffi/archiver is not available on this build")
        return false
    end

    self._cache:clear()

    self.arc = Archiver.Reader:new()
    local opened = self.arc:open(path)
    if not opened then
        logger.warn("CBXY: could not open archive " .. tostring(path))
        self.arc = nil
        return false
    end

    for entry in self.arc:iterate() do
        if entry.mode == "file" then
            local normalized = Cbxy.normalizePath(entry.path)
            if Cbxy.isPageEntry(entry.path) then
                self.page_names[#self.page_names + 1] = entry.path
            elseif Cbxy.isMetadataEntry(entry.path) then
                self.metadata[normalized:lower()] = entry.path
            elseif normalized:lower() == COMIC_INFO_NAME and not self.comicinfo_entry then
                -- ComicInfo.xml lives at the archive root. It is a fallback for
                -- the reading direction when the CBXY page documents omit it.
                self.comicinfo_entry = entry.path
            end
        end
    end

    table.sort(self.page_names, Cbxy.pageOrderLess)
    return true
end

function Cbxy.Reader:hasMetadata()
    return next(self.metadata) ~= nil
end

function Cbxy.Reader:metadataCount()
    local count = 0
    for _name in pairs(self.metadata) do count = count + 1 end
    return count
end

function Cbxy.Reader:pageCount()
    return #self.page_names
end

function Cbxy.Reader:pageName(index)
    return self.page_names[index]
end

--[[--
Parsed CBXY document for [index] (1-based), or nil when the page has none.

Documents are cached, including the optional `reading_direction`. When a
document declares one, it also becomes the document-wide default until another
source provides a better one.
--]]
function Cbxy.Reader:pageDocument(index)
    local page_name = self.page_names[index]
    if not page_name then return nil end

    local wanted = Cbxy.metadataNameFor(page_name):lower()
    local entry = self.metadata[wanted]
    if not entry then return nil end

    local cached = self._cache:get(entry)
    if cached == false then return nil end
    if cached then
        if cached.reading_direction and not self._document_direction then
            self._document_direction = cached.reading_direction
        end
        return cached
    end

    local ok, content = pcall(self.arc.extractToMemory, self.arc, entry)
    if not ok or type(content) ~= "string" then
        logger.warn("CBXY: could not read " .. tostring(entry))
        self._cache:set(entry, false)
        return nil
    end

    local parsed = Cbxy.parse(content)
    if not parsed then
        logger.warn("CBXY: ignoring malformed metadata in " .. tostring(entry))
        self._cache:set(entry, false)
        return nil
    end

    self._cache:set(entry, parsed)
    if parsed.reading_direction and not self._document_direction then
        self._document_direction = parsed.reading_direction
    end
    return parsed
end

--[[--
Authored panels for [index] (1-based), or nil when the page has no CBXY document.
--]]
function Cbxy.Reader:panelsForPage(index)
    local doc = self:pageDocument(index)
    return doc and doc.panels
end

--[[--
The page's own `readingDirection`, or nil when it has no document or does not
declare one.
--]]
function Cbxy.Reader:directionForPage(index)
    local doc = self:pageDocument(index)
    return doc and doc.reading_direction
end

--[[--
Document-wide direction: the first valid `readingDirection` found in the page
documents. A page-level value still takes precedence over this default.
--]]
function Cbxy.Reader:documentReadingDirection()
    if self._document_direction_checked then
        return self._document_direction
    end
    self._document_direction_checked = true

    -- A page document parsed earlier may already have supplied the default.
    if self._document_direction then return self._document_direction end

    local limit = math.min(self:pageCount(), DIRECTION_SCAN_LIMIT)
    for index = 1, limit do
        local direction = self:directionForPage(index)
        if direction then
            self._document_direction = direction
            return direction
        end
    end
    return self._document_direction
end

--[[--
Reading direction declared by ComicInfo.xml, when the archive has one.
--]]
function Cbxy.Reader:comicInfoDirection()
    if self._comicinfo_direction_checked then
        return self._comicinfo_direction
    end
    self._comicinfo_direction_checked = true

    if not self.comicinfo_entry then return nil end

    local ok, content = pcall(self.arc.extractToMemory, self.arc, self.comicinfo_entry)
    if not ok or type(content) ~= "string" then
        logger.warn("CBXY: could not read " .. tostring(self.comicinfo_entry))
        return nil
    end

    self._comicinfo_direction = Direction.fromComicInfo(content)
    return self._comicinfo_direction
end

function Cbxy.Reader:close()
    if self.arc and self.arc.close then
        pcall(self.arc.close, self.arc)
    end
    self.arc = nil
    self.page_names = {}
    self.metadata = {}
    self._cache:clear()
    self.comicinfo_entry = nil
    self._document_direction = nil
    self._document_direction_checked = false
    self._comicinfo_direction = nil
    self._comicinfo_direction_checked = false
end

return Cbxy

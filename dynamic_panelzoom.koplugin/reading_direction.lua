--[[--
Reading-direction helpers.

CBXY v0.2 page documents may carry an optional `readingDirection` field with
`"ltr"`, `"rtl"` or `"ttb"`. This module keeps the parsing, validation and the
precedence rules independent from the archive reader and from KOReader, so they
can be unit-tested.

Precedence, highest first:

1. the current page's `readingDirection`;
2. the document-wide default (the first valid value found in its page documents);
3. `ComicInfo.xml` (`<Manga>YesAndRightToLeft</Manga>` means RTL);
4. the plugin's manual setting;
5. `"ltr"`.
--]]

local Direction = {}

local VALID = {
    ltr = true,
    rtl = true,
    ttb = true,
}

local function trim(value)
    return value:match("^%s*(.-)%s*$")
end

--[[--
Normalizes a direction value. Returns `"ltr"`, `"rtl"`, `"ttb"` or nil.

Case and surrounding whitespace are ignored; unknown values are treated as
unspecified, as required by the CBXY specification.
--]]
function Direction.normalize(value)
    if type(value) ~= "string" then return nil end
    local normalized = trim(value):lower()
    if VALID[normalized] then return normalized end
    return nil
end

--[[--
Reads the reading direction declared by a ComicInfo.xml document.

`YesAndRightToLeft` is the only value that explicitly means right-to-left.
`No` explicitly means left-to-right. `Yes` says "manga" without stating a
direction, so it is treated as unspecified and the plugin setting is used.
--]]
function Direction.fromComicInfo(xml)
    if type(xml) ~= "string" or xml == "" then return nil end

    -- Lowercasing the whole document makes the tag match case-insensitive
    -- without needing a full XML parser.
    local lower = xml:lower()
    local value = lower:match("<%s*manga%s*>%s*([^<]-)%s*</%s*manga%s*>")
    if not value then return nil end

    value = trim(value)
    if value == "yesandrighttoleft" then return "rtl" end
    if value == "no" then return "ltr" end
    return nil
end

--[[--
Resolves the effective direction from the available sources.

Each source may be nil or an invalid value; invalid values are skipped. Returns
the direction and the name of the source that provided it (`page`, `document`,
`comicinfo`, `plugin` or `default`).
--]]
function Direction.resolve(page, document, comicinfo, plugin)
    local direction = Direction.normalize(page)
    if direction then return direction, "page" end

    direction = Direction.normalize(document)
    if direction then return direction, "document" end

    direction = Direction.normalize(comicinfo)
    if direction then return direction, "comicinfo" end

    direction = Direction.normalize(plugin)
    if direction then return direction, "plugin" end

    return "ltr", "default"
end

return Direction

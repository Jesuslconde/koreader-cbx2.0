--[[--
Reading-direction parsing and precedence tests.

The module is pure Lua: it does not touch the archive, KOReader or the plugin
settings file, so these tests run on a plain Lua interpreter.
--]]

local Direction = require("reading_direction")

test("normalizes the CBXY direction values", function()
    assert_eq("ltr", Direction.normalize("ltr"), "ltr")
    assert_eq("rtl", Direction.normalize("rtl"), "rtl")
    assert_eq("ttb", Direction.normalize("ttb"), "ttb")
    assert_eq("rtl", Direction.normalize("  RTL  "), "case and whitespace")
end)

test("treats unknown directions as unspecified", function()
    assert_nil(Direction.normalize("right-to-left"), "long form")
    assert_nil(Direction.normalize(""), "empty")
    assert_nil(Direction.normalize(nil), "nil")
    assert_nil(Direction.normalize(1), "not a string")
    assert_eq("ttb", Direction.normalize("ttb "), "trims trailing space")
end)

test("reads an explicit right-to-left ComicInfo", function()
    local xml = "<ComicInfo><Manga>YesAndRightToLeft</Manga></ComicInfo>"
    assert_eq("rtl", Direction.fromComicInfo(xml), "YesAndRightToLeft")
end)

test("reads an explicit left-to-right ComicInfo", function()
    local xml = "<ComicInfo><Manga>No</Manga></ComicInfo>"
    assert_eq("ltr", Direction.fromComicInfo(xml), "No")
end)

test("leaves ambiguous ComicInfo values unspecified", function()
    assert_nil(Direction.fromComicInfo("<ComicInfo><Manga>Yes</Manga></ComicInfo>"), "Yes")
    assert_nil(Direction.fromComicInfo("<ComicInfo><Manga>Unknown</Manga></ComicInfo>"), "Unknown")
    assert_nil(Direction.fromComicInfo("<ComicInfo></ComicInfo>"), "missing tag")
    assert_nil(Direction.fromComicInfo("not xml"), "garbage")
    assert_nil(Direction.fromComicInfo(nil), "nil")
end)

test("is case-insensitive about ComicInfo tags and values", function()
    local xml = "<comicinfo><MANGA> yesandrighttoleft </MANGA></comicinfo>"
    assert_eq("rtl", Direction.fromComicInfo(xml), "mixed case")
end)

test("resolves page metadata first", function()
    local direction, source = Direction.resolve("rtl", "ltr", "ltr", "ltr")
    assert_eq("rtl", direction, "direction")
    assert_eq("page", source, "source")
end)

test("falls back through document, ComicInfo and plugin", function()
    local direction, source = Direction.resolve(nil, "ttb", "ltr", "ltr")
    assert_eq("ttb", direction, "document")
    assert_eq("document", source, "document source")

    direction, source = Direction.resolve(nil, nil, "rtl", "ltr")
    assert_eq("rtl", direction, "comicinfo")
    assert_eq("comicinfo", source, "comicinfo source")

    direction, source = Direction.resolve(nil, nil, nil, "rtl")
    assert_eq("rtl", direction, "plugin")
    assert_eq("plugin", source, "plugin source")
end)

test("defaults to ltr when no source declares a direction", function()
    local direction, source = Direction.resolve(nil, nil, nil, nil)
    assert_eq("ltr", direction, "default direction")
    assert_eq("default", source, "default source")

    direction, source = Direction.resolve("nope", "nope", "nope", "nope")
    assert_eq("ltr", direction, "invalid values are ignored")
    assert_eq("default", source, "invalid values source")
end)

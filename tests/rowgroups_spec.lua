local RowGroups = require("rowgroups")

local function panel(x, y, w, h)
    return { x = x, y = y, w = w, h = h }
end

local function summary(list)
    local out = {}
    for i, p in ipairs(list) do
        out[i] = string.format("%.2f,%.2f,%.2f,%.2f", p.x, p.y, p.w, p.h)
    end
    return table.concat(out, " | ")
end

test("two panels side by side become one row", function()
    local grouped = RowGroups.group({
        panel(0.03, 0.05, 0.45, 0.40),
        panel(0.52, 0.05, 0.45, 0.40),
    })
    assert_eq(1, #grouped, "one unit: " .. summary(grouped))
    assert_near(0.03, grouped[1].x, "left")
    assert_near(0.05, grouped[1].y, "top")
    assert_near(0.94, grouped[1].w, "width spans both")
    assert_near(0.40, grouped[1].h, "height")
end)

test("a 2x2 grid becomes two rows", function()
    local grouped = RowGroups.group({
        panel(0.03, 0.05, 0.45, 0.35),
        panel(0.52, 0.05, 0.45, 0.35),
        panel(0.03, 0.55, 0.45, 0.35),
        panel(0.52, 0.55, 0.45, 0.35),
    })
    assert_eq(2, #grouped, "two units: " .. summary(grouped))
    assert_near(0.05, grouped[1].y, "first row top")
    assert_near(0.55, grouped[2].y, "second row top")
    assert_near(0.94, grouped[1].w, "first row spans both columns")
end)

test("rows are returned top to bottom regardless of input order", function()
    local grouped = RowGroups.group({
        panel(0.03, 0.60, 0.45, 0.30),
        panel(0.03, 0.05, 0.45, 0.30),
        panel(0.52, 0.05, 0.45, 0.30),
    })
    assert_eq(2, #grouped, "two units: " .. summary(grouped))
    assert_near(0.05, grouped[1].y, "top row first")
    assert_near(0.60, grouped[2].y, "bottom row second")
end)

test("panels of different heights in one row still group", function()
    local grouped = RowGroups.group({
        panel(0.03, 0.05, 0.45, 0.30),
        panel(0.52, 0.08, 0.45, 0.24),
    })
    assert_eq(1, #grouped, "one unit: " .. summary(grouped))
    assert_near(0.05, grouped[1].y, "top is the highest panel")
    -- union of [0.05, 0.35] and [0.08, 0.32]
    assert_near(0.30, grouped[1].h, "height is the union")
end)

test("a tall panel spanning two rows stays on its own", function()
    -- Tall left panel (height 0.9) next to two stacked right panels.
    local grouped = RowGroups.group({
        panel(0.03, 0.02, 0.45, 0.90),
        panel(0.52, 0.05, 0.45, 0.35),
        panel(0.52, 0.55, 0.45, 0.35),
    })
    assert_eq(3, #grouped, "tall panel not merged into a row: " .. summary(grouped))
end)

test("a single panel is left untouched", function()
    local panels = { panel(0.1, 0.1, 0.8, 0.8) }
    assert_eq(panels, RowGroups.group(panels), "same table")
end)

test("an empty list is left untouched", function()
    assert_eq(0, #RowGroups.group({}), "empty")
end)

test("when nothing can be grouped the input is returned", function()
    -- One panel per row (a single column of panels).
    local panels = {
        panel(0.1, 0.02, 0.8, 0.25),
        panel(0.1, 0.35, 0.8, 0.25),
        panel(0.1, 0.68, 0.8, 0.25),
    }
    assert_eq(panels, RowGroups.group(panels), "same table")
end)

test("union boxes stay within the page", function()
    local grouped = RowGroups.group({
        panel(0.00, 0.00, 0.50, 0.40),
        panel(0.50, 0.00, 0.50, 0.40),
    })
    local p = grouped[1]
    assert_true(p.x >= 0 and p.y >= 0, "origin")
    assert_true(p.x + p.w <= 1.0001 and p.y + p.h <= 1.0001, "bounded")
end)

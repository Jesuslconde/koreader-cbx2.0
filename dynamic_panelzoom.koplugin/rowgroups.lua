--[[--
Row grouping for wide (landscape) viewports.

On a portrait screen a single panel is the right unit: it is taller than wide, so
it fills the display. On a landscape screen the same panel is a narrow strip in
the middle of a wide display, wasting most of it. The natural unit there is the
*row*: all the panels the author laid out side by side.

This module turns an ordered panel list into row units, purely from geometry:

- a row is a cluster of panels whose vertical centres are close together
  (relative to the median panel height);
- a "tall" panel (much higher than the median) is kept as its own unit, because
  it usually spans two rows and would otherwise inflate a cluster's bounding box
  into most of the page;
- each row's box is the union of its panels, so gutters and bubbles between them
  come along for the ride;
- rows are returned in top-to-bottom order, which is reading order.

It is a heuristic, and deliberately a small one. Where it guesses wrong (a tall
panel that belongs to one row, or an intentional grouping) the author needs a
way to say so — that is what an explicit grouping field in CBXY is for.
--]]

local RowGroups = {}

local function median(values, count)
    if count == 0 then return nil end
    -- `values` is sorted in place by the caller.
    return values[math.floor((count + 1) / 2)]
end

local function unionBox(members)
    local x0, y0, x1, y1 = 1, 1, 0, 0
    for _i, item in ipairs(members) do
        local p = item.panel
        if p.x < x0 then x0 = p.x end
        if p.y < y0 then y0 = p.y end
        if p.x + p.w > x1 then x1 = p.x + p.w end
        if p.y + p.h > y1 then y1 = p.y + p.h end
    end
    return { x = x0, y = y0, w = x1 - x0, h = y1 - y0 }
end

--[[--
Groups [panels] into rows.

@param panels ordered list of `{x, y, w, h}` boxes (normalized).
@param options optional table:
  - `tall_factor` (default 1.6): a panel this many times taller than the median
    is treated as its own unit.
  - `center_band` (default 0.5): panels whose vertical centres differ by at most
    this fraction of the median height belong to the same row.
@return a new ordered list of boxes (one per row). When nothing can be grouped
        (fewer than two panels, or every panel is its own row) the input list is
        returned unchanged.
--]]
function RowGroups.group(panels, options)
    options = options or {}
    local count = #panels
    if count < 2 then return panels end

    local heights = {}
    for i = 1, count do heights[i] = panels[i].h end
    table.sort(heights)
    local med = median(heights, count)
    if not med or med <= 0 then return panels end

    local tall_factor = options.tall_factor or 1.6
    local center_band = options.center_band or 0.5
    local threshold = center_band * med

    local items = {}
    for i = 1, count do
        local p = panels[i]
        items[i] = {
            index = i,
            panel = p,
            center = p.y + p.h / 2,
            tall = p.h > tall_factor * med,
        }
    end
    table.sort(items, function(a, b)
        if a.center ~= b.center then return a.center < b.center end
        return a.index < b.index
    end)

    local clusters = {}
    for _i, item in ipairs(items) do
        if item.tall then
            clusters[#clusters + 1] = { members = { item }, standalone = true, center = item.center }
        else
            local target, best = nil, nil
            for _j, cluster in ipairs(clusters) do
                if not cluster.standalone then
                    local distance = math.abs(cluster.center - item.center)
                    if distance <= threshold and (best == nil or distance < best) then
                        target, best = cluster, distance
                    end
                end
            end
            if target then
                target.members[#target.members + 1] = item
                local sum = 0
                for _k, member in ipairs(target.members) do sum = sum + member.center end
                target.center = sum / #target.members
            else
                clusters[#clusters + 1] = { members = { item }, center = item.center }
            end
        end
    end

    if #clusters == count then return panels end

    for _i, cluster in ipairs(clusters) do
        cluster.box = unionBox(cluster.members)
    end
    table.sort(clusters, function(a, b)
        if a.box.y ~= b.box.y then return a.box.y < b.box.y end
        return a.box.x < b.box.x
    end)

    local grouped = {}
    for _i, cluster in ipairs(clusters) do
        grouped[#grouped + 1] = cluster.box
    end
    return grouped
end

return RowGroups

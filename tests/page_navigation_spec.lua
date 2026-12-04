--[[--
Page navigation tests for main.lua.

The panel viewer keeps a page covered while KOReader turns the page underneath.
The transition is event-driven: changePage() asks ReaderPaging to turn, and the
plugin reacts to the resulting PageUpdate in a nextTick callback. These tests
drive that flow without a device by stubbing the few KOReader modules main.lua
requires at load time.

They cover the two page boundaries: last panel -> first panel of the next page,
and first panel -> last panel of the previous page. The latter also runs with a
duplicate PageUpdate, which used to make the deferred callback lose the reading
direction and jump to the first panel instead.
--]]

package.preload["logger"] = function()
    return { info = function() end, warn = function() end, dbg = function() end, err = function() end }
end
package.preload["gettext"] = function() return function(s) return s end end
package.preload["ui/geometry"] = function() return { new = function(_, o) return o or {} end } end
package.preload["ui/gesturerange"] = function() return { new = function(_, o) return o or {} end } end
package.preload["ui/widget/container/widgetcontainer"] = function()
    local WidgetContainer = {}
    function WidgetContainer:extend(proto)
        proto = proto or {}
        proto.__index = proto
        return proto
    end
    return WidgetContainer
end
package.preload["ui/widget/infomessage"] = function() return {} end
package.preload["ui/widget/confirmbox"] = function() return {} end
package.preload["panel_viewer"] = function() return {} end
package.preload["dispatcher"] = function() return {} end
package.preload["util"] = function() return {} end
package.preload["datastorage"] = function() return {} end

local Screen = { sw_dithering = false }
function Screen:getWidth() return 600 end
function Screen:getHeight() return 800 end
package.preload["device"] = function()
    return { screen = Screen, hasKeys = function() return false end }
end

local UIManager = { currently_scrolling = false, now = 0, tasks = {} }
function UIManager:scheduleIn(seconds, action)
    table.insert(self.tasks, { time = self.now + seconds, action = action })
end
function UIManager:nextTick(action) self:scheduleIn(0, action) end
function UIManager:run()
    while #self.tasks > 0 do
        table.sort(self.tasks, function(a, b) return a.time < b.time end)
        local task = table.remove(self.tasks, 1)
        self.now = task.time
        task.action()
    end
end
function UIManager:setDirty() end
function UIManager:show() end
function UIManager:close() end
function UIManager:avoidFlashOnNextRepaint() end
function UIManager:sendEvent() end
package.preload["ui/uimanager"] = function() return UIManager end

package.loaded["main"] = nil
local PanelZoomIntegration = require("main")

-- Build a plugin wired to a fake ReaderUI. PageUpdate is delivered exactly like
-- ReaderUI does it: ReaderView and ReaderPaging update their state first, then
-- every module (the plugin included) receives the event in registration order.
local function new_plugin(panels_by_page, updates_per_turn)
    local plugin = setmetatable({}, { __index = PanelZoomIntegration })
    plugin.current_panels = {}
    plugin.current_panel_index = 1
    plugin.last_page_seen = -1
    plugin._panel_cache = {}
    plugin._is_changing_page = false
    plugin._page_change_diff = nil
    plugin._preloaded_image = nil
    plugin._preloaded_panel_index = nil
    plugin._is_switching = false
    plugin.reading_direction_override = "ltr"
    plugin.panelzoom_tap_forward_zone = "auto"
    -- Keep these tests independent from the archive reader: direction resolution
    -- is covered by direction_spec.lua and cbxy_spec.lua.
    plugin.resolveReadingDirection = function(self)
        return self.reading_direction_override or "ltr", "plugin"
    end

    local view = { state = { page = 1 } }
    local paging = { current_page = 1 }

    local ui = {
        view = view,
        paging = paging,
        document = {
            file = "test.cbz",
            info = { has_pages = true },
            getPageCount = function() return 100 end,
            getNativePageDimensions = function() return { w = 1000, h = 1500 } end,
        },
        highlight = {},
        doc_settings = {
            readSetting = function() end,
            saveSetting = function() end,
        },
    }
    ui.handleEvent = function(_, event)
        if event.name ~= "PageUpdate" then return end
        local page = event.args[1]
        view.state.page = page
        paging.current_page = page
        plugin.onPageUpdate(nil, page)
    end

    function paging:onGotoViewRel(diff)
        local target = self.current_page + diff
        -- Some readers deliver the page update more than once for one turn.
        for _ = 1, updates_per_turn or 1 do
            ui:handleEvent({ name = "PageUpdate", args = { target } })
        end
    end

    plugin.ui = ui
    plugin.onPageUpdate = function(_, new_page_no)
        plugin:handlePageUpdate(new_page_no)
    end

    -- Only the navigation state is under test; rendering is out of scope.
    plugin.importToggleZoomPanels = function(self)
        local page = self:getSafePageNumber()
        self.current_panels = {}
        for i = 1, panels_by_page[page] or 0 do
            self.current_panels[i] = { x = 0, y = (i - 1) / 10, w = 1, h = 0.1 }
        end
    end
    plugin.displayCurrentPanel = function(self)
        self.displayed = { page = self.ui.view.state.page, index = self.current_panel_index }
        return true
    end
    plugin.checkAndIntegratePanelZoom = function() end
    plugin.cleanupPreloadedImage = function() end
    plugin.preloadNextPanel = function() end
    plugin.saveResumePosition = function() end

    plugin:enterPage(2)
    return plugin
end

function PanelZoomIntegration:enterPage(page)
    self.ui.view.state.page = page
    self.ui.paging.current_page = page
    self.last_page_seen = page
    self:importToggleZoomPanels()
    self.current_panel_index = 1
end

local PANELS = { [1] = 4, [2] = 3, [3] = 5 }

test("backward from the first panel lands on the last panel of the previous page", function()
    local p = new_plugin(PANELS)
    p:handleTapLeft()
    UIManager:run()
    assert_eq(1, p.displayed.page, "page")
    assert_eq(4, p.displayed.index, "panel index")
end)

test("forward from the last panel lands on the first panel of the next page", function()
    local p = new_plugin(PANELS)
    p:enterPage(1)
    p.current_panel_index = #p.current_panels
    p:handleTapRight()
    UIManager:run()
    assert_eq(2, p.displayed.page, "page")
    assert_eq(1, p.displayed.index, "panel index")
end)

test("a duplicate PageUpdate does not flip a backward turn to the first panel", function()
    local p = new_plugin(PANELS, 2)
    p:handleTapLeft()
    UIManager:run()
    assert_eq(1, p.displayed.page, "page")
    assert_eq(4, p.displayed.index, "panel index")
end)

test("rtl advances with the left edge and rewinds with the right edge", function()
    local p = new_plugin(PANELS)
    p.reading_direction_override = "rtl"

    p:handleTapLeft()
    UIManager:run()
    assert_eq(2, p.displayed.page, "same page")
    assert_eq(2, p.displayed.index, "forward one panel")

    p:enterPage(2)
    p:handleTapRight()
    UIManager:run()
    assert_eq(1, p.displayed.page, "back one page")
    assert_eq(4, p.displayed.index, "last panel")
end)

test("ttb keeps the left edge as backward", function()
    local p = new_plugin(PANELS)
    p.reading_direction_override = "ttb"
    p:handleTapLeft()
    UIManager:run()
    assert_eq(1, p.displayed.page, "page")
    assert_eq(4, p.displayed.index, "panel index")
end)

test("a document direction overrides the plugin setting", function()
    local p = new_plugin(PANELS)
    p.reading_direction_override = "ltr"
    p.resolveReadingDirection = function(self) return "rtl", "document" end

    p:handleTapLeft()
    UIManager:run()
    assert_eq(2, p.displayed.page, "same page")
    assert_eq(2, p.displayed.index, "forward one panel")
end)

test("page, document, ComicInfo and plugin directions resolve in order", function()
    local p = new_plugin(PANELS)
    p.resolveReadingDirection = nil -- use the real resolver
    p._cbxy_doc_path = "test.cbz"
    p._cbxy_reader = {
        directionForPage = function(_, page) if page == 2 then return "rtl" end end,
        documentReadingDirection = function() return "ltr" end,
        comicInfoDirection = function() return "ttb" end,
    }

    local direction, source = p:resolveReadingDirection(2)
    assert_eq("rtl", direction, "page wins")
    assert_eq("page", source, "page source")

    direction, source = p:resolveReadingDirection(1)
    assert_eq("ltr", direction, "document default")
    assert_eq("document", source, "document source")

    p._cbxy_reader.documentReadingDirection = function() return nil end
    direction, source = p:resolveReadingDirection(1)
    assert_eq("ttb", direction, "ComicInfo")
    assert_eq("comicinfo", source, "ComicInfo source")

    p._cbxy_reader.comicInfoDirection = function() return nil end
    p._comicinfo_direction_checked = false
    p.reading_direction_override = "rtl"
    direction, source = p:resolveReadingDirection(1)
    assert_eq("rtl", direction, "plugin fallback")
    assert_eq("plugin", source, "plugin source")
end)

test("loading a document clears the previous panel cache", function()
    local p = new_plugin(PANELS)
    p._panel_cache = { ["old.cbz"] = { ["rtl:portrait"] = {} } }

    p:onCbxyDocumentLoaded()

    assert_nil(p._panel_cache["old.cbz"], "old document cache cleared")
    assert_eq(0, next(p._panel_cache) and 1 or 0, "cache empty")
end)

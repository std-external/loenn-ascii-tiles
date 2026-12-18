-- Headless test of Loenn/tools/asciiToTiles.lua (the standalone tool plugin).
-- Runs the plugin against the real structs.room / structs.tiles / utils.matrix of a Clöver
-- (LoennUltra) or Lönn source tree, with every editor-only module stubbed.
--
--   LOENN_SRC=/path/to/LoennUltra/src luajit test/test_tool_plugin.lua
--   LOENN_SRC=/path/to/Loenn-love-extracted luajit test/test_tool_plugin.lua

local loennSrc = os.getenv("LOENN_SRC") or "/var/cache/orange-tmp/LoennUltra/src"
package.path = loennSrc .. "/?.lua;" .. loennSrc .. "/?/?.lua;" .. package.path

-- ------------------------------------------------------------------ Lua polyfills the editor provides
function string:split(sep)
    local parts = {}
    local start = 1
    while true do
        local i = self:find(sep, start, true)
        if not i then
            parts[#parts + 1] = self:sub(start)
            break
        end
        parts[#parts + 1] = self:sub(start, i - 1)
        start = i + #sep
    end
    return function() return parts end
end
if not table.clear then function table.clear(t) for k in pairs(t) do t[k] = nil end end end
if not table.flip then function table.flip(t) local r = {} for k, v in pairs(t) do r[v] = k end return r end end
if not table.keys then function table.keys(t) local r = {} for k in pairs(t) do r[#r + 1] = k end return r end end

-- ------------------------------------------------------------------ stubs
local notifications, warnings = {}, {}
local snapshots = {}
local invalidated = {}

local function deepcopy(v)
    if type(v) ~= "table" then return v end
    local r = {}
    for k, x in pairs(v) do r[k] = deepcopy(x) end
    return r
end

local currentRoom = nil
local fakeUtils = {
    deepcopy = deepcopy,
    newTable = function() return {} end,
    typeof = function(v)
        if type(v) == "table" and v._type then return v._type end
        return type(v)
    end,
    splitUTF8 = function(s)
        local r = {}
        for i = 1, #s do r[i] = s:sub(i, i) end
        return r
    end,
    getRoomAtCoords = function(x, y, map) return currentRoom end,
    fileExtension = function(p) return p:match("%.([^./\\]+)$") or "" end,
    contains = function(t, v) for _, x in ipairs(t) do if x == v then return true end end return false end,
    humanizeVariableName = function(s) return s end,
}
package.preload["utils"] = function() return fakeUtils end

local pendingLate = {}
local fakeWindow = { layout = function() end, layoutLate = function() end, addChild = function() end }

package.preload["loaded_state"] = function()
    return {
        map = { rooms = {} },
        getSelectedRoom = function() return currentRoom end,
        selectItem = function() end,
    }
end
package.preload["viewport_handler"] = function()
    return {
        getMapCoordinates = function(x, y) return x, y end,
        getMousePosition = function() return 0, 0 end,
        drawRelativeTo = function(_, _, f) f() end,
    }
end
package.preload["configs"] = function() return { editor = { toolActionButton = 1 } } end
package.preload["consts.colors"] = function() return { brushColor = {1, 1, 1, 1} } end
package.preload["utils.drawing"] = function() return { callKeepOriginalColor = function(f) f() end } end
package.preload["history"] = function()
    return { addSnapshot = function(s) snapshots[#snapshots + 1] = s end }
end
package.preload["snapshot_utils"] = function()
    return {
        roomSnapshot = function(room, description, before, after)
            return { description = description, room = room, before = before, after = after }
        end,
        multiSnapshot = function(description, list)
            return { description = description, snapshots = list }
        end,
    }
end
package.preload["celeste_render"] = function()
    return { invalidateRoomCache = function(room) invalidated[#invalidated + 1] = room end }
end
package.preload["ui.notification"] = function()
    return { notify = function(text) notifications[#notifications + 1] = tostring(text) end }
end
package.preload["logging"] = function()
    return { warning = function(text) warnings[#warnings + 1] = tostring(text) end, info = function() end }
end
package.preload["ui"] = function()
    return {
        root = { recollect = function() end, addChild = function() end,
            _windowGroup = { addChild = function(self, w) self.lastWindow = w end } },
        runLate = function(cb) pendingLate[#pendingLate + 1] = cb end,
    }
end
package.preload["ui.elements"] = function()
    return { window = function(title, body) fakeWindow.title = title; fakeWindow.body = body; return fakeWindow end, group = function(t) return t or {} end }
end
package.preload["ui.widgets.utils"] = function()
    return {
        addWindowCloseButton = function(w, cb) fakeWindow.closeCallback = cb end,
        preventOutOfBoundsMovement = function() end,
        consumeKeyboardEvents = function() end,
        centerWindow = function() end,
        closeWindow = function(w) fakeWindow.closed = true; if w.closeCallback then w.closeCallback(w) end end,
    }
end
package.preload["ui.ui_root"] = function()
    return {}
end

-- form stub: capture the buttons + data, then let the test call the Run button callback
local lastForm = nil
package.preload["ui.forms.form"] = function()
    return {
        getForm = function(buttons, data, options)
            lastForm = { buttons = buttons, data = deepcopy(data), options = options }
            return { buttons = buttons }, {}
        end,
        getFormData = function(fields) return lastForm.data end,
        prepareScrollableWindow = function() end,
    }
end

-- ------------------------------------------------------------------ load the plugin
local tool = dofile("Loenn/tools/asciiToTiles.lua")

-- ------------------------------------------------------------------ helpers
local roomStruct = require("structs.room")
local tilesStruct = require("structs.tiles")

local function makeRoom(width, height, solids)
    local data = {
        __name = "level", name = "lvl_test", x = 0, y = 0, width = width, height = height, c = 3,
        __children = {
            { __name = "solids", innerText = solids or string.rep("3", width / 8) .. "\n" },
            { __name = "bg", innerText = "1111\n1111" },
            { __name = "entities", __children = {} },
            { __name = "triggers", __children = {} },
        },
    }
    return roomStruct.decode(data)
end

local function gridOf(room)
    local out = {}
    local w, h = room.tilesFg.matrix:size()
    for y = 1, h do
        local row = {}
        for x = 1, w do row[x] = room.tilesFg.matrix:getInbounds(x, y) end
        out[y] = table.concat(row)
    end
    return table.concat(out, "\n"), w, h
end

local function writeTemp(name, text)
    local path = os.tmpname()
    local f = assert(io.open(path, "wb"))
    f:write(text)
    f:close()
    return path
end

local passed, failed = 0, 0
local function check(name, cond, detail)
    if cond then
        passed = passed + 1
        print("ok   - " .. name)
    else
        failed = failed + 1
        print("FAIL - " .. name .. (detail and ("\n       " .. tostring(detail)) or ""))
    end
end

local function runTool(room, gridText, overrides)
    currentRoom = room
    notifications, warnings, snapshots, invalidated, pendingLate, lastForm = {}, {}, {}, {}, {}, nil

    -- click at the room (stubs resolve any coords to the current room)
    local ok, err = pcall(tool.mouseclicked, 0, 0, 1, false, 1)
    if not ok then print("mouseclicked error: " .. tostring(err)) end
    for _, cb in ipairs(pendingLate) do cb() end

    check("panel opened", lastForm ~= nil)
    if not lastForm then return nil end

    -- the panel remembers the last values; start each case from the defaults + overrides
    local args = lastForm.data
    args.solidChar = "#"
    args.solidTile = "3"
    args.borderTile = "7"
    args.borderHorizontal = 1
    args.borderVertical = 1
    args.resizeRoom = true
    args.offsetX = 0
    args.offsetY = 0
    args.gridFile = writeTemp("grid", gridText or "##\n##\n")
    for k, v in pairs(overrides or {}) do args[k] = v end
    if overrides and overrides.gridFile == nil then args.gridFile = args.gridFile end

    fakeWindow.closed = false
    lastForm.buttons[1].callback({})
    return args
end

-- ------------------------------------------------------------------ cases

-- 1. basic grid + border + resize, all non-solid chars become air
do
    local room = makeRoom(320, 184)
    runTool(room, "ab#.\n....\n####\n")
    local text, w, h = gridOf(room)
    check("1 size = grid + border (6x5)", w == 6 and h == 5, w .. "x" .. h)
    local expectText = table.concat({
        "777777",
        "700307",
        "700007",
        "733337",
        "777777",
    }, "\n")
    check("1 solids", text == expectText, text)
    check("1 room resized", room.width == 6 * 8 and room.height == 5 * 8, room.width .. "x" .. room.height)
    check("1 snapshot pushed", #snapshots == 1 and snapshots[1].description == "script_asciiToTiles")
    check("1 cache invalidated", invalidated[1] == room)
    check("1 notification", notifications[1] and notifications[1]:find("done") == nil, notifications[1])
end

-- 2. horizontal vs vertical thickness differ
do
    local room = makeRoom(320, 184)
    runTool(room, "#\n#\n", { borderHorizontal = 2, borderVertical = 0, solidTile = "4", borderTile = "8", resizeRoom = true })
    local text, w, h = gridOf(room)
    check("2 size 5x2", w == 5 and h == 2, w .. "x" .. h)
    check("2 no vertical border", text == "88488\n88488", text)
end

-- 3. resizeRoom=false + offset inside existing room, other tiles kept
do
    local room = makeRoom(80, 40, "33333\n33333\n33333\n33333\n33333")
    runTool(room, "#\n", { resizeRoom = false, offsetX = 2, offsetY = 1, borderHorizontal = 0, borderVertical = 0, solidTile = "a" })
    local text, w, h = gridOf(room)
    check("3 size unchanged", w == 10 and h == 5, w .. "x" .. h)
    -- the grid + border region (3 cols x 2 rows at offset 2,1) is overwritten: air where the grid had no solid
    check("3 offset applied", text == "0003300000\n00a3300000\n3333300000\n3333300000\n3333300000", text)
end

-- 4. resizeRoom=false and too big -> error, room untouched, no snapshot
do
    local room = makeRoom(80, 40, "33333\n33333\n33333\n33333\n33333")
    local before = deepcopy(room.tilesFg.matrix)
    runTool(room, string.rep("#", 10) .. "\n", { resizeRoom = false, borderHorizontal = 1, borderVertical = 1 })
    local text, w, h = gridOf(room)
    check("4 no resize, no snapshot", #snapshots == 0, #snapshots)
    check("4 room untouched", text == "3333300000\n3333300000\n3333300000\n3333300000\n3333300000", text)
    check("4 error notified", notifications[1] and notifications[1]:find("resizeRoom") ~= nil, notifications[1])
    check("4 panel stays open", fakeWindow.closed ~= true)
end

-- 5. bad solidChar -> error, no change
do
    local room = makeRoom(320, 184)
    runTool(room, "###\n", { solidChar = "##" })
    check("5 bad solidChar rejected", #snapshots == 0 and notifications[1] and notifications[1]:find("solidChar") ~= nil, notifications[1])
end

-- 6. missing file -> error
do
    local room = makeRoom(320, 184)
    runTool(room, "###\n", { gridFile = "/nonexistent/definitely_missing_grid.txt" })
    check("6 missing file rejected", #snapshots == 0 and notifications[1] and notifications[1]:find("Cannot open") ~= nil, notifications[1])
end

-- 7. uneven rows, trailing empty lines, CRLF
do
    local room = makeRoom(320, 184)
    runTool(room, "#\r\n###\r\n\r\n\r\n", { borderHorizontal = 0, borderVertical = 0 })
    local text, w, h = gridOf(room)
    check("7 uneven rows -> 3x2", w == 3 and h == 2, w .. "x" .. h)
    check("7 content", text == "300\n333", text)
end

-- 8. tile dropdown options come from the editor's material list (or are absent if unavailable)
do
    currentRoom = makeRoom(320, 184)
    tool.mouseclicked(0, 0, 1, false, 1)
    for _, cb in ipairs(pendingLate) do cb() end
    local info = lastForm and lastForm.options.fields or {}
    check("8 fieldOrder complete", #lastForm.options.fieldOrder == 9, #lastForm.options.fieldOrder)
    check("8 gridFile is a path field", info.gridFile and info.gridFile.fieldType == "path")
    check("8 no file dialog relative to mod", info.gridFile and info.gridFile.relativeToMod == false)
    check("8 integer fields", info.borderHorizontal.fieldType == "integer" and info.borderVertical.fieldType == "integer")
    check("8 bool field", info.resizeRoom.fieldType == "boolean")
end

-- 9. tool metadata
check("9 tool name", tool.name == "asciiToTiles" and tool._type == "tool")
check("9 single material", #tool.getMaterials() == 1 and tool.getMaterials()[1].name == "asciiToTiles")

print(string.format("\n%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)

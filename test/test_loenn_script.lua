-- luajit test harness for Loenn/scripts/asciiToTiles.lua
-- usage: luajit test_loenn_script.lua <script.lua> <gridfile> <solidChar> <solidTile> <borderTile> <borderH> <borderV> <resize> <offsetX> <offsetY> <out.lua>
-- set LOENN_LOVE_PATH to a folder with Loenn's .lua modules extracted (e.g. unzip Loenn-v*-linux.zip / Loenn.love)
local loennPath = (os.getenv("LOENN_LOVE_PATH") or "/var/cache/orange-tmp/LoennLove"):gsub("/+$", "")
package.path = loennPath .. "/?.lua;" .. loennPath .. "/?/?.lua;" .. package.path

-- minimal "utils" stub (real Loenn utils/utils.lua uses Lönn's Lua preprocessor syntax)
package.preload["utils"] = function()
    local u = {}
    function u.splitUTF8(s, separator)
        local res = {}
        for i = 1, #s do res[i] = s:sub(i, i) end
        return res
    end
    function u.deepcopy(v)
        if type(v) ~= "table" then return v end
        local r = {}
        for k, val in pairs(v) do r[k] = u.deepcopy(val) end
        return r
    end
    u.newTable = function() return {} end
    function u.callIfFunction(f, ...)
        if type(f) == "function" then return f(...) end
        return f
    end
    return u
end

-- Lönn/Selene extends the string metatable with :split(sep) returning an iterator-ish callable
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

if not table.clear then
    function table.clear(t) for k in pairs(t) do t[k] = nil end end
end
if not table.flip then
    function table.flip(t) local r = {} for k, v in pairs(t) do r[v] = k end return r end
end
if not table.keys then
    function table.keys(t) local r = {} for k in pairs(t) do r[#r + 1] = k end return r end
end

local roomStruct = require("structs.room")
local tilesStruct = require("structs.tiles")

local scriptPath, gridFile, solidChar, solidTile, borderTile, borderH, borderV, resize, offX, offY, outPath = ...
local script = dofile(scriptPath)

local roomData = {
    __name = "level", name = "lvl_demo", x = 4264, y = 0, width = 320, height = 184, c = 3,
    __children = {
        { __name = "solids", innerText = "3333\n3333" },
        { __name = "bg", innerText = "1111\n1111" },
        { __name = "entities", __children = {} },
        { __name = "triggers", __children = {} },
        { __name = "fgtiles", innerText = "" },
        { __name = "bgtiles", innerText = "" },
        { __name = "objtiles", innerText = "" },
        { __name = "fgdecals", __children = {} },
        { __name = "bgdecals", __children = {} },
    },
}
local room = roomStruct.decode(roomData)

local args = {
    gridFile = gridFile, gridText = "",
    solidChar = solidChar, solidTile = solidTile, borderTile = borderTile,
    borderHorizontal = tonumber(borderH), borderVertical = tonumber(borderV),
    resizeRoom = resize == "true", offsetX = tonumber(offX), offsetY = tonumber(offY),
}

local ok, err = pcall(script.run, room, args)
if not ok then
    io.write("ERROR: " .. tostring(err) .. "\n")
    os.exit(1)
end

local encoded = roomStruct.encode(room)
local solids, bg, width, height
for _, c in ipairs(encoded.__children) do
    if c.__name == "solids" then solids = c.innerText end
    if c.__name == "bg" then bg = c.innerText end
end
local f = io.open(outPath, "wb")
f:write("width=" .. room.width .. "\nheight=" .. room.height .. "\n")
f:write("--SOLIDS--\n" .. (solids or "") .. "\n--END--\n")
f:write("--BG--\n" .. (bg or "") .. "\n--END--\n")
f:close()
print("ok width=" .. room.width .. " height=" .. room.height)

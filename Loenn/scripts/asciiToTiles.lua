-- asciiToTiles — build a room's solid tiles from an ASCII grid (for Lönn + LoennScripts)
--
-- 用法：用 LoennScripts 插件（https://github.com/JaThePlayer/LoennScripts）安装本 mod，
-- 重启 Lönn，选 scripts 工具 → "ASCII To Tiles"，点选房间，填参数，Run Script。
--
-- 规则：
--   * 点阵里的 `solidChar` 字符（默认 #）= 实体方块，地形字符用 solidTile（默认 3 = 雪地）。
--   * 点阵里其他任何字符全部当空气（0）。
--   * 点阵外围加一圈「另一种实体方块」：左右各 borderHorizontal 格、上下各 borderVertical 格，
--     地形字符用 borderTile（默认 7 = 水泥）。
--   * 行尾空白（空格）是空气，不在意；空行会被当作全空气行（只要不在最后）。
--   * 点阵第 1 行是最上面一行，第 1 列是最左边一列。

local matrix = require("utils.matrix")
local roomStruct = require("structs.room")
local tilesStruct = require("structs.tiles")

local script = {
    name = "asciiToTiles",
    displayName = "ASCII To Tiles",
    tooltip = "Fill this room's solid tiles (fg) from an ASCII grid: a chosen character becomes solid\n"
        .. "tiles, every other grid character becomes air, and the grid is wrapped in a border of\n"
        .. "another tile type (set thickness horizontally / vertically).",
    tooltips = {
        gridFile = "Path to a .txt file holding the ASCII grid (one character = one 8x8 tile).\nIf empty, gridText is used instead.",
        gridText = "Inline ASCII grid, rows separated by ';' (used only when gridFile is empty).",
        solidChar = "Which single character in the grid means 'solid'. Every other character becomes air.",
        solidTile = "Tile type <-> FG material to place under solidChar (e.g. 3 = snow, 7 = cement).",
        borderTile = "Tile type <-> FG material for the outer border around the grid.",
        borderHorizontal = "How many tiles thick the border is on the LEFT and RIGHT sides (measured horizontally).",
        borderVertical = "How many tiles thick the border is on the TOP and BOTTOM sides (measured vertically).",
        resizeRoom = "Resize the room to exactly fit grid + border. If false, the grid is written at the\nroom's top-left corner and must fit inside the current room size.",
        offsetX = "Extra horizontal offset in tiles (applied after the border). 0 = border touches the left wall.",
        offsetY = "Extra vertical offset in tiles (applied after the border). 0 = border touches the top wall.",
    },
    parameters = {
        gridFile = "",
        gridText = "",
        solidChar = "#",
        solidTile = "3",
        borderTile = "7",
        borderHorizontal = 1,
        borderVertical = 1,
        resizeRoom = true,
        offsetX = 0,
        offsetY = 0,
    },
    fieldOrder = {
        "gridFile", "gridText", "solidChar", "solidTile", "borderTile",
        "borderHorizontal", "borderVertical", "resizeRoom", "offsetX", "offsetY",
    },
    fieldInformation = function()
        local info = {
            gridFile = {
                fieldType = "loennScripts.directFilepath",
                extension = "txt",
            },
            borderHorizontal = { fieldType = "integer", minimumValue = 0 },
            borderVertical = { fieldType = "integer", minimumValue = 0 },
            offsetX = { fieldType = "integer" },
            offsetY = { fieldType = "integer" },
        }

        -- FG material list <-> FG 地形字符 -> 名字，比如 ["3"] = "Snow"
        local ok, fakeTilesHelper = pcall(require, "helpers.fake_tiles")
        if ok and fakeTilesHelper then
            local ok2, options = pcall(fakeTilesHelper.getTilesOptions, "tilesFg")
            if ok2 and type(options) == "table" then
                info.solidTile = { fieldType = "string", options = options, editable = false }
                info.borderTile = { fieldType = "string", options = options, editable = false }
            end
        end

        return info
    end,
}

-- ---------------------------------------------------------------- helpers

local function trim(s)
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function toInt(value, default, name)
    if value == nil or value == "" then
        return default
    end

    local n = tonumber(value)
    if not n or n ~= math.floor(n) then
        error(string.format("Parameter '%s' must be an integer (got %s)", name, tostring(value)))
    end

    return n
end

local function readGridFile(path)
    local fh, err = io.open(path, "rb")
    if not fh then
        error("Cannot open ASCII grid file: " .. tostring(path) .. " (" .. tostring(err) .. ")")
    end

    local content = fh:read("*a")
    fh:close()

    return content
end

local function splitLines(text)
    text = text:gsub("\r\n", "\n"):gsub("\r", "\n")
    -- strip UTF-8 BOM
    text = text:gsub("^\239\187\191", "")

    local lines = {}
    local start = 1
    while true do
        local nl = text:find("\n", start, true)
        if not nl then
            lines[#lines + 1] = text:sub(start)
            break
        end
        lines[#lines + 1] = text:sub(start, nl - 1)
        start = nl + 1
    end

    -- drop trailing blank lines (they are just file endings, not part of the grid)
    while #lines > 0 and trim(lines[#lines]) == "" do
        lines[#lines] = nil
    end

    return lines
end

-- iterate characters of a line (UTF-8 aware when utf8 is available, else bytes)
local utf8lib = select(2, pcall(require, "utf8"))

local function splitChars(line)
    local chars = {}

    if utf8lib and utf8lib.codes then
        local ok = pcall(function()
            for _, pos in utf8lib.codes(line) do
                chars[#chars + 1] = utf8lib.char(utf8lib.codepoint(line, pos))
            end
        end)
        if ok then
            return chars
        end
        chars = {}
    end

    for i = 1, #line do
        chars[i] = line:sub(i, i)
    end

    return chars
end

local function getGridText(args)
    local file = trim(args.gridFile or "")
    local inline = args.gridText or ""

    if file ~= "" then
        return readGridFile(file)
    end

    if trim(inline) == "" then
        error("No ASCII grid given: pick a .txt file in 'gridFile' or type rows in 'gridText' separated by ';'")
    end

    -- ';' separated rows -> newlines
    return (inline:gsub("%s*;%s*", "\n"))
end

-- ---------------------------------------------------------------- run

function script.run(room, args)
    args = args or {}

    local solidChar = args.solidChar or "#"
    if type(solidChar) ~= "string" or #solidChar ~= 1 then
        -- allow a single multi-byte char too
        if utf8lib and type(solidChar) == "string" and utf8lib.len(solidChar) == 1 then
            -- ok
        else
            error("Parameter 'solidChar' must be exactly ONE character (got " .. tostring(solidChar) .. ")")
        end
    end
    if solidChar:match("%s") then
        error("Parameter 'solidChar' cannot be a whitespace character")
    end

    local solidTile = args.solidTile or "3"
    local borderTile = args.borderTile or "7"
    if type(solidTile) ~= "string" or #solidTile ~= 1 then
        error("Parameter 'solidTile' must be a single tile character (got " .. tostring(solidTile) .. ")")
    end
    if type(borderTile) ~= "string" or #borderTile ~= 1 then
        error("Parameter 'borderTile' must be a single tile character (got " .. tostring(borderTile) .. ")")
    end

    local borderH = toInt(args.borderHorizontal, 1, "borderHorizontal")
    local borderV = toInt(args.borderVertical, 1, "borderVertical")
    local offsetX = toInt(args.offsetX, 0, "offsetX")
    local offsetY = toInt(args.offsetY, 0, "offsetY")
    if borderH < 0 or borderV < 0 then
        error("Border thickness cannot be negative")
    end

    local resizeRoom = args.resizeRoom ~= false

    -- 1. read + parse the grid (before touching the room, so errors leave the room intact)
    local text = getGridText(args)
    local lines = splitLines(text)
    if #lines == 0 then
        error("ASCII grid is empty")
    end

    local cols = 0
    for _, line in ipairs(lines) do
        if #line > cols then
            cols = #line
        end
    end
    if cols == 0 then
        error("ASCII grid is empty (all blank lines)")
    end

    local rows = #lines

    -- 2. build the new solids matrix: grid + border
    local gridW = cols + borderH * 2
    local gridH = rows + borderV * 2
    local totalW = gridW + offsetX
    local totalH = gridH + offsetY

    local oldCols = math.ceil(room.width / 8)
    local oldRows = math.ceil(room.height / 8)

    if not resizeRoom and (totalW > oldCols or totalH > oldRows) then
        error(string.format(
            "Grid + border is %dx%d tiles but the room is only %dx%d tiles and resizeRoom is off",
            totalW, totalH, oldCols, oldRows))
    end

    local newMatrix = matrix.filled("0", totalW, totalH)

    -- border ring (a different solid tile type from the grid's solid)
    if borderH > 0 or borderV > 0 then
        for y = 1, gridH do
            for x = 1, gridW do
                local edge =
                    (borderH > 0 and (x <= borderH or x > gridW - borderH)) or
                    (borderV > 0 and (y <= borderV or y > gridH - borderV))
                if edge then
                    newMatrix:setInbounds(x + offsetX, y + offsetY, borderTile)
                end
            end
        end
    end

    -- grid cells: solidChar -> solidTile, everything else -> air ("0", already the default)
    local solidCells = 0
    for r = 1, rows do
        local chars = splitChars(lines[r])
        for c = 1, #chars do
            if chars[c] == solidChar then
                newMatrix:setInbounds(c + borderH + offsetX, r + borderV + offsetY, solidTile)
                solidCells = solidCells + 1
            end
        end
    end

    -- 3. write into the room
    if resizeRoom then
        local dw = totalW - oldCols
        local dh = totalH - oldRows
        if dw ~= 0 then
            roomStruct.directionalResize(room, "right", dw)
        end
        if dh ~= 0 then
            roomStruct.directionalResize(room, "down", dh)
        end

        room.tilesFg = tilesStruct.fromMatrix(newMatrix)
    else
        local current = room.tilesFg and room.tilesFg.matrix
        if not current then
            error("This room has no fg tiles layer")
        end
        -- replace only the covered region; rest of the room is left untouched
        for y = 1, totalH do
            for x = 1, totalW do
                current:setInbounds(x, y, newMatrix:getInbounds(x, y))
            end
        end
    end
end

return script

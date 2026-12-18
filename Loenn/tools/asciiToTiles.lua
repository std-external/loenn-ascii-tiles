-- asciiToTiles — standalone Lönn / Clöver (LoennUltra) tool plugin.
--
-- Drop this mod into Celeste/Mods/<anything>/ (with everest.yaml + Loenn/ folder) and restart
-- the editor. A new tool "ASCII To Tiles" shows up in the toolbar (group: scripts, right
-- under the Scripts tool). Select it, click a room, fill the panel, Run:
--
--   * the character `solidChar` in the grid becomes solid tiles of type `solidTile`
--     (tile type characters: 3 = snow, 7 = cement, 1 = dirt, ...);
--   * every other character in the grid becomes air (or anything not in the grid);
--   * the grid is wrapped in a rectangular border of `borderTile`, `borderHorizontal` tiles
--     thick on the left & right and `borderVertical` tiles thick on the top & bottom.
--
-- The grid is a .txt file: one character = one 8x8 tile, first line = top row of the room.
-- Works in Clöver (LoennUltra) and vanilla Lönn 1.0.x: it only uses modules that exist in both.
-- Ctrl+Z undoes a run (the tool pushes a normal history snapshot).

local state = require("loaded_state")
local utils = require("utils")
local viewportHandler = require("viewport_handler")
local configs = require("configs")
local colors = require("consts.colors")
local drawing = require("utils.drawing")
local history = require("history")
local snapshotUtils = require("snapshot_utils")
local celesteRender = require("celeste_render")
local notifications = require("ui.notification")
local logging = require("logging")
local ui = require("ui")
local uiElements = require("ui.elements")
local widgetUtils = require("ui.widgets.utils")
local form = require("ui.forms.form")
local uiRoot = require("ui.ui_root")
local matrix = require("utils.matrix")
local roomStruct = require("structs.room")
local tilesStruct = require("structs.tiles")

local tool = {}

tool._type = "tool"
tool.name = "asciiToTiles"
tool.group = "scripts"
tool.order = 9.8
tool.image = nil

tool.layer = "tilesFg"
tool.subLayer = -1
tool.validLayers = {"tilesFg"}

local MATERIAL_NAME = "asciiToTiles"

local SCRIPT_TITLE = "ASCII To Tiles"
local SNAPSHOT_DESCRIPTION = "script_asciiToTiles"

-- Values below are shared by every room in a session and persist between runs of the panel
local lastValues = nil

local function defaultValues()
    return {
        gridFile = "",
        solidChar = "#",
        solidTile = "3",
        borderTile = "7",
        borderHorizontal = 1,
        borderVertical = 1,
        resizeRoom = true,
        offsetX = 0,
        offsetY = 0,
    }
end

local fieldOrder = {
    "gridFile", "solidChar", "solidTile", "borderTile",
    "borderHorizontal", "borderVertical", "resizeRoom", "offsetX", "offsetY",
}

local tooltips = {
    gridFile = "ASCII grid file (.txt). One character = one 8x8 tile, first line = top of the room.",
    solidChar = "Which single character in the grid means 'solid tile'. Every other character becomes air.",
    solidTile = "Tile type placed under solidChar.",
    borderTile = "Tile type of the border around the grid.",
    borderHorizontal = "Border thickness on the LEFT and RIGHT sides, in tiles (horizontal).",
    borderVertical = "Border thickness on the TOP and BOTTOM sides, in tiles (vertical).",
    resizeRoom = "Resize the room to fit grid + border. If off, the grid is written at offsetX/offsetY in the current room.",
    offsetX = "Extra horizontal offset in tiles (after the border). 0 = touches the left side.",
    offsetY = "Extra vertical offset in tiles (after the border). 0 = touches the top side.",
}

local function getFieldInformation()
    local info = {
        gridFile = {
            fieldType = "path",
            allowedExtensions = {"txt"},
            relativeToMod = false,
            allowFolders = false,
            allowEmpty = false,
        },
        solidChar = {},
        borderHorizontal = {fieldType = "integer", minimumValue = 0},
        borderVertical = {fieldType = "integer", minimumValue = 0},
        offsetX = {fieldType = "integer"},
        offsetY = {fieldType = "integer"},
        resizeRoom = {fieldType = "boolean"},
    }

    -- Foreground tile type list (name <-> tile character) from the editor's own material list
    local ok, brushes = pcall(require, "brushes")
    if ok and type(brushes) == "table" and brushes.getMaterialLookup then
        local ok2, options = pcall(brushes.getMaterialLookup, "tilesFg", false)
        if ok2 and type(options) == "table" and next(options) ~= nil then
            info.solidTile = {fieldType = "string", options = options, editable = false}
            info.borderTile = {fieldType = "string", options = options, editable = false}
        end
    end

    return info
end

-- ---------------------------------------------------------------- grid parsing

local function trim(s)
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function toInt(value, default, name)
    if value == nil or value == "" then
        return default
    end

    local n = tonumber(value)
    if not n or n ~= math.floor(n) then
        return nil, string.format("Parameter '%s' must be an integer (got %s)", name, tostring(value))
    end

    return n
end

local function splitLines(text)
    text = text:gsub("\r\n", "\n"):gsub("\r", "\n")
    text = text:gsub("^\239\187\191", "") -- UTF-8 BOM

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

    while #lines > 0 and trim(lines[#lines]) == "" do
        lines[#lines] = nil
    end

    return lines
end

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

local function readGridFile(path)
    local fh, err = io.open(path, "rb")
    if not fh then
        return nil, "Cannot open ASCII grid file: " .. tostring(path) .. " (" .. tostring(err) .. ")"
    end

    local content = fh:read("*a")
    fh:close()

    return content
end

-- ---------------------------------------------------------------- grid -> room

-- Builds the new fg tiles matrix and writes it into the room.
-- Returns ok, infoOrError
local function buildAndApply(room, args)
    local solidChar = args.solidChar or "#"
    if type(solidChar) ~= "string" then
        return false, "Parameter 'solidChar' must be exactly ONE character"
    end
    local solidCharLen = utf8lib and utf8lib.len(solidChar) or #solidChar
    if solidCharLen ~= 1 or solidChar:match("%s") then
        return false, "Parameter 'solidChar' must be exactly ONE non-whitespace character (got " .. tostring(solidChar) .. ")"
    end

    local solidTile = args.solidTile or "3"
    local borderTile = args.borderTile or "7"
    if type(solidTile) ~= "string" or #solidTile ~= 1 then
        return false, "Parameter 'solidTile' must be a single tile character (got " .. tostring(solidTile) .. ")"
    end
    if type(borderTile) ~= "string" or #borderTile ~= 1 then
        return false, "Parameter 'borderTile' must be a single tile character (got " .. tostring(borderTile) .. ")"
    end

    local borderH, err = toInt(args.borderHorizontal, 1, "borderHorizontal")
    if not borderH then return false, err end
    local borderV
    borderV, err = toInt(args.borderVertical, 1, "borderVertical")
    if not borderV then return false, err end
    local offsetX
    offsetX, err = toInt(args.offsetX, 0, "offsetX")
    if not offsetX then return false, err end
    local offsetY
    offsetY, err = toInt(args.offsetY, 0, "offsetY")
    if not offsetY then return false, err end
    if borderH < 0 or borderV < 0 then
        return false, "Border thickness cannot be negative"
    end

    local resizeRoom = args.resizeRoom ~= false

    local gridFile = trim(args.gridFile or "")
    if gridFile == "" then
        return false, "No ASCII grid file selected (parameter 'gridFile')"
    end
    local text, readErr = readGridFile(gridFile)
    if not text then
        return false, readErr
    end

    local lines = splitLines(text)
    if #lines == 0 then
        return false, "ASCII grid is empty"
    end

    local cols = 0
    for _, line in ipairs(lines) do
        if #line > cols then
            cols = #line
        end
    end
    if cols == 0 then
        return false, "ASCII grid is empty (all blank lines)"
    end

    local rows = #lines
    local gridW = cols + borderH * 2
    local gridH = rows + borderV * 2
    local totalW = gridW + offsetX
    local totalH = gridH + offsetY

    local oldCols = math.ceil(room.width / 8)
    local oldRows = math.ceil(room.height / 8)

    if not resizeRoom and (totalW > oldCols or totalH > oldRows) then
        return false, string.format(
            "Grid + border is %dx%d tiles but the room is only %dx%d tiles and resizeRoom is off",
            totalW, totalH, oldCols, oldRows)
    end

    local newMatrix = matrix.filled("0", totalW, totalH)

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
            return false, "This room has no fg tiles layer"
        end
        for y = 1, totalH do
            for x = 1, totalW do
                current:setInbounds(x, y, newMatrix:getInbounds(x, y))
            end
        end
    end

    return true, {
        width = totalW,
        height = totalH,
        solidCells = solidCells,
        gridCols = cols,
        gridRows = rows,
    }
end

local function runOnRoom(room, args)
    local before = utils.deepcopy(room)

    local ok, info = buildAndApply(room, args)
    if not ok then
        -- buildAndApply validates before mutating, but restore defensively anyway
        logging.warning("[asciiToTiles] " .. tostring(info))
        notifications.notify("[asciiToTiles] " .. tostring(info))

        return false
    end

    local after = utils.deepcopy(room)

    local snapshot = snapshotUtils.roomSnapshot(room, SNAPSHOT_DESCRIPTION .. "_" .. tostring(room.name), before, after)
    history.addSnapshot(snapshotUtils.multiSnapshot(SNAPSHOT_DESCRIPTION, {snapshot}))
    celesteRender.invalidateRoomCache(room)

    notifications.notify(string.format("[asciiToTiles] %s: %dx%d tiles, %d solid",
        tostring(room.name), info.width, info.height, info.solidCells))

    return true
end

-- ---------------------------------------------------------------- panel window

local panelWindow = nil
local panelParentGroup = nil

local function getWindowParent()
    local ok, group = pcall(function()
        if uiRoot.getWindowGroup then
            local g = uiRoot.getWindowGroup()
            if g then return g end
        end
        return nil
    end)
    if ok and group then
        return group
    end

    return ui.root and (ui.root._windowGroup or ui.root) or nil
end

local function closePanel()
    if panelWindow then
        local window = panelWindow
        panelWindow = nil
        pcall(widgetUtils.closeWindow, window)
    end

    if ui.root and ui.root.recollect then
        pcall(ui.root.recollect, ui.root)
    end
end

local function openPanel(targetRoom)
    closePanel()

    local values = lastValues or defaultValues()
    local fieldInformation = getFieldInformation()

    local buttons = {
        {
            text = "Run",
            formMustBeValid = true,
            callback = function(formFields)
                local data = form.getFormData(formFields)
                lastValues = utils.deepcopy(data)

                local room = targetRoom or state.getSelectedRoom()
                if not room then
                    notifications.notify("[asciiToTiles] No room selected — click a room again")
                    return
                end

                -- keep panel usable after an error: only close when the run worked
                if runOnRoom(room, data) then
                    closePanel()
                end
            end
        },
    }

    local body = form.getForm(buttons, values, {
        fields = fieldInformation,
        fieldOrder = fieldOrder,
        ignoreUnordered = true,
    })

    ui.runLate(function()
        local window = uiElements.window(SCRIPT_TITLE, body)

        local parent = getWindowParent()
        if parent and parent.addChild then
            parent:addChild(window)
        end

        panelWindow = window

        widgetUtils.addWindowCloseButton(window, function(w)
            panelWindow = nil

            w:removeSelf()

            if ui.root and ui.root.recollect then
                pcall(ui.root.recollect, ui.root)
            end

            return true
        end)
        widgetUtils.preventOutOfBoundsMovement(window)
        widgetUtils.consumeKeyboardEvents(window)
        form.prepareScrollableWindow(window)

        window:layout()
        window:layoutLate()
        widgetUtils.centerWindow(window)

        if ui.root and ui.root.recollect then
            pcall(ui.root.recollect, ui.root)
        end
    end)
end

-- ---------------------------------------------------------------- tool API

function tool.getMaterials(layer)
    return {
        {
            name = MATERIAL_NAME,
            displayName = SCRIPT_TITLE,
            displayNameNoMods = SCRIPT_TITLE,
            description = "Fill the room's solid tiles from an ASCII grid",
        },
    }
end

function tool.setMaterial(name)
    tool.material = name

    return true
end

function tool.getMaterial()
    return tool.material
end

function tool.mouseclicked(x, y, button, istouch, presses)
    if button ~= configs.editor.toolActionButton then
        return false
    end

    local map = state.map
    if not map then
        return false
    end

    local mapX, mapY = viewportHandler.getMapCoordinates(x, y or 0)
    local room = utils.getRoomAtCoords(mapX, mapY, map)

    if not room then
        notifications.notify("[asciiToTiles] Click inside a room")

        return true
    end

    state.selectItem(room)
    openPanel(room)

    return true
end

function tool.draw()
    local mouseX, mouseY = viewportHandler.getMousePosition()
    local mapX, mapY = viewportHandler.getMapCoordinates(mouseX, mouseY)

    drawing.callKeepOriginalColor(function()
        viewportHandler.drawRelativeTo(0, 0, function()
            love.graphics.setColor(colors.brushColor)
            love.graphics.rectangle("line", mapX - 4, mapY - 4, 8, 8)
            love.graphics.rectangle("line", mapX - 1, mapY - 1, 2, 2)
        end)
    end)
end

function tool.unselected()
    closePanel()

    return true
end

function tool.selected()
    return true
end

return tool

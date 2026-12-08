-- SPDX-FileCopyrightText: 2026 The CC: Tweaked Developers
--
-- SPDX-License-Identifier: LicenseRef-CCPL

--- An interactive renderer for the "SONG HTML" markup language.
--
-- SONG HTML is a tiny markup language for drawing styled, interactive documents on
-- the terminal. It supports the tags of the command-line `song` program (line breaks,
-- three text sizes, foreground and background colours, inline images) and, on top of
-- those, interactive elements: `<button>`, `<input>` and `<link>`. Clicking a button
-- or link invokes a Lua function named by the element's `onclick` attribute, and an
-- input box collects text typed by the user.
--
-- To use it, load the module and call `run`, passing the document and a table of the
-- Lua functions each `onclick` attribute may name:
--
--     local song = require("cc.song")
--     local clicks = 0
--     local function bump() clicks = clicks + 1 end
--     song.run("<button onclick=\"bump\">Click me</button>", { bump = bump })
--
-- The table passed to `run` is the document's *callback table*: every `onclick`
-- attribute must name a function that is present in this table. If an element names a
-- callback that is not defined, a warning is printed when the document is rendered
-- and the element simply does nothing when clicked.
--
-- Input boxes collect their text into the module's own value store; a callback can
-- read the current value of an input with `song.getInput(name)`.
--
-- @module cc.song
-- @since 1.120.2

local expect = require("cc.expect").expect

--- The 3x5 bitmap font used for the "big" text sizes. Every glyph is five rows of
--- three cells, where "#" is a lit pixel and " " is an unlit one. Only uppercase
--- A-Z, the digits 0-9 and the space are covered.
local FONT = {
    [" "] = { "   ", "   ", "   ", "   ", "   " },
    ["0"] = { "###", "# #", "# #", "# #", "###" },
    ["1"] = { " # ", "## ", " # ", " # ", "###" },
    ["2"] = { "###", "  #", "###", "#  ", "###" },
    ["3"] = { "###", "  #", "###", "  #", "###" },
    ["4"] = { "# #", "# #", "###", "  #", "  #" },
    ["5"] = { "###", "#  ", "###", "  #", "###" },
    ["6"] = { "###", "#  ", "###", "# #", "###" },
    ["7"] = { "###", "  #", "  #", "  #", "  #" },
    ["8"] = { "###", "# #", "###", "# #", "###" },
    ["9"] = { "###", "# #", "###", "  #", "###" },
    ["A"] = { "###", "# #", "###", "# #", "# #" },
    ["B"] = { "## ", "# #", "## ", "# #", "## " },
    ["C"] = { "###", "#  ", "#  ", "#  ", "###" },
    ["D"] = { "## ", "# #", "# #", "# #", "## " },
    ["E"] = { "###", "#  ", "###", "#  ", "###" },
    ["F"] = { "###", "#  ", "###", "#  ", "#  " },
    ["G"] = { "###", "#  ", "# #", "# #", "###" },
    ["H"] = { "# #", "# #", "###", "# #", "# #" },
    ["I"] = { "###", " # ", " # ", " # ", "###" },
    ["J"] = { "  #", "  #", "  #", "# #", "###" },
    ["K"] = { "# #", "# #", "## ", "# #", "# #" },
    ["L"] = { "#  ", "#  ", "#  ", "#  ", "###" },
    ["M"] = { "# #", "###", "###", "# #", "# #" },
    ["N"] = { "# #", "###", "# #", "# #", "# #" },
    ["O"] = { "###", "# #", "# #", "# #", "###" },
    ["P"] = { "###", "# #", "###", "#  ", "#  " },
    ["Q"] = { "###", "# #", "# #", "###", "  #" },
    ["R"] = { "###", "# #", "###", "## ", "# #" },
    ["S"] = { "###", "#  ", "###", "  #", "###" },
    ["T"] = { "###", " # ", " # ", " # ", " # " },
    ["U"] = { "# #", "# #", "# #", "# #", "###" },
    ["V"] = { "# #", "# #", "# #", "# #", " # " },
    ["W"] = { "# #", "# #", "###", "###", "# #" },
    ["X"] = { "# #", "# #", " # ", "# #", "# #" },
    ["Y"] = { "# #", "# #", " # ", " # ", " # " },
    ["Z"] = { "###", "  #", " # ", "#  ", "###" },
}

-- Current rendering state.
local size = 1
local textColour = colours.white
local bgColour = colours.black

-- The interactive elements that have been drawn on the current render, in the order
-- they were drawn. Every entry is a table with x1, y1, x2, y2 bounds and an action.
local elements = {}

-- The callback table passed to the current run.
local callbacks

-- The name of the input box that currently has focus, if any.
local focusedInput

-- Values collected in the input boxes, keyed by input name.
local inputValues = {}

-- A case-insensitive lookup of every colour name, built from both the British and
-- American spellings of the colours API.
local colourNames = {}
for _, tColours in ipairs { colours, colors } do
    for k, v in pairs(tColours) do
        if type(v) == "number" then colourNames[k:lower()] = v end
    end
end

-- The default 16 colour palette, along with each colour's RGB components. Used to
-- find the closest match to an arbitrary RGB value.
local sPaletteKeys = "0123456789abcdef"
local tPalette = {}
for i = 1, #sPaletteKeys do
    local colour = colours.fromBlit(sPaletteKeys:sub(i, i))
    local r, g, b = term.getPaletteColour(colour)
    tPalette[i] = { colour = colour, r = r, g = g, b = b }
end

--- Strip leading and trailing whitespace from a string.
--
-- @tparam string sText The string to trim.
-- @treturn string The trimmed string.
local function trim(sText)
    return sText:match("^%s*(.-)%s*$")
end

--- Find the palette colour nearest to a given RGB triple.
--
-- @tparam number r The red component, from 0 to 1.
-- @tparam number g The green component, from 0 to 1.
-- @tparam number b The blue component, from 0 to 1.
-- @treturn number The nearest palette colour.
local function nearestColour(r, g, b)
    local best, bestDist
    for i = 1, #tPalette do
        local entry = tPalette[i]
        local dr, dg, db = r - entry.r, g - entry.g, b - entry.b
        local dist = dr * dr + dg * dg + db * db
        if bestDist == nil or dist < bestDist then
            bestDist, best = dist, entry.colour
        end
    end
    return best
end

--- Resolve a colour argument, which may be a number, an RGB hex code or a colour
--- name.
--
-- @tparam string sValue The colour argument.
-- @treturn number|nil The resolved colour, or nil if it could not be parsed.
local function parseColour(sValue)
    if sValue:match("^%d+$") then
        return tonumber(sValue)
    end

    local sHex = sValue:match("^#?(%x%x%x%x%x%x)$")
    if sHex then
        local r = tonumber(sHex:sub(1, 2), 16) / 255
        local g = tonumber(sHex:sub(3, 4), 16) / 255
        local b = tonumber(sHex:sub(5, 6), 16) / 255
        return nearestColour(r, g, b)
    end

    return colourNames[sValue:lower()]
end

--- Extract an argument from the text following a tag name. It may be quoted (in which
--- case everything up to the closing quote is used), or a single bare token.
--
-- @tparam string sRest The text following the tag name.
-- @treturn string|nil The extracted argument, or nil.
local function parseArg(sRest)
    if sRest == "" then return nil end
    if sRest:sub(1, 1) == "\"" then
        local nClose = sRest:find("\"", 2, true)
        if nClose then return sRest:sub(2, nClose - 1) end
        return sRest:sub(2)
    end
    return sRest:match("^(%S+)")
end

--- Extract a quoted attribute value from a string of tag arguments.
--
-- @tparam string sRest The tag's argument string.
-- @tparam string sAttr The attribute name to find.
-- @treturn string|nil The attribute's value, or nil.
local function parseAttr(sRest, sAttr)
    return sRest:match(sAttr .. "%s*=%s*\"([^\"]*)\"")
end

-- Move the cursor to the first column of the next terminal line, scrolling if we are
-- already on the last one.
local function moveToNextLine()
    local _, y = term.getCursorPos()
    local _, h = term.getSize()
    if y < h then
        term.setCursorPos(1, y + 1)
    else
        term.setCursorPos(1, h)
        term.scroll(1)
    end
end

-- Move the cursor to the first column of the next "big" text line, which is five
-- (scaled) rows tall.
local function bigNewLine()
    local lineHeight = 5 * (size - 1)
    local _, y = term.getCursorPos()
    local _, h = term.getSize()
    local target = y + lineHeight
    if target + lineHeight - 1 > h then
        local scroll = target + lineHeight - 1 - h
        term.scroll(scroll)
        target = target - scroll
    end
    if target < 1 then target = 1 end
    term.setCursorPos(1, target)
end

local function newLine()
    if size == 1 then
        moveToNextLine()
    else
        bigNewLine()
    end
end

-- Output a run of text at size 1, wrapping at the end of each line.
local function writeText(sText)
    if sText == "" then return end
    term.setTextColour(textColour)
    term.setBackgroundColour(bgColour)

    local w = term.getSize()
    local i = 1
    while i <= #sText do
        local x = term.getCursorPos()
        if x > w then
            moveToNextLine()
            x = term.getCursorPos()
        end
        local sChunk = sText:sub(i, i + (w - x))
        term.write(sChunk)
        i = i + #sChunk
    end
end

-- Draw a single character as a "big" (size 2 or 3) glyph. Characters which are not
-- in the font fall back to normal-sized text.
local function drawBigChar(ch)
    local glyph = FONT[ch:upper()]
    if not glyph then
        writeText(ch)
        return
    end

    local cell = size - 1
    local charW, charH = 3 * cell, 5 * cell
    local w, h = term.getSize()
    local x, y = term.getCursorPos()
    if x + charW - 1 > w or y + charH - 1 > h then
        bigNewLine()
        x, y = term.getCursorPos()
    end

    for row = 0, charH - 1 do
        if y + row > h then break end
        local sRow = glyph[math.floor(row / cell) + 1]
        term.setCursorPos(x, y + row)
        for col = 0, charW - 1 do
            if sRow:sub(math.floor(col / cell) + 1, math.floor(col / cell) + 1) == "#" then
                term.setBackgroundColour(textColour)
            else
                term.setBackgroundColour(bgColour)
            end
            term.write(" ")
        end
    end
    term.setBackgroundColour(bgColour)
    term.setCursorPos(x + charW + cell, y)
end

local function outputChar(ch)
    if size == 1 then
        writeText(ch)
    else
        drawBigChar(ch)
    end
end

local function outputText(sText)
    if size == 1 then
        writeText(sText)
    else
        for i = 1, #sText do
            drawBigChar(sText:sub(i, i))
        end
    end
end

--- Draw an image at the current cursor position, then move the cursor to the first
--- column of the line just below it.
--
-- @tparam string sImage The path of the image to draw.
local function drawImage(sImage)
    local path = sImage
    if path:sub(1, 1) ~= "/" then
        path = fs.combine(fs.getDir(shell.getRunningProgram()), path)
    end

    local x, y = term.getCursorPos()
    local height
    if path:sub(-4) == ".nft" then
        local ok, nft = pcall(require, "cc.image.nft")
        if not ok or not nft then return end
        local image = nft.load(path)
        if not image then return end
        nft.draw(image, x, y)
        height = #image
    else
        local image = paintutils.loadImage(path)
        if not image then return end
        paintutils.drawImage(image, x, y)
        height = #image
    end

    local _, h = term.getSize()
    local target = y + height
    if target > h then
        term.setCursorPos(1, h)
        term.scroll(target - h)
        target = h
    end
    term.setCursorPos(1, target)
end

--- Draw a button at the current cursor position, recording its bounds so that a
--- click on it later fires its callback.
--
-- @tparam table args The button's arguments: text, onclick and an optional bg colour.
local function renderButton(args)
    local x, y = term.getCursorPos()
    local bg = args.bg or colours.lightGrey
    local fg = colours.black
    local pad = 1
    local w = term.getSize()

    local text = args.text or ""
    local inner = #text
    local avail = w - x + 1
    if inner > avail - 2 then inner = math.max(0, avail - 2) end
    text = text:sub(1, inner)

    local width = inner + pad * 2

    term.setBackgroundColour(bg)
    term.setCursorPos(x, y)
    term.write(string.rep(" ", width))
    term.setCursorPos(x + pad, y)
    term.setTextColour(fg)
    term.write(text)

    table.insert(elements, {
        type = "button",
        x1 = x, y1 = y, x2 = x + width - 1, y2 = y,
        onclick = args.onclick,
    })

    term.setTextColour(textColour)
    term.setBackgroundColour(bgColour)
    term.setCursorPos(x + width, y)
end

--- Draw an input box at the current cursor position.
--
-- @tparam table args The input's arguments: name, value and an optional width.
local function renderInput(args)
    local x, y = term.getCursorPos()
    local w = term.getSize()
    local width = math.max(3, math.min(tonumber(args.width) or 12, w - x + 1))
    if width < 3 then width = 3 end

    local value = inputValues[args.name] or args.value or ""

    term.setBackgroundColour(colours.white)
    term.setCursorPos(x, y)
    term.write(string.rep(" ", width))

    term.setBackgroundColour(colours.white)
    term.setTextColour(colours.black)
    term.setCursorPos(x, y)
    term.write(value:sub(1, width))

    table.insert(elements, {
        type = "input",
        x1 = x, y1 = y, x2 = x + width - 1, y2 = y,
        name = args.name,
    })

    term.setTextColour(textColour)
    term.setBackgroundColour(bgColour)
    term.setCursorPos(x + width, y)
end

--- Draw a clickable text link.
--
-- @tparam table args The link's arguments: text and onclick.
local function renderLink(args)
    local x, y = term.getCursorPos()
    local text = args.text or ""
    term.setBackgroundColour(bgColour)
    term.setTextColour(colours.cyan)
    term.write(text)
    table.insert(elements, {
        type = "link",
        x1 = x, y1 = y, x2 = x + #text - 1, y2 = y,
        onclick = args.onclick,
    })
    term.setTextColour(textColour)
end

--- Check that an onclick callback is defined, printing a warning if it is not.
--
-- @tparam string|nil name The name of the callback, or nil.
-- @treturn boolean Whether the callback is defined (or there is nothing to check).
local function checkCallback(name)
    if name == nil then return true end
    if type(callbacks[name]) ~= "function" then
        print(("song: callback '%s' is not defined"):format(name))
        return false
    end
    return true
end

--- Apply a single SONG tag.
--
-- @tparam string name The tag name, lower-cased.
-- @tparam boolean closing Whether this is a closing tag (</...>).
-- @tparam string|nil sValue The tag's argument.
local function applyTag(name, closing, sValue)
    if name == "br" then
        newLine()
    elseif name == "size" then
        if closing or sValue == nil then
            size = 1
        else
            local n = tonumber(sValue)
            if n then
                n = math.floor(n)
                if n < 1 then n = 1 elseif n > 3 then n = 3 end
                size = n
            end
        end
    elseif name == "colour" or name == "color" then
        if closing or sValue == nil then
            textColour = colours.white
        else
            local colour = parseColour(sValue)
            if colour then textColour = colour end
        end
    elseif name == "bg" or name == "background" then
        if not closing and sValue ~= nil then
            local colour = parseColour(sValue)
            if colour then bgColour = colour end
        end
    elseif name == "image" then
        if not closing and sValue ~= nil then
            drawImage(sValue)
        end
    elseif name == "link" then
        if not closing and sValue ~= nil then
            if checkCallback(sValue) then
                renderLink({ text = sValue, onclick = sValue })
            end
        end
    end
end

-- Read the tag beginning at `i` (the position of the opening "<") and apply it,
-- returning the index to continue scanning from.
local function readTag(source, i)
    local nClose = source:find(">", i + 1, true)
    if not nClose then return nil end
    local nextIndex = nClose + 1

    local sInner = trim(source:sub(i + 1, nClose - 1))
    local closing = false
    if sInner:sub(1, 1) == "/" then
        closing = true
        sInner = trim(sInner:sub(2))
    end

    local name, sRest = sInner:match("^([%a%d_%-]+)%s*(.*)$")
    if not name then return nextIndex end
    name = name:lower()
    sRest = trim(sRest)
    if sRest == "/" then sRest = "" end

    local sValue = parseArg(sRest)

    -- Allow the argument to follow the tag, e.g. "<colour>\"red\"" or "<size>3".
    if sValue == nil and not closing then
        local sNext = source:sub(nextIndex, nextIndex)
        if name == "size" then
            local sDigits = source:match("^%d+", nextIndex)
            if sDigits then
                sValue = sDigits
                nextIndex = nextIndex + #sDigits
            end
        elseif name == "colour" or name == "color" or name == "bg" or name == "background" or name == "image" then
            if sNext == "\"" then
                local nQuote = source:find("\"", nextIndex + 1, true)
                if nQuote then
                    sValue = source:sub(nextIndex + 1, nQuote - 1)
                    nextIndex = nQuote + 1
                end
            end
        end
    end

    -- The interactive tags carry their attributes and (for buttons) their label text
    -- inside the tag, so they are parsed specially here.
    if name == "button" and not closing then
        local onclick = parseAttr(sRest, "onclick")
        local bg = parseAttr(sRest, "bg")
        local nEnd = source:find("</button", nextIndex - 1, true)
        local text = ""
        if nEnd then
            text = source:sub(nextIndex, nEnd - 1)
            local nCloseEnd = source:find(">", nEnd, true)
            if nCloseEnd then nextIndex = nCloseEnd + 1 end
        end
        if checkCallback(onclick) then
            renderButton({ text = text, onclick = onclick, bg = bg })
        end
        return nextIndex
    elseif name == "input" and not closing then
        local sName = parseAttr(sRest, "name")
        if sName == nil then
            print("song: <input> requires a name attribute")
        else
            renderInput({
                name = sName,
                value = parseAttr(sRest, "value"),
                width = parseAttr(sRest, "width"),
            })
        end
        return nextIndex
    end

    applyTag(name, closing, sValue)

    -- A quoted string may follow a <br>, giving the text to write on the new line.
    if name == "br" and not closing then
        if sValue ~= nil then
            outputText(sValue)
        elseif source:sub(nextIndex, nextIndex) == "\"" then
            local nQuote = source:find("\"", nextIndex + 1, true)
            if nQuote then
                outputText(source:sub(nextIndex + 1, nQuote - 1))
                nextIndex = nQuote + 1
            end
        end
    end

    return nextIndex
end

--- Render a SONG document to the current terminal.
--
-- This records the region occupied by every interactive element it draws, so the
-- caller can dispatch mouse clicks to the right callback. It does not handle events
-- itself; use "song.run" to render and drive a full interactive interface.
--
-- @tparam string source The SONG document to render.
-- @treturn table The interactive elements that were drawn.
local function render(source)
    elements = {}
    local i, n = 1, #source
    while i <= n do
        local c = source:sub(i, i)
        if c == "\\" then
            if i < n then
                outputChar(source:sub(i + 1, i + 1))
                i = i + 2
            else
                outputChar("\\")
                i = i + 1
            end
        elseif c == "<" then
            if source:sub(i, i + 3) == "<!--" then
                local nEnd = source:find("-->", i + 4, true)
                i = nEnd and (nEnd + 3) or (n + 1)
            else
                local nextIndex = readTag(source, i)
                if nextIndex then
                    i = nextIndex
                else
                    outputText(source:sub(i))
                    i = n + 1
                end
            end
        elseif c == "\n" then
            newLine()
            i = i + 1
        elseif c == "\r" then
            i = i + 1
        else
            outputChar(c)
            i = i + 1
        end
    end
    return elements
end

--- Check a mouse position against the list of drawn elements, returning the element
--- under it.
--
-- @tparam table els The element list from a render call.
-- @tparam number x The mouse column.
-- @tparam number y The mouse row.
-- @treturn table|nil The element under the pointer, or nil.
local function hitElement(els, x, y)
    for i = #els, 1, -1 do
        local e = els[i]
        if x >= e.x1 and x <= e.x2 and y >= e.y1 and y <= e.y2 then
            return e
        end
    end
end

--- Read the current value of a named input box.
--
-- @tparam string name The name of the input.
-- @treturn string The input's current value, or "" if it has none.
-- @usage Read what the user typed into an input box.
--
--     local song = require("cc.song")
--     local function submit() print("You typed: " .. song.getInput("name")) end
local function getInput(name)
    return inputValues[name] or ""
end

--- Render a SONG document and then enter a loop that handles mouse clicks on
--- buttons, links and input boxes.
--
-- The loop returns when a callback returns the string `"quit"`. On any other return
-- (including nil) the document is re-rendered, so a callback can refresh the view
-- by fetching fresh data and have it appear automatically.
--
-- @tparam string text The SONG document to render, or a function producing it.
-- @tparam table tCallbacks The callbacks named by each `onclick` attribute.
-- @usage A small interactive counter.
--
--     local song = require("cc.song")
--     local n = 0
--     local function add() n = n + 1 end
--     song.run("<button onclick=\"add\">Add one</button><br>Count: ", { add = add })
local function run(text, tCallbacks)
    expect(1, text, "string", "function")
    expect(2, tCallbacks, "table")
    callbacks = tCallbacks
    focusedInput = nil

    while true do
        term.clear()
        term.setCursorPos(1, 1)
        textColour = colours.white
        bgColour = colours.black
        render(type(text) == "function" and text() or text)

        while true do
            local event = { os.pullEvent() }
            local sName = event[1]
            if sName == "mouse_click" then
                local x, y = event[3], event[4]
                local el = hitElement(elements, x, y)
                if el then
                    if el.type == "input" then
                        focusedInput = el.name
                        break
                    elseif el.onclick then
                        local fn = callbacks[el.onclick]
                        if fn then
                            local result = fn()
                            if result == "quit" then return end
                            break
                        end
                    end
                end
            elseif focusedInput and sName == "char" then
                local sChar = event[2]
                if #sChar == 1 and sChar:byte() < 128 then
                    inputValues[focusedInput] = (inputValues[focusedInput] or "") .. sChar
                    break
                end
            elseif focusedInput and sName == "key" then
                local nKey = event[2]
                if nKey == keys.enter then
                    break
                elseif nKey == keys.backspace then
                    local current = inputValues[focusedInput] or ""
                    if #current > 0 then
                        inputValues[focusedInput] = current:sub(1, -2)
                        break
                    end
                elseif nKey == keys.escape then
                    focusedInput = nil
                    break
                end
            end
        end
    end
end

return {
    render = render,
    run = run,
    getInput = getInput,
}

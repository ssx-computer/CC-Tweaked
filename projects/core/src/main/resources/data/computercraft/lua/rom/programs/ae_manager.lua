-- SPDX-FileCopyrightText: 2026 The CC: Tweaked Developers
--
-- SPDX-License-Identifier: LicenseRef-CCPL

--- An interactive, graphical manager for an AE2 ME network, built on the `cc.song`
--- renderer and the `cc.me` network module.
--
-- It shows the ME network's stored items, storage cells and power draw, lets you
-- register and revoke write keys, and push or extract items. Everything is driven by
-- buttons and input boxes drawn on the terminal with SONG HTML.

local song = require("cc.song")
local me = require("cc.me")

-- The screen's width. Used to lay out tables.
local termW = term.getSize()

-- The application's view state. One of "items", "keys" or "ops".
local view = "items"

-- Cached network data, refreshed on demand.
local items = {}
local keys = {}
local power = { stored = 0, max = 0, avgUsage = 0, powered = false }

-- A short status message shown at the bottom of the screen after an action.
local status = ""

-- The item currently selected in the "items" view.
local selectedItem = nil

-- The last error, if any.
local lastError = nil

--- Fetch fresh data from the ME network, wrapping errors in lastError.
local function refreshData()
    local ok, err = pcall(function()
        items = me.getItems()
        keys = me.listAuth()
        power = me.getPower()
    end)
    if ok then
        lastError = nil
        return true
    end
    lastError = tostring(err)
    return false
end

--- Refresh the cached network data. Used as a button callback.
local function refresh()
    status = refreshData() and "已刷新" or ("刷新失败: " .. (lastError or ""))
end

--- Switch to the item listing view.
local function showItems()
    view = "items"
    selectedItem = nil
    status = ""
end

--- Switch to the key management view.
local function showKeys()
    view = "keys"
    status = ""
end

--- Switch to the item operation view.
local function showOps()
    view = "ops"
    status = ""
end

--- Quit the application.
local function quit()
    return "quit"
end

--- Register a new write key from the "new key" input boxes.
local function addKey()
    local name = song.getInput("key_name")
    local itemsList = song.getInput("key_items")
    if name == "" then
        status = "请输入 key 名称"
        return
    end

    local itemIds = {}
    for part in itemsList:gmatch("[^,%s]+") do
        table.insert(itemIds, part)
    end
    local list = #itemIds > 0 and itemIds or nil

    local ok, err = pcall(me.addAuthKey, name, list)
    if ok then
        status = ("已添加 key '%s'"):format(name)
    else
        status = ("添加失败: %s"):format(tostring(err))
    end
end

--- Remove the key currently typed into the "remove key" input box.
local function removeKey()
    local name = song.getInput("rm_key")
    if name == "" then
        status = "请输入要删除的 key 名称"
        return
    end
    local ok, err = pcall(me.removeAuthKey, name)
    if ok then
        status = ("已删除 key '%s'"):format(name)
    else
        status = ("删除失败: %s"):format(tostring(err))
    end
end

--- Push a stack of items into the ME network from the operation view's inputs.
local function pushItem()
    local name = song.getInput("op_item")
    local count = tonumber(song.getInput("op_count")) or 64
    local key = song.getInput("op_key")
    if name == "" then
        status = "请输入物品名称"
        return
    end
    local ok, result = pcall(me.pushItem, { name = name, count = count, key = key })
    if ok then
        status = ("已放入 %d 个 %s"):format(result, name)
    else
        status = ("放入失败: %s"):format(tostring(result))
    end
end

--- Extract a stack of items out of the ME network.
local function extractItem()
    local name = song.getInput("op_item")
    local count = tonumber(song.getInput("op_count")) or 64
    local key = song.getInput("op_key")
    if name == "" then
        status = "请输入物品名称"
        return
    end
    local ok, result = pcall(me.extractItem, { name = name, count = count, key = key })
    if ok then
        status = ("已取出 %d 个 %s"):format(result, name)
    else
        status = ("取出失败: %s"):format(tostring(result))
    end
end

--- Select an item in the list, remembering it so it can be used in the operation view.
local function selectItem(name)
    selectedItem = name
    status = ("已选中: %s"):format(name)
end

--- Turn a number into a compact string, e.g. 1234 becomes "1.23K".
local function compact(n)
    if n >= 1e9 then return ("%.2fG"):format(n / 1e9) end
    if n >= 1e6 then return ("%.2fM"):format(n / 1e6) end
    if n >= 1e3 then return ("%.1fK"):format(n / 1e3) end
    return tostring(math.floor(n))
end

--- Build the SONG document for the item listing view.
local function buildItemsView()
    local b = {}

    table.insert(b, "<colour>#ffffff</colour><bg>#000000</bg>")
    table.insert(b, "<size>2</size>AE 物品列表<size>")
    table.insert(b, "<br>")

    if power.powered then
        table.insert(b, ("<colour>#55ff55</colour>已连接 · 电量 %.1f%%<colour>\n"):format(
            power.max > 0 and (power.stored / power.max * 100) or 0))
    else
        table.insert(b, "<colour>#ff5555</colour>未连接 ME 网络<colour>\n")
    end
    table.insert(b, ("<colour>#aaaaaa</colour>存储 %s / %s AE · 用能 %s AE/t<colour>\n\n"):format(
        compact(power.stored), compact(power.max), compact(power.avgUsage)))

    if #items == 0 then
        table.insert(b, "<colour>#ffff55</colour>（网络中没有存储的物品）<colour>\n\n")
    else
        for i = 1, math.min(#items, termW >= 51 and 15 or 12) do
            local item = items[i]
            table.insert(b, ("%2d. "):format(i))
            table.insert(b, ("<colour>#55ffff</colour><link onclick=\"sel_%d\">%s</link><colour>"):format(i, item.display or item.name))
            table.insert(b, ("  x%s\n"):format(compact(item.count)))
            table.insert(b, "<button onclick=\"extract_one\">取</button>\n")
        end
    end

    table.insert(b, "\n<bg>#333333</bg><button onclick=\"refresh\">刷新</button>")
    table.insert(b, "<button onclick=\"nav_keys\">鉴权</button>")
    table.insert(b, "<button onclick=\"nav_ops\">操作</button>")
    table.insert(b, "<button onclick=\"quit\">退出</button><bg>")

    if selectedItem then
        table.insert(b, ("\n已选中: %s"):format(selectedItem))
    end

    return table.concat(b)
end

--- Build the SONG document for the key management view.
local function buildKeysView()
    local b = {}

    table.insert(b, "<colour>#ffffff</colour><bg>#000000</bg>")
    table.insert(b, "<size>2</size>鉴权 key 管理<size>")
    table.insert(b, "<br>")

    table.insert(b, "<colour>#aaaaaa</colour>写权限 key 列表：<colour>\n\n")
    local nKeys = 0
    for name, itemIds in pairs(keys) do
        nKeys = nKeys + 1
        table.insert(b, ("<colour>#55ffff</colour>%s<colour>"):format(name))
        if type(itemIds) == "table" and #itemIds > 0 then
            table.insert(b, ("  →  %s\n"):format(table.concat(itemIds, ", ")))
        else
            table.insert(b, "  →  全部物品\n")
        end
    end
    if nKeys == 0 then
        table.insert(b, "<colour>#ffff55</colour>（还没有注册任何 key）<colour>\n\n")
    end

    table.insert(b, "\n<colour>#ffffff</colour>添加 key：<colour>")
    table.insert(b, "<input name=\"key_name\" width=\"12\">")
    table.insert(b, "  物品(<colour>#aaaaaa</colour>逗号分隔, 留空=全部<colour>)：")
    table.insert(b, "<input name=\"key_items\" width=\"16\">")
    table.insert(b, "<button onclick=\"add_key\">添加</button>\n")

    table.insert(b, "<colour>#ffffff</colour>删除 key：<colour>")
    table.insert(b, "<input name=\"rm_key\" width=\"12\">")
    table.insert(b, "<button onclick=\"rm_key\">删除</button>\n")

    table.insert(b, "\n<bg>#333333</bg><button onclick=\"refresh\">刷新</button>")
    table.insert(b, "<button onclick=\"nav_items\">物品</button>")
    table.insert(b, "<button onclick=\"nav_ops\">操作</button>")
    table.insert(b, "<button onclick=\"quit\">退出</button><bg>")

    return table.concat(b)
end

--- Build the SONG document for the item operation view.
local function buildOpsView()
    local b = {}

    table.insert(b, "<colour>#ffffff</colour><bg>#000000</bg>")
    table.insert(b, "<size>2</size>物品操作<size>")
    table.insert(b, "<br>")

    if selectedItem then
        table.insert(b, ("<colour>#55ffff</colour>已选中物品: %s<colour>\n"):format(selectedItem))
    end

    table.insert(b, "\n<colour>#ffffff</colour>物品名称：<colour>")
    table.insert(b, "<input name=\"op_item\" width=\"20\">\n")
    table.insert(b, "<colour>#ffffff</colour>数量（默认 64）：<colour>")
    table.insert(b, "<input name=\"op_count\" width=\"8\">\n")
    table.insert(b, "<colour>#ffffff</colour>写权限 key（可空）：<colour>")
    table.insert(b, "<input name=\"op_key\" width=\"12\">\n")

    table.insert(b, "\n<bg>#333333</bg>")
    table.insert(b, "<button onclick=\"push_item\">存入 ME</button>")
    table.insert(b, "<button onclick=\"extract_item\">取出 ME</button>")
    table.insert(b, "<button onclick=\"nav_items\">物品</button>")
    table.insert(b, "<button onclick=\"nav_keys\">鉴权</button>")
    table.insert(b, "<button onclick=\"quit\">退出</button><bg>")

    return table.concat(b)
end

--- Build the SONG document for the current view, appending the status bar.
local function buildDocument()
    local doc
    if view == "keys" then
        doc = buildKeysView()
    elseif view == "ops" then
        doc = buildOpsView()
    else
        doc = buildItemsView()
    end
    if status ~= "" then
        doc = doc .. "<bg>#111111</bg><colour>#ffff55</colour> " .. status .. " <colour><bg>"
    end
    return doc
end

-- Build the callback table. The "sel_<n>" links map onto a single callback so they
-- can select items from the list.
local callbacks = {
    refresh = refresh,
    nav_items = showItems,
    nav_keys = showKeys,
    nav_ops = showOps,
    quit = quit,
    add_key = addKey,
    rm_key = removeKey,
    push_item = pushItem,
    extract_item = extractItem,
    extract_one = function() status = "请在“操作”视图填写物品后取出" end,
}

-- The "sel_<n>" callbacks cannot be written by hand, so they are added dynamically.
-- Each one selects the item at the given index in the cached items list.
for i = 1, 64 do
    local n = i
    callbacks["sel_" .. n] = function()
        if items[n] then selectItem(items[n].name or items[n].display) end
    end
end

-- Load fresh data once before showing the interface.
refreshData()

song.run(buildDocument, callbacks)

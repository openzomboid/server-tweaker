--
-- Copyright (c) 2023 outdead.
-- Use of this source code is governed by the MIT license
-- that can be found in the LICENSE file.
--

-- openutils contains shared defines.
openutils = {
    version = "0.9.0", -- in semantic versioning (http://semver.org/)
    role = {
        ["admin"] = 5, ["moderator"] = 4, ["overseer"]= 3, ["gm"] = 2, ["observer"] = 1, ["none"] = 0,
    },
    json = require "vendor/json"
}

-- BoolToString converts bool to string.
function openutils.BoolToString(value)
    if value == true then
        return "true"
    end

    return "false"
end

-- ConvertTableToJson returns json formatted string from table object.
function openutils.ConvertTableToJson(tbl)
    return openutils.json:encode(tbl)
end

-- ConvertJsonToTable returns table from json formatted string.
function openutils.ConvertJsonToTable(data)
    return openutils.json:decode(data)
end

-- ObjectLen returns count of elements in list.
function openutils.ObjectLen(items)
    if items == nil then
        return 0
    end

    local count = 0
    for _, item in pairs(items) do
        count = count + 1
    end

    return count
end

-- PrintTableRecursive prints whole table to console.
function openutils.PrintTableRecursive(tbl, indent, depth)
    if not indent then indent = 0 end

    if depth ~= 0 and indent >= depth then
        return
    end

    if tbl == nil then
        return
    end

    for k, v in pairs(tbl) do
        formatting = string.rep("  ", indent) .. k .. ": "
        if type(v) == "table" then
            print(formatting)
            openutils.PrintTableRecursive(v, indent+1, depth)
        else
            print(formatting .. tostring(v))
        end
    end
end

-- RemoveDuplicates removes duplicates from list.
function openutils.RemoveDuplicates(list)
    local result, seen = {}, {}

    for _, item in ipairs(list) do
        if not seen[item] then
            seen[item] = true
            table.insert(result, item)
        end
    end

    return result
end

-- CopyObject copies object. Copies only root level.
function openutils.CopyObject(object)
    if not object then return object end

    local u = {}
    for k, v in pairs(object) do u[k] = v end

    return setmetatable(u, getmetatable(object))
end

-- DeepCopyObject copies object. To start copy all object keep "seen" var nil.
function openutils.DeepCopyObject(o, seen)
    seen = seen or {}
    if o == nil then return nil end
    if seen[o] then return seen[o] end

    local no
    if type(o) == 'table' then
        no = {}
        seen[o] = no

        for k, v in pairs(o) do
            no[k] = openutils.DeepCopyObject(v, seen)
        end

        setmetatable(no, openutils.DeepCopyObject(getmetatable(o), seen))
    else -- number, string, boolean, etc
        no = o
    end

    return no
end

-- GetRandomElements returns random elements from table object.
function openutils.GetRandomElements(objects, num)
    local result = {}
    local keys = {}

    for k in pairs(objects) do
        table.insert(keys, k)
    end

    if #keys <= num then
        return objects
    end

    for i=1, num do
        local randNumber = openutils.RandomInt(1, #keys)
        local key = keys[randNumber]

        if result[key] == nil then
            result[key] = objects[key]
        end
    end

    return result
end

-- PrintEvents prints loaded events to console.
function openutils.PrintEvents()
    print (openutils.PrintObject(Events));
end

-- GetGlobalFunctions returns all global functions names.
function openutils.GetGlobalFunctions()
    local array = {};

    for name, value in pairs(_G) do
        if type(value) == 'function' and string.find(tostring(value), 'function ') == 1 then
            table.insert(array, name);
        end
    end

    table.sort(array, function(a, b) return a:upper() < b:upper() end);

    return array;
end

-- ExecAfterTicks executes function fn after n ticks.
-- If n == 0 immediately executes fn.
-- If n < 0 does nothing.
-- Not supported args to callback function.
function openutils.ExecAfterTicks(fn, n)
    if n == 0 then
        fn()
        return
    elseif n < 0 then
        return
    end

    local c = 0
    local ticker = {}

    ticker.OnTick = function()
        c = c + 1

        if c == n then
            Events.OnTick.Remove(ticker.OnTick);

            fn();
        end
    end

    Events.OnTick.Add(ticker.OnTick);
end

-- ExecAfterCharacterCreated executes function fn after character created on event .
-- Not supported args to callback function.
function openutils.ExecAfterCharacterCreated(fn)
    local ticker = {}

    ticker.OnTick = function()
        local character = getPlayer();

        if character then
            Events.OnTick.Remove(ticker.OnTick);

            fn();
        end
    end

    Events.OnTick.Add(ticker.OnTick);
end

-- IsPointInRectangle returns true if XY point is inside the rectangle.
function openutils.IsPointInRectangle(x, y, x_top, y_top, x_bottom, y_bottom)
    return (x >= x_top and x <= x_bottom and y >= y_top and y <= y_bottom) or false;
end

-- HasPermission returns true if character's access level equal or greater
-- then needle. Otherwise returns false.
function openutils.HasPermission(character, needle)
    if character == nil then
        return false
    end

    local roleLevel = openutils.role[string.lower(character:getAccessLevel())];
    if roleLevel == nil then roleLevel = 0 end

    local needleLevel = openutils.role[string.lower(needle)]
    if needleLevel == nil then needleLevel = 99 end

    if roleLevel < needleLevel then
        -- Level is lower than needle level.
        return false
    end

    return true;
end

-- GetSafehouseByXY returns safehouse by XY point.
function openutils.GetSafehouseByXY(x, y)
    local safehouses = SafeHouse.getSafehouseList();

    for i = 0, safehouses:size() - 1 do
        local safehouse = safehouses:get(i);

        if openutils.IsPointInRectangle(x, y, safehouse:getX(), safehouse:getY(), safehouse:getX2(), safehouse:getY2()) then
            return safehouse;
        end
    end

    return nil
end

-- SetSafehouseData creates new SafeHouse.
function openutils.SetSafehouseData(_title, _owner, _members, _x, _y, _w, _h)
    local safehouse = SafeHouse.addSafeHouse(_x, _y, _w, _h, _owner)

    safehouse:setTitle(_title)
    safehouse:setOwner(_owner)

    local members = luautils.split(_members, ",")

    if #members > 0 then
        for i = 1, #members do
            safehouse:addPlayer(members[i])
        end
    end

    return safehouse
end

-- IsIntersectingAnotherSafehouse returns true if coordinates belongs to another Safehouse.
function openutils.IsIntersectingAnotherSafehouse(X1, Y1, X2, Y2)
    for xVal = X1, X2-1 do
        for yVal = Y1, Y2-1 do
            local sqObj = getCell():getOrCreateGridSquare(xVal, yVal, 0);
            if sqObj then
                if SafeHouse.getSafeHouse(sqObj) then
                    return true;
                end
            end
        end
    end

    return false;
end

-- CanBeSafehouse checks a building in square to see if it can be a Safehouse.
function openutils.CanBeSafehouse(square, character, options)
    options = options or {
        SafehouseAreaLimit = 0,
        CheckSafehouseIntersections = false,
        SafehouseDeadZone = 0,
    }

    local building = square:getBuilding()
    if not building then
        return getText("ContextMenu_NotBuilding")
    end

    local def = building:getDef()
    if not def then
        return getText("ContextMenu_NotBuilding")
    end

    if options.CheckSafehouseIntersections then
        local x1 = def:getX()-2-options.SafehouseDeadZone;
        local y1 = def:getY()-2-options.SafehouseDeadZone;
        local x2 = def:getX2()+2+options.SafehouseDeadZone;
        local y2 = def:getY2()+2+options.SafehouseDeadZone;

        if openutils.IsIntersectingAnotherSafehouse(x1, y1, x2, y2) then
            return getText("ContextMenu_IntersectsWithAnotherSafehouse")
        end
    end

    return ""
end

-- IsUsernameMemberOfSafehouse returns true if username is a member of safehouse.
function openutils.IsUsernameMemberOfSafehouse(username, safehouse)
    if not safehouse or not username then
        return false
    end

    if not instanceof(safehouse, 'SafeHouse') then
        return false
    end

    if safehouse:getOwner() == username then
        return true;
    end;

    local members = safehouse:getPlayers();

    if members then
        for j = 0, members:size() - 1 do
            if members:get(j) == username then
                return true
            end
        end
    end

    return false;
end

-- IsPlayerAllowedActionInSafehouse returns true if character is an admin
-- on a member of safehouse.
function openutils.IsPlayerAllowedActionInSafehouse(character, safehouse)
    local allowed = openutils.IsUsernameMemberOfSafehouse(character:getUsername(), safehouse)
    if allowed then
        return allowed
    end

    return safehouse:playerAllowed(character)
end

-- IsInSafehouseSouthEastExtraTile returns true if point belongs to south-east tile of safehouse.
function openutils.IsInSafehouseSouthEastExtraTile(safehouse, x, y)
    return openutils.IsInSafehouseSouthExtraLine(safehouse, x, y) and openutils.IsInSafehouseEastExtraLine(safehouse, x, y)
end

-- IsInSafehouseSouthExtraLine returns true if point belongs to south border of safehouse.
function openutils.IsInSafehouseSouthExtraLine(safehouse, x, y)
    if safehouse then
        if openutils.IsPointInRectangle(x, y, safehouse:getX(), safehouse:getY2(), safehouse:getX2(), safehouse:getY2()) then
            return true;
        end
    end

    return false
end

-- IsInSafehouseEastExtraLine returns true if point belongs to east border of safehouse.
function openutils.IsInSafehouseEastExtraLine(safehouse, x, y)
    if safehouse then
        if openutils.IsPointInRectangle(x, y, safehouse:getX2(), safehouse:getY(), safehouse:getX2(), safehouse:getY2()) then
            return true;
        end
    end

    return false
end

-- RandomInt return random int between min and max.
function openutils.RandomInt(min, max)
    return ZombRand(max-min) + min
end

-- NewUUID returns new uuid.
function openutils.NewUUID()
    local template ='xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'
    return string.gsub(template, '[xy]', function (c)
        local v = (c == 'x') and openutils.RandomInt(0, 0xf) or openutils.RandomInt(8, 0xb)
        return string.format('%x', v)
    end)
end

-- StopTheWorld locks all lua code for s seconds.
function openutils.StopTheWorld(s)
    local now = os.time()
    local newtime = now + s

    while (now < newtime) do
        now = os.time()
    end
end

-- IsVehicleCheat returns true Vehicle cheats enabled.
function openutils.IsVehicleCheat()
    local cheat = getCore():getDebug() and getDebugOptions():getBoolean("Cheat.Vehicle.MechanicsAnywhere")

    return ISVehicleMechanics.cheat or cheat
end

-- openutils.GetSquareFromWorldObjects extracts the grid square location from a list of world objects.
-- It iterates through the provided world objects table, verifies that the item has a valid getSquare method, and returns the first found IsoGridSquare instance.
function openutils.GetSquareFromWorldObjects(worldobjects)
    if not worldobjects or type(worldobjects) ~= "table" then
        return nil
    end

    for i, v in ipairs(worldobjects) do
        if v and type(v.getSquare) == "function" then
            local square = v:getSquare()
            if square then
                return square
            end
        end
    end

    return nil
end

-- GetOrCreateContextOptionWithMenu finds or creates context option by name.
function openutils.GetOrCreateContextOptionWithMenu(name, context, worldobjects)
    local option = context:getOptionFromName(name)
    if not option then
        option = context:addOption(name, worldobjects, nil);
        local menu = ISContextMenu:getNew(context);
        context:addSubMenu(option, menu);

        return option, menu;
    end

    local menu = context:getSubMenu(option.subOption);
    if menu then
        context:addSubMenu(option, menu);
    end

    return option, menu;
end

--- Now returns the current system timestamp in milliseconds using getTimestampMs or getTimeInMillis,
--- defaulting to 0 if unavailable.
--- @return number timestamp The current time in milliseconds, or 0 if no timestamp function is available.
function openutils.Now()
    if getTimestampMs then return getTimestampMs() end
    if getTimeInMillis then return getTimeInMillis() end

    return 0
end

--- PrintToChat outputs a text line to the console and appends it safely to all active chat tabs in ISChat,
--- supporting LD_ModifiedChat if loaded.
--- @param line string The text message to display in the console and chat window.
function openutils.PrintToChat(line)
    if not line then return end
    print(line)

    local chat = ISChat.instance
    if not chat then return end

    local targets = {}
    if chat.tabs and #chat.tabs > 0 then
        for _, tab in ipairs(chat.tabs) do
            table.insert(targets, tab)
        end
    end

    if chat.chatText then
        local found = false
        for _, t in ipairs(targets) do
            if t == chat.chatText then found = true; break end
        end
        if not found then table.insert(targets, chat.chatText) end
    end

    if #targets == 0 and chat.defaultTab then
        table.insert(targets, chat.defaultTab)
    end

    -- TODO: Change name after merge LD_ModifiedChat to Server Tweaker.
    if LD_ModifiedChat and LD_ModifiedChat.deliverLineToTab then
        for _, tab in ipairs(targets) do
            pcall(function() LD_ModifiedChat.deliverLineToTab(chat, tab, line, nil) end)
        end

        if chat.setVisible then chat:setVisible(true) end
        return
    end

    for _, tab in ipairs(targets) do
        if tab and tab.chatTextLines then
            table.insert(tab.chatTextLines, line .. " <LINE> ")
            if #tab.chatTextLines > (ISChat.maxLine or 100) then
                table.remove(tab.chatTextLines, 1)
            end

            local newText = ""
            for i, v in ipairs(tab.chatTextLines) do
                if i == #tab.chatTextLines then
                    newText = newText .. string.gsub(v, " <LINE> $", "")
                else
                    newText = newText .. v
                end
            end

            tab.text = newText
            if tab.paginate then tab:paginate() end
            if tab.setYScroll then tab:setYScroll(-10000) end
        end
    end

    if chat.setVisible then chat:setVisible(true) end
end

--- IsProtectedZone checks whether a square is inside an active protected zone (Safehouse or LD_CustomLocations public zone)
--- @param sq IsoGridSquare
--- @return boolean
function openutils.IsProtectedZone(sq)
    if not sq then return false end

    -- Official character or faction safehouse
    if SafeHouse and SafeHouse.getSafeHouse and SafeHouse.getSafeHouse(sq) ~= nil then
        return true
    end

    -- LD_CustomLocations public zone / server hub / market (standalone or integrated into Last Day)
    -- TODO Think about removing external mod support.
    local customLoc = LD_CustomLocations or (LastDay and LastDay.CustomLocations)
    if customLoc then
        if customLoc.getZoneAt then
            local zone = customLoc.getZoneAt(sq:getX(), sq:getY())
            if zone and zone.enabled ~= false then
                return true
            end
        end

        if customLoc.isBuildingOrSquareInAnyZone and customLoc.isBuildingOrSquareInAnyZone(sq) then
            return true
        end
    end

    return false
end

--- AddHaloText displays a color-coded floating halo notification above a character's head, falling back to HaloTextHelper if setHaloNote fails.
--- 1. Primary: IsoGameCharacter.setHaloNote with integer RGB (0..255) and float duration (120.0 = ~2s)
--- 2. Secondary fallback: HaloTextHelper with 3 arguments (character, text, "[br/]")
--- 3. Explicit BBCode neon coloring [col=75,255,75] / [col=255,80,80] guarantees visibility on any biome, night, and prevents admin role dark-blue inheritance
--- @param character IsoPlayer|IsoGameCharacter
--- @param text string
--- @param isGood boolean
function openutils.AddHaloText(character, text, isGood)
    if not character or not text or text == "" then return end

    local colTag = isGood and "[col=75,255,75]" or "[col=255,80,80]"
    local coloredText = colTag .. text .. "[/]"
    local r = isGood and 75 or 255
    local g = isGood and 255 or 80
    local b = isGood and 75 or 80

    -- Primary method: native IsoGameCharacter.setHaloNote (int RGB 0..255, float dispTime)
    if character.setHaloNote then
        local ok = pcall(function()
            character:setHaloNote(coloredText, r, g, b, 120.0)
        end)
        if ok then return end
    end

    -- Secondary fallback: HaloTextHelper with 3 arguments (character, text, separator)
    if HaloTextHelper then
        pcall(function()
            if isGood and HaloTextHelper.addGoodText then
                HaloTextHelper.addGoodText(character, coloredText, "[br/]")
            elseif not isGood and HaloTextHelper.addBadText then
                HaloTextHelper.addBadText(character, coloredText, "[br/]")
            elseif HaloTextHelper.addText then
                HaloTextHelper.addText(character, coloredText, "[br/]")
            end
        end)
    end
end

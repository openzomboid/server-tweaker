--
-- Copyright (c) 2026 outdead and Kilenhad.
-- Use of this source code is governed by the MIT license
-- that can be found in the LICENSE file.
--

local logger = ConsoleLogger.new()

local STRICT_ADMIN_ROLES = {
    ["admin"] = true,
    ["moderator"] = true,
    ["gm"] = true,
}

local playerRateState = {}
local playerRateCount = 0

local squareCheckCache = {}
local squareCheckCount = 0

local ALLOWED_CLUTTER_REASONS = {
    ["TileLimit"] = true,
    ["SafehouseLimit"] = true,
}

local BLOCKED_PACK_CONTAINER_TYPES = {
    ["floor"] = true,
    ["fridge"] = true,
    ["freezer"] = true,
    ["microwave"] = true,
    ["stove"] = true,
    ["oven"] = true,
    ["campfire"] = true,
    ["barbecue"] = true,
    ["woodstove"] = true,
    ["fireplace"] = true,
    ["mannequin"] = true,
    ["composter"] = true,
}

local function isSafePackTarget(obj, cont)
    if not obj or not cont then return false end

    if instanceof(obj, "IsoWorldInventoryObject") or
            instanceof(obj, "IsoDeadBody") or
            instanceof(obj, "IsoCompost") or
            instanceof(obj, "IsoMannequin") or
            instanceof(obj, "IsoStove") or
            instanceof(obj, "IsoFireplace") or
            instanceof(obj, "IsoBarbecue") or
            instanceof(obj, "BaseVehicle") then
        return false
    end

    local cType = cont.getType and string.lower(tostring(cont:getType() or "")) or ""
    if BLOCKED_PACK_CONTAINER_TYPES[cType] then
        return false
    end

    return true
end

local function getPlayerRateKey(character)
    if not character then return "unknown" end

    local name = character.getUsername and tostring(character:getUsername() or "") or ""
    -- SteamID is incorrect. TODO: Find a way to get real SteamID
    local steam = character.getSteamID and tostring(character:getSteamID() or "") or ""

    return steam .. ":" .. name
end

local function sanitizeLogToken(val, maxLen)
    local s = tostring(val or "unknown")
    s = s:gsub("[%c]", " ")

    if #s > maxLen then
        s = string.sub(s, 1, maxLen)
    end

    return s
end

ClutterLimiterServer = {}

--- Unified audit logger for ClutterLimiter
--- Writes to print/DebugLog always; writes to native Zomboid/Logs/*_<logCategory>.txt only when logCategory is provided.
--- Respects Log Extender domain priority by keeping item.txt focused on item/container events.
--- @param text string
--- @param logCategory string|nil ("item", "admin", or nil for console only)
function ClutterLimiterServer.log(text, logCategory)
    logger.Debug("ClutterLimiter: " .. tostring(text))

    -- Temporary turn of logfiles. Used only server-console.txt/coop-console.txt/DebugLog-server.txt
    logCategory = nil

    if logCategory and writeLog then
        pcall(function()
            local msg = string.format("[ClutterLimiter] %s", tostring(text))
            writeLog(logCategory, msg)
        end)
    end
end

--- Unified sandbox option getter with safe fallbacks
--- @param name string
--- @param defaultVal any
--- @return any
function ClutterLimiterServer.getOption(name, defaultVal)
    if SandboxVars and SandboxVars.ServerTweaker and SandboxVars.ServerTweaker[name] ~= nil then
        return SandboxVars.ServerTweaker[name]
    end

    if getSandboxOptions and getSandboxOptions() then
        local opt = getSandboxOptions():getOptionByName("ServerTweaker." .. name)
        if opt and opt.getValue then
            return opt:getValue()
        end
    end

    return defaultVal
end

--- Check if a character has administrative permissions (Admin, Moderator, and GM; observers and users are denied)
--- @param character IsoPlayer|IsoGameCharacter
--- @return boolean
function ClutterLimiterServer.isPlayerAdmin(character)
    if not character then return false end
    if not ClutterLimiterServer.getOption("AdminImmunity", true) then
        return false
    end

    -- In single-player, allow only if debug mode is active
    if not isClient() and not isServer() then
        if getCore() and getCore().getDebug and getCore():getDebug() then
            return true
        end
        return false
    end

    -- Strict check on IsoPlayer access level (strictly admin and moderator)
    if character.getAccessLevel then
        local lvl = string.lower(tostring(character:getAccessLevel() or ""))
        if STRICT_ADMIN_ROLES[lvl] then
            return true
        end
    end

    -- Build 42 role object check
    if character.getRole and character:getRole() then
        local role = character:getRole()
        local rName = role.getName and string.lower(tostring(role:getName() or ""))
        if STRICT_ADMIN_ROLES[rName] then
            return true
        end
    end

    -- Client local character fallback (no isAdmin() to ensure GMs and overseers are strictly blocked)
    if isClient() and not isServer() then
        if getAccessLevel then
            local ok, lvl = pcall(getAccessLevel)
            if ok and lvl and STRICT_ADMIN_ROLES[string.lower(tostring(lvl))] then
                return true
            end
        end
    end

    return false
end

--- Check whether an IsoWorldInventoryObject is a permanently placed 3D item
--- (Placed items have IgnoreRemoveSandbox == true in vanilla PZ)
--- Discarded/dropped items awaiting vanilla floor despawn return false.
--- @param wObj IsoWorldInventoryObject
--- @return boolean
function ClutterLimiterServer.isPlacedWorldObject(wObj)
    if not wObj then return false end

    if wObj.isIgnoreRemoveSandbox then
        local ok, isIgnored = pcall(function() return wObj:isIgnoreRemoveSandbox() end)
        if ok and isIgnored then
            return true
        end
    end

    if wObj.isExtendedPlacement then
        local ok, ext = pcall(function() return wObj:isExtendedPlacement() end)
        if ok and ext then
            return true
        end
    end

    if wObj.isSurfaceOffset then
        local ok, surf = pcall(function() return wObj:isSurfaceOffset() end)
        if ok and surf then
            return true
        end
    end

    return false
end

--- Count 3D placed world inventory objects across an entire safehouse (ignores dropped trash)
--- Supports optional maxLimit for fast O(limit) early exit during placement checks.
--- @param sh SafeHouse
--- @param maxLimit number|nil
--- @return number
function ClutterLimiterServer.countSafehouseClutter(sh, maxLimit)
    if not sh then return 0 end

    local cell = getCell()
    if not cell then return 0 end

    local minX = sh:getX()
    local maxX = minX + sh:getW() - 1
    local minY = sh:getY()
    local maxY = minY + sh:getH() - 1

    local count = 0

    for x = minX, maxX do
        for y = minY, maxY do
            for z = 0, 7 do
                local sq = cell:getGridSquare(x, y, z)

                if sq then
                    local wObjs = sq:getWorldObjects()

                    if wObjs and wObjs:size() > 0 then
                        for i = 0, wObjs:size() - 1 do
                            local wObj = wObjs:get(i)

                            if ClutterLimiterServer.isPlacedWorldObject(wObj) then
                                count = count + 1

                                if maxLimit and count >= maxLimit then
                                    return count
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    return count
end

--- Scan all loaded safehouses on the server and return clutter counts
--- @return table
function ClutterLimiterServer.scanAllSafehousesClutter()
    local report = {}

    if not SafeHouse or not SafeHouse.getSafehouseList then
        return report
    end

    local shList = SafeHouse.getSafehouseList()
    if not shList then return report end

    local count = type(shList.size) == "function" and shList:size() or #shList

    for i = 0, count - 1 do
        local sh = type(shList.get) == "function" and shList:get(i) or shList[i + 1]

        if sh then
            local clutterCount = ClutterLimiterServer.countSafehouseClutter(sh)

            if clutterCount > 0 then
                table.insert(report, {
                    id = sh:getId(),
                    title = sh:getTitle() or sh:getOwner() or "Safehouse",
                    owner = sh:getOwner() or "Unknown",
                    count = clutterCount,
                    x = sh:getX(),
                    y = sh:getY()
                })
            end
        end
    end

    table.sort(report, function(a, b) return a.count > b.count end)
    return report
end

--- Pack excess 3D world items in a safehouse into existing storage containers
--- @param sh SafeHouse
--- @param adminPlayer IsoPlayer|nil
--- @return boolean success
--- @return table statusData
--- @return number packedCount
function ClutterLimiterServer.packSafehouseClutter(sh, adminPlayer)
    if not sh then
        return false, { status = "no_safehouse" }, 0
    end

    local cell = getCell()
    if not cell then
        return false, { status = "error", message = "Game cell not loaded." }, 0
    end

    local minX = sh:getX()
    local maxX = minX + sh:getW() - 1
    local minY = sh:getY()
    local maxY = minY + sh:getH() - 1
    local shTitle = sh:getTitle() or sh:getOwner() or "Safehouse"

    local worldItems = {}
    local availableContainers = {}

    for x = minX, maxX do
        for y = minY, maxY do
            for z = 0, 7 do
                local sq = cell:getGridSquare(x, y, z)
                if sq then
                    -- 1. Find 3D placed world items (ignore regular dropped items awaiting despawn)
                    local wObjs = sq:getWorldObjects()
                    if wObjs and wObjs:size() > 0 then
                        for i = wObjs:size() - 1, 0, -1 do
                            local wObj = wObjs:get(i)
                            local item = wObj and wObj:getItem()
                            if item and ClutterLimiterServer.isPlacedWorldObject(wObj) then
                                table.insert(worldItems, { sq = sq, wObj = wObj, item = item })
                            end
                        end
                    end

                    -- 2. Find safe storage containers (exclude floor, appliances, vehicles, bodies, mannequins)
                    local objs = sq:getObjects()
                    if objs and objs:size() > 0 then
                        for i = 0, objs:size() - 1 do
                            local obj = objs:get(i)
                            if obj and obj.getContainerCount then
                                for c = 0, obj:getContainerCount() - 1 do
                                    local cont = obj:getContainerByIndex(c)
                                    if isSafePackTarget(obj, cont) then
                                        table.insert(availableContainers, { obj = obj, container = cont })
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    local totalItems = #worldItems
    local maxAllowed = ClutterLimiterServer.getOption("MaxItemsPerSafehouse", 80)

    if totalItems <= maxAllowed then
        return true, {
            status = "none",
            shTitle = tostring(shTitle),
            totalItems = totalItems,
            maxAllowed = maxAllowed
        }, 0
    end

    if #availableContainers == 0 then
        return false, {
            status = "no_containers",
            shTitle = tostring(shTitle)
        }, 0
    end

    -- Pack excess items down to the configured safehouse limit (maxAllowed)
    local targetRemaining = maxAllowed
    local itemsToPackCount = totalItems - targetRemaining
    if itemsToPackCount > totalItems then itemsToPackCount = totalItems end

    local packedCount = 0
    local touchedContainers = {}

    for i = 1, itemsToPackCount do
        local entry = worldItems[i]
        local sq = entry.sq
        local wObj = entry.wObj
        local item = entry.item

        local targetCont = nil
        for _, cInfo in ipairs(availableContainers) do
            local cont = cInfo.container
            if (cont:getContentsWeight() + item:getUnequippedWeight()) <= cont:getCapacityWeight() then
                targetCont = cInfo
                break
            end
        end

        if not targetCont then
            targetCont = availableContainers[((i - 1) % #availableContainers) + 1]
        end

        if targetCont and sq and wObj and item then
            local itemType = item.getFullType and item:getFullType() or "unknown"
            local itemId = item.getID and item:getID() or 0

            local okAdd, errAdd = pcall(function()
                targetCont.container:AddItem(item)
            end)

            if okAdd then
                -- Safely remove world item from square and transmit removal to MP clients
                pcall(function()
                    sq:transmitRemoveItemFromSquare(wObj)
                end)
                pcall(function()
                    sq:removeWorldObject(wObj)
                end)
                pcall(function()
                    item:setWorldItem(nil)
                end)
                pcall(function()
                    targetCont.container:setDrawDirty(true)
                end)
                touchedContainers[targetCont] = true
                pcall(function()
                    sq:RecalcProperties()
                end)

                packedCount = packedCount + 1

                ClutterLimiterServer.log(string.format("[AUTO_PACK_ITEM] Moved '%s' (ID: %d) from floor at (%d,%d,%d) into container '%s' in safehouse '%s'", itemType, itemId, sq:getX(), sq:getY(), sq:getZ(), tostring(targetCont.container:getType() or "container"), shTitle), "item")
            else
                ClutterLimiterServer.log(string.format("[AUTO_PACK_ERROR] Failed to add item '%s' to container: %s", itemType, tostring(errAdd)), "admin")
            end
        end
    end

    -- Synchronize modified containers over network (single sync packet per container)
    for cInfo, _ in pairs(touchedContainers) do
        if cInfo.container then
            pcall(function()
                cInfo.container:setDrawDirty(true)

                cInfo.container:setExplored(true)
                cInfo.container:setHasBeenLooted(true)
            end)
        end

        if isServer() and GameServer and GameServer.sendItemsInContainer and cInfo.obj and cInfo.container then
            pcall(function()
                GameServer.sendItemsInContainer(cInfo.obj, cInfo.container)
            end)
        end
    end

    local remainingOnFloor = totalItems - packedCount
    local adminName = adminPlayer and adminPlayer:getUsername() or "Console"
    -- SteamID is incorrect. TODO: Find a way to get real SteamID
    local adminSteam = adminPlayer and adminPlayer.getSteamID and adminPlayer:getSteamID() or "no-steamid"
    ClutterLimiterServer.log(string.format("[AUTO_PACK] Admin '%s' [%s] packed %d world items into %d containers in safehouse '%s' (Owner: '%s', Coords: %d, %d). Remaining on floor: %d.", adminName, adminSteam, packedCount, #availableContainers, shTitle, tostring(sh:getOwner() or "Unknown"), minX, minY, remainingOnFloor), "admin")

    return true, {
        status = "success",
        shTitle = tostring(shTitle),
        packedCount = packedCount,
        containerCount = #availableContainers,
        remainingOnFloor = remainingOnFloor
    }, packedCount
end

function ClutterLimiterServer.onClientCommand(module, command, character, args)
    if not character then return end

    if module ~= "ServerTweaker" then return end

    local now = openutils.Now()
    local pKey = getPlayerRateKey(character)

    if playerRateCount > 256 then
        playerRateState = {}
        playerRateCount = 0
    end

    local pRate = playerRateState[pKey]

    if not pRate then
        pRate = { lastCheckMs = 0, lastBlockLogMs = 0 }
        playerRateState[pKey] = pRate
        playerRateCount = playerRateCount + 1
    end

    if command == "ScanClutter" then
        logger.Debug("ClutterLimiter: onClientCommand: ScanClutter")

        if not ClutterLimiterServer.isPlayerAdmin(character) then
            ClutterLimiterServer.log(string.format("Player %s attempted unauthorized ScanClutter", tostring(character:getUsername())), "admin")
            return
        end

        local report = ClutterLimiterServer.scanAllSafehousesClutter()
        local adminName = character and character:getUsername() or "Unknown"
        -- SteamID is incorrect. TODO: Find a way to get real SteamID
        local adminSteam = character and character.getSteamID and character:getSteamID() or "no-steamid"
        local topInfo = (#report > 0) and string.format("Top: '%s' (%d items)", tostring(report[1].title), report[1].count) or "None"

        ClutterLimiterServer.log(string.format("[ADMIN_SCAN] Admin '%s' [%s] scanned safehouses clutter. Found %d safehouses. %s", adminName, adminSteam, #report, topInfo), "admin")

        if isServer() then
            sendServerCommand(character, "ServerTweaker", "ClutterScanReport", { safehouses = report })
        else
            triggerEvent("OnServerCommand", "ServerTweaker", "ClutterScanReport", { safehouses = report })
        end
    elseif command == "LogClutterBlock" then
        logger.Debug("ClutterLimiter: onClientCommand: LogClutterBlock")

        if not ClutterLimiterServer.getOption("EnableClutterLimiter", true) then
            return
        end

        if ClutterLimiterServer.isPlayerAdmin(character) then
            return
        end

        if not args or type(args) ~= "table" then
            return
        end

        if type(args.x) ~= "number" or type(args.y) ~= "number" or type(args.z) ~= "number" then
            return
        end

        if args.z < 0 or args.z > 15 then return end

        local tx, ty, tz = math.floor(args.x), math.floor(args.y), math.floor(args.z)

        if character.getX and character.getY then
            if IsoUtils.DistanceTo(character:getX(), character:getY(), tx, ty) > 10 then
                return
            end
        end

        if now > 0 and (now - pRate.lastBlockLogMs) < 1000 then
            return
        end

        pRate.lastBlockLogMs = now

        local safeReason = ALLOWED_CLUTTER_REASONS[args.reason] and args.reason or "Limit"
        local safeItem = sanitizeLogToken(args.item, 64)
        local pName = character and character:getUsername() or "Unknown"
        -- SteamID is incorrect. TODO: Find a way to get real SteamID
        local pSteam = character and character.getSteamID and character:getSteamID() or "no-steamid"

        ClutterLimiterServer.log(string.format("[CLUTTER_BLOCK] Player '%s' [%s] blocked from placing '%s' at (%d, %d, %d). Reason: %s limit reached.", pName, pSteam, safeItem, tx, ty, tz, safeReason), "item")
    elseif command == "PackSafehouseClutter" then
        if not ClutterLimiterServer.isPlayerAdmin(character) then
            ClutterLimiterServer.log(string.format("Player %s attempted unauthorized PackSafehouseClutter", tostring(character:getUsername())), "admin")
            return
        end

        local sh = nil
        if args.shId and SafeHouse and SafeHouse.getSafehouseList then
            local shList = SafeHouse.getSafehouseList()

            if shList then
                local count = type(shList.size) == "function" and shList:size() or #shList

                for i = 0, count - 1 do
                    local cur = type(shList.get) == "function" and shList:get(i) or shList[i + 1]
                    if cur and cur:getId() == args.shId then
                        sh = cur
                        break
                    end
                end
            end
        end

        if not sh and type(args.x) == "number" and type(args.y) == "number" and SafeHouse and SafeHouse.getSafeHouse then
            local cell = getCell()
            local sq = cell and cell:getGridSquare(math.floor(args.x), math.floor(args.y), 0)
            if sq then
                sh = SafeHouse.getSafeHouse(sq)
            end
        end

        if not sh and character and character.getCurrentSquare then
            local pSq = character:getCurrentSquare()
            if pSq and SafeHouse and SafeHouse.getSafeHouse then
                sh = SafeHouse.getSafeHouse(pSq)
            end
        end

        if sh then
            local success, resultData, count = ClutterLimiterServer.packSafehouseClutter(sh, character)
            resultData.success = success
            resultData.count = count

            if isServer() then
                sendServerCommand(character, "ServerTweaker", "PackClutterFeedback", resultData)
            else
                triggerEvent("OnServerCommand", "ServerTweaker", "PackClutterFeedback", resultData)
            end
        else
            local failData = { success = false, status = "no_safehouse", count = 0 }

            if isServer() then
                sendServerCommand(character, "ServerTweaker", "PackClutterFeedback", failData)
            else
                triggerEvent("OnServerCommand", "ServerTweaker", "PackClutterFeedback", failData)
            end
        end
    end
end

function ClutterLimiterServer.init()
    Events.OnClientCommand.Add(ClutterLimiterServer.onClientCommand)
end

ClutterLimiterServer.init()

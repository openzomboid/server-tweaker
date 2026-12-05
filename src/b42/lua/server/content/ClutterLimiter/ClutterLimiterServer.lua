--
-- Copyright (c) 2026 outdead and Kilenhad.
-- Use of this source code is governed by the MIT license
-- that can be found in the LICENSE file.
--

local logger = ConsoleLogger.new()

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

--- isSafePackTarget determines whether a world object and its item container are valid, safe storage targets for
--- automatically packing excess clutter items.
--- @param obj IsoObject The world object housing the container, checked to exclude bodies, vehicles, appliances, mannequins, composters, and world inventory items.
--- @param cont ItemContainer The specific item container being evaluated against the blocked container types blacklist.
--- @return boolean isSafe True if the container is safe to pack items into, false otherwise.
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

--- getPlayerRateKey constructs a unique string identifier for a character by combining their SteamID and username
--- for rate-limiting tracking.
--- @param character IsoGameCharacter The player character object whose SteamID and username are extracted.
--- @return string key A composite identifier formatted as `"steamID:username"`, or `"unknown"` if the character is nil.
local function getPlayerRateKey(character)
    if not character then return "unknown" end

    local name = character.getUsername and tostring(character:getUsername() or "") or ""
    -- SteamID is incorrect. TODO: Find a way to get real SteamID
    local steam = character.getSteamID and tostring(character:getSteamID() or "") or ""

    return steam .. ":" .. name
end

--- sanitizeLogToken converts a value to a string, replaces control characters with spaces, and truncates it to a
--- maximum length for safe logging.
--- @param val any The input value to format as a log token (defaults to `"unknown"` if nil).
--- @param maxLen number The maximum allowed character length of the resulting string.
--- @return string token The sanitized and truncated string safe for log output.
local function sanitizeLogToken(val, maxLen)
    local s = tostring(val or "unknown")
    s = s:gsub("[%c]", " ")

    if #s > maxLen then
        s = string.sub(s, 1, maxLen)
    end

    return s
end

ClutterLimiterServer = {}

--- log writes a debug log message prefixed with "ClutterLimiter:" and optionally outputs it to a dedicated
--- server log file category via writeLog.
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

--- ScanAllSafehousesClutter scans all loaded safehouses on the server and return clutter counts.
--- @return table
function ClutterLimiterServer.ScanAllSafehousesClutter()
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
            local clutterCount = ClutterLimiterShared.CountSafehouseClutter(sh)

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

--- PackSafehouseClutter packs excess 3D world items in a safehouse into existing storage containers.
--- @param sh SafeHouse
--- @param adminPlayer IsoPlayer|nil
--- @return boolean success
--- @return table statusData
--- @return number packedCount
function ClutterLimiterServer.PackSafehouseClutter(sh, adminPlayer)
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
                    -- Find 3D placed world items (ignore regular dropped items awaiting despawn)
                    local wObjs = sq:getWorldObjects()

                    if wObjs and wObjs:size() > 0 then
                        for i = wObjs:size() - 1, 0, -1 do
                            local wObj = wObjs:get(i)
                            local item = wObj and wObj:getItem()

                            if item and ClutterLimiterShared.IsPlacedWorldObject(wObj) then
                                table.insert(worldItems, { sq = sq, wObj = wObj, item = item })
                            end
                        end
                    end

                    -- Find safe storage containers (exclude floor, appliances, vehicles, bodies, mannequins)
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

    local maxAllowed = ClutterLimiterShared.GetOption("MaxItemsPerSafehouse", ClutterLimiterShared.DefaultMaxItemsPerSafehouse)
    local totalItems = #worldItems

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

                pcall(function()
                    sendAddItemToContainer(targetCont.container, item)
                end)

                ClutterLimiterServer.log(string.format("[AUTO_PACK_ITEM] Moved '%s' (ID: %d) from floor at (%d,%d,%d) into container '%s' in safehouse '%s'", itemType, itemId, sq:getX(), sq:getY(), sq:getZ(), tostring(targetCont.container:getType() or "container"), shTitle), "item")
            else
                ClutterLimiterServer.log(string.format("[AUTO_PACK_ERROR] Failed to add item '%s' to container: %s", itemType, tostring(errAdd)), "admin")
            end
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

--- OnClientCommand processes incoming client commands for the "ServerTweaker" module on the server, handling admin
--- clutter scans, rate-limited placement block logging, and admin safehouse clutter packing requests.
--- @param module string The mod or module identifier of the incoming client command (filtered for "ServerTweaker").
--- @param command string The command name to execute ("ScanClutter", "LogClutterBlock", or "PackSafehouseClutter").
--- @param character IsoPlayer The player character who sent the command, used for permission checks, rate-limiting, and distance validation.
--- @param args table|nil Payload parameters passed from the client (e.g., coordinates, item type, block reason, or safehouse identifier).
function ClutterLimiterServer.OnClientCommand(module, command, character, args)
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
        logger.Debug("ClutterLimiter: OnClientCommand: ScanClutter")

        if not ClutterLimiterShared.IsPlayerAdmin(character) then
            ClutterLimiterServer.log(string.format("Player %s attempted unauthorized ScanClutter", tostring(character:getUsername())), "admin")
            return
        end

        local report = ClutterLimiterServer.ScanAllSafehousesClutter()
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
        logger.Debug("ClutterLimiter: OnClientCommand: LogClutterBlock")

        if not ClutterLimiterShared.GetOption("EnableClutterLimiter", true) then
            return
        end

        if ClutterLimiterShared.IsPlayerAdmin(character) then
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
        if not ClutterLimiterShared.IsPlayerAdmin(character) then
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
            local success, resultData, count = ClutterLimiterServer.PackSafehouseClutter(sh, character)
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

--- init registers the server-side OnClientCommand event listener to handle incoming ClutterLimiter client requests.
function ClutterLimiterServer.init()
    Events.OnClientCommand.Add(ClutterLimiterServer.OnClientCommand)
end

ClutterLimiterServer.init()

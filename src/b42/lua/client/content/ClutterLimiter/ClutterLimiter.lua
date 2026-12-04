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

local safehouseClutterCache = {}
local safehouseClutterCacheCount = 0
local safehouseClutterCacheRefreshEveryTicksCount = 32
local CLUTTER_CACHE_TTL_MS = 500

local DefaultMaxItemsPerTile = 4
local DefaultMaxItemsPerSafehouse = 80

ClutterLimiter = {}

--- Unified sandbox option getter with safe fallbacks
--- @param name string
--- @param defaultVal any
--- @return any
function ClutterLimiter.getOption(name, defaultVal)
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
function ClutterLimiter.isPlayerAdmin(character)
    if not character then return false end
    if not ClutterLimiter.getOption("AdminImmunity", true) then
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
function ClutterLimiter.isPlacedWorldObject(wObj)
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

--- Count 3D placed world inventory objects on a single square (ignores dropped trash)
--- @param sq IsoGridSquare
--- @return number
function ClutterLimiter.countTileClutter(sq)
    if not sq then return 0 end

    local wObjs = sq:getWorldObjects()
    if not wObjs then return 0 end

    local count = 0

    for i = 0, wObjs:size() - 1 do
        local wObj = wObjs:get(i)

        if ClutterLimiter.isPlacedWorldObject(wObj) then
            count = count + 1
        end
    end

    return count
end

--- Count 3D placed world inventory objects across an entire safehouse (ignores dropped trash)
--- Supports optional maxLimit for fast O(limit) early exit during placement checks.
--- @param sh SafeHouse
--- @param maxLimit number|nil
--- @return number
function ClutterLimiter.countSafehouseClutter(sh, maxLimit)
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

                            if ClutterLimiter.isPlacedWorldObject(wObj) then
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

--- Check whether a square is inside an active protected zone (Safehouse or LD_CustomLocations public zone)
--- @param sq IsoGridSquare
--- @return boolean
function ClutterLimiter.isProtectedZone(sq)
    if not sq then return false end

    -- Official character or faction safehouse
    if SafeHouse and SafeHouse.getSafeHouse and SafeHouse.getSafeHouse(sq) ~= nil then
        return true
    end

    -- 2. LD_CustomLocations public zone / server hub / market (standalone or integrated into Last Day)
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

function ClutterLimiter.getSafehouseClutterCached(sh, maxPerSh, allowCache)
    if not allowCache or (isServer and isServer()) then
        logger.Debug("ClutterLimiter: getSafehouseClutterCached: not allowCache or isServer", {allowCache = allowCache, isServer = isServer()})

        return ClutterLimiter.countSafehouseClutter(sh, maxPerSh)
    end

    local now = openutils.Now()
    local shKey = tostring((sh.getId and sh:getId()) or (tostring(sh:getX()) .. "," .. tostring(sh:getY())))
    local entry = safehouseClutterCache[shKey]

    if entry and now > 0 and (now - entry.ts) < CLUTTER_CACHE_TTL_MS then
        return entry.count
    end

    local count = ClutterLimiter.countSafehouseClutter(sh, maxPerSh)
    if safehouseClutterCacheCount >= safehouseClutterCacheRefreshEveryTicksCount then
        safehouseClutterCache = {}
        safehouseClutterCacheCount = 0
    end

    if not safehouseClutterCache[shKey] then
        safehouseClutterCacheCount = safehouseClutterCacheCount + 1
    end

    safehouseClutterCache[shKey] = { count = count, ts = now }

    return count
end

--- Validate whether an item can be placed on a square
--- @param character IsoPlayer|IsoGameCharacter
--- @param sq IsoGridSquare
--- @param allowCache boolean|nil
--- @return boolean canPlace
--- @return string|nil reason
function ClutterLimiter.canPlaceItem(character, sq, allowCache)
    if not ClutterLimiter.getOption("EnableClutterLimiter", true) then
        return true, nil
    end

    -- Absolute admin immunity
    if ClutterLimiter.isPlayerAdmin(character) then
        return true, nil
    end

    if not sq then return true, nil end

    -- Scope check: if ClutterLimitProtectedZonesOnly is enabled (default = true),
    -- limits apply ONLY inside Safehouses and LD_CustomLocations public zones.
    -- In the open world, placement is unrestricted.
    if ClutterLimiter.getOption("ClutterLimitProtectedZonesOnly", true) then
        if not ClutterLimiter.isProtectedZone(sq) then
            return true, nil
        end
    end

    -- 1. Check tile density limit (default 4 items)
    local maxPerTile = ClutterLimiter.getOption("MaxItemsPerTile", DefaultMaxItemsPerTile)
    local tileCount = ClutterLimiter.countTileClutter(sq)

    if tileCount >= maxPerTile then
        return false, "TileLimit"
    end

    -- 2. Check safehouse clutter limit (default 80 items)
    if SafeHouse and SafeHouse.getSafeHouse then
        local sh = SafeHouse.getSafeHouse(sq)

        if sh then
            local maxPerSh = ClutterLimiter.getOption("MaxItemsPerSafehouse", DefaultMaxItemsPerSafehouse)
            local shCount = ClutterLimiter.getSafehouseClutterCached(sh, maxPerSh, allowCache)

            if shCount >= maxPerSh then
                return false, "SafehouseLimit"
            end
        end
    end

    return true, nil
end

--- Centralized high-contrast floating text helper adhering strictly to Section 54 & Section 190 of project-zomboid-modding
--- 1. Primary: IsoGameCharacter.setHaloNote with integer RGB (0..255) and float duration (120.0 = ~2s)
--- 2. Secondary fallback: HaloTextHelper with 3 arguments (character, text, "[br/]")
--- 3. Explicit BBCode neon coloring [col=75,255,75] / [col=255,80,80] guarantees visibility on any biome, night, and prevents admin role dark-blue inheritance
--- @param character IsoPlayer|IsoGameCharacter
--- @param text string
--- @param isGood boolean
function ClutterLimiter.addHaloText(character, text, isGood)
    logger.Debug("ClutterLimiter: addHaloText")

    if not character or not text or text == "" then return end

    local colTag = isGood and "[col=75,255,75]" or "[col=255,80,80]"
    local coloredText = colTag .. text .. "[/]"
    local r = isGood and 75 or 255
    local g = isGood and 255 or 80
    local b = isGood and 75 or 80

    -- 1. Primary method: native IsoGameCharacter.setHaloNote (int RGB 0..255, float dispTime)
    if character.setHaloNote then
        local ok = pcall(function()
            character:setHaloNote(coloredText, r, g, b, 120.0)
        end)
        if ok then return end
    end

    -- 2. Secondary fallback: HaloTextHelper with 3 arguments (character, text, separator)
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

-- Client callback invoked by shared ISDropWorldItemAction:isValid() when placement is blocked
function ClutterLimiter.onClientClutterBlocked(action, chr, reason)
    logger.Debug("ClutterLimiter: onClientClutterBlocked")

    if not action or action._ldClutterLogged then return end
    action._ldClutterLogged = true

    if chr then
        local textKey = (reason == "TileLimit") and "IGUI_ClutterLimiter_ClutterLimit_Tile" or "IGUI_ClutterLimiter_ClutterLimit_Safehouse"
        ClutterLimiter.addHaloText(chr, getText(textKey), false)
    end

    if isClient() and chr and action.sq then
        sendClientCommand(chr, "ServerTweaker", "LogClutterBlock", {
            reason = reason or "Unknown",
            item = action.item and action.item:getFullType() or "Unknown",
            x = action.sq:getX(),
            y = action.sq:getY(),
            z = action.sq:getZ()
        })
    end
end

function ClutterLimiter.OnGameStart()
    logger.Debug("ClutterLimiter: initClientHooks")

    if pcall and require then
        logger.Debug("ClutterLimiter: initClientHooks: pcall and require")

        if not ISPlace3DItemCursor then pcall(require, "BuildingObjects/ISPlace3DItemCursor") end
        if not ISDropWorldItemAction then pcall(require, "TimedActions/ISDropWorldItemAction") end
        if not ISChat then pcall(require, "Chat/ISChat") end
    end

    -- Hook 3D Cursor validation to turn cursor red when limits are exceeded (uses 500ms safehouse cache)
    if ISPlace3DItemCursor then
        logger.Debug("ClutterLimiter: initClientHooks: ISPlace3DItemCursor")

        local orig_isValid = ISPlace3DItemCursor.isValid

        function ISPlace3DItemCursor:isValid(square)
            local valid = true

            if orig_isValid then
                valid = orig_isValid(self, square)
            end

            if not valid then
                return false
            end

            if not square then
                return false
            end

            local character = self.chr or self.character or (self.player and getSpecificPlayer(self.player)) or getPlayer()

            local canPlace = ClutterLimiter.canPlaceItem(character, square, true)
            if not canPlace then
                return false
            end

            return true
        end
    end

    -- Block place item when limit reached
    if ISDropWorldItemAction then
        logger.Debug("ClutterLimiter: initClientHooks: ISDropWorldItemAction:isValid")

        local orig_action_isValid = ISDropWorldItemAction.isValid

        function ISDropWorldItemAction:isValid()
            local valid = true
            if orig_action_isValid then
                valid = orig_action_isValid(self)
            end

            if not valid then
                return false
            end

            if self.isPlaceItem and self.sq then
                local onServer = isServer and isServer()
                local chr = self.character or self.chr or ((not onServer) and getPlayer and getPlayer()) or nil
                local canPlace, reason = ClutterLimiter.canPlaceItem(chr, self.sq, not onServer)
                if not canPlace then
                    if (not onServer) and ClutterLimiter.onClientClutterBlocked then
                        ClutterLimiter.onClientClutterBlocked(self, chr, reason)
                    end

                    return false
                end
            end

            return true
        end
    end
end

-- Chat command support: /clutter scan and /clutter pack
function ClutterLimiter.AddChatCommands()
    if not ISChat then
        return
    end

    logger.Debug("ClutterLimiter: initClientHooks: ISChat:onCommandEntered")

    local orig_onCommandEntered = ISChat.onCommandEntered

    function ISChat:onCommandEntered()
        local chat = (self and self.textEntry and self) or ISChat.instance
        local textEntry = (chat and chat.textEntry) or (self and self.getText and self)
        local text = textEntry and textEntry.getText and textEntry:getText()

        logger.Debug("ClutterLimiter: ISChat:onCommandEntered: text = '" .. text .. "'")

        if text and luautils.stringStarts(text, "/clutter") then
            local character = getPlayer()

            logger.Debug("ClutterLimiter: ISChat:onCommandEntered: is clutter")

            if ClutterLimiter.isPlayerAdmin(character) then
                logger.Debug("ClutterLimiter: ISChat:onCommandEntered: is admin")

                local trimmed = string.trim(text)

                if trimmed == "/clutter scan" then
                    logger.Debug("ClutterLimiter: ISChat:onCommandEntered: is clutter scan")

                    sendClientCommand(character, "ServerTweaker", "ScanClutter", {})

                    if chat and chat.unfocus then
                        chat:unfocus()
                    elseif self and self.unfocus then
                        self:unfocus()
                    end

                    if textEntry and textEntry.setText then
                        textEntry:setText("")
                    end
                elseif trimmed == "/clutter pack" then
                    local sq = character and character.getCurrentSquare and character:getCurrentSquare()
                    local sh = sq and SafeHouse and SafeHouse.getSafeHouse and SafeHouse.getSafeHouse(sq)

                    if sh then
                        sendClientCommand(character, "ServerTweaker", "PackSafehouseClutter", {
                            shId = sh:getId(),
                            x = sh:getX(),
                            y = sh:getY()
                        })
                    elseif character then
                        ClutterLimiter.addHaloText(character, getText("IGUI_ClutterLimiter_NoSafehouse"), false)
                    end

                    if chat and chat.unfocus then
                        chat:unfocus()
                    elseif self and self.unfocus then
                        self:unfocus()
                    end

                    if textEntry and textEntry.setText then
                        textEntry:setText("")
                    end
                end
            end
        end

        if orig_onCommandEntered then
            return orig_onCommandEntered(self or chat)
        end
    end
end

--- onFillWorldObjectContextMenu adds ClutterLimiter admin options to context menu
function ClutterLimiter.onFillWorldObjectContextMenu(playerNum, context, worldobjects, test)
    if test then return end
    local playerObj = getSpecificPlayer(playerNum)
    if not ClutterLimiter.isPlayerAdmin(playerObj) then
        return
    end

    local square = nil
    for _, v in ipairs(worldobjects) do
        if v.getSquare and v:getSquare() then
            square = v:getSquare()
            break
        end
    end
    if not square then return end

    local currentSH = SafeHouse and SafeHouse.getSafeHouse and SafeHouse.getSafeHouse(square)

    local ldOption = context:addOption(getText("ContextMenu_ClutterLimiter_AdminTitle"), nil, nil)
    local subMenu = ISContextMenu:getNew(context)
    context:addSubMenu(ldOption, subMenu)

    -- Option 1: Scan safehouses clutter
    subMenu:addOption(getText("ContextMenu_ClutterLimiter_ScanClutter"), playerObj, function()
        sendClientCommand(playerObj, "ServerTweaker", "ScanClutter", {})
    end)

    -- Option 2: Pack safehouse clutter (if inside a safehouse)
    if currentSH then
        local shTitle = currentSH:getTitle() or currentSH:getOwner() or "Safehouse"
        subMenu:addOption(getText("ContextMenu_ClutterLimiter_PackClutterHere", tostring(shTitle)), playerObj, function()
            sendClientCommand(playerObj, "ServerTweaker", "PackSafehouseClutter", {
                shId = currentSH:getId(),
                x = currentSH:getX(),
                y = currentSH:getY()
            })
        end)
    end
end

-- Server command feedback listener on client
function ClutterLimiter.onServerCommand(module, command, args)
    if module ~= "ServerTweaker" then return end

    local character = getPlayer()

    if command == "ClutterScanReport" then
        if character and args and args.safehouses then
            local header = getTextOrNull("IGUI_ClutterLimiter_Scan_Header")
            if header and header ~= "" then
                openutils.PrintToChat(header)
            end

            if #args.safehouses == 0 then
                openutils.PrintToChat(getText("IGUI_ClutterLimiter_Scan_Empty"))
            else
                for idx, entry in ipairs(args.safehouses) do
                    local line = getText("IGUI_ClutterLimiter_Scan_Entry",
                            tostring(idx),
                            tostring(entry.title or "Safehouse"),
                            tostring(entry.owner or "Unknown"),
                            tostring(entry.count or 0),
                            tostring(entry.x or 0),
                            tostring(entry.y or 0)
                    )
                    openutils.PrintToChat(line)
                end
            end

            local footer = getTextOrNull("IGUI_ClutterLimiter_Scan_Footer")
            if footer and footer ~= "" then
                openutils.PrintToChat(footer)
            end
        end
    elseif command == "PackClutterFeedback" then
        if character and args then
            local haloText = ""
            local chatText = ""

            if args.status == "none" then
                local shTitle = tostring(args.shTitle or "Safehouse")
                local totalItems = tostring(args.totalItems or 0)
                local maxAllowed = tostring(args.maxAllowed or 0)
                chatText = getText("IGUI_ClutterLimiter_Packed_None", shTitle, totalItems, maxAllowed)
                haloText = getText("IGUI_ClutterLimiter_Halo_Packed_None", totalItems, maxAllowed)
            elseif args.status == "no_containers" then
                local shTitle = tostring(args.shTitle or "Safehouse")
                chatText = getText("IGUI_ClutterLimiter_Packed_NoContainers", shTitle)
                haloText = getText("IGUI_ClutterLimiter_Halo_NoContainers")
            elseif args.status == "success" then
                local shTitle = tostring(args.shTitle or "Safehouse")
                local packedCount = tostring(args.packedCount or 0)
                local containerCount = tostring(args.containerCount or 0)
                local remaining = tostring(args.remainingOnFloor or 0)
                chatText = getText("IGUI_ClutterLimiter_Packed_Success", shTitle, packedCount, containerCount, remaining)
                haloText = getText("IGUI_ClutterLimiter_Halo_Packed_Success", packedCount)
            elseif args.status == "no_safehouse" then
                chatText = getText("IGUI_ClutterLimiter_NoSafehouse")
                haloText = getText("IGUI_ClutterLimiter_Halo_NoSafehouse")
            else
                chatText = tostring(args.message or "")
                haloText = chatText
            end

            if haloText ~= "" then
                if args.success then
                    ClutterLimiter.addHaloText(character, haloText, true)
                else
                    ClutterLimiter.addHaloText(character, haloText, false)
                end
            end

            if chatText ~= "" then
                openutils.PrintToChat(chatText)
            end
        end
    end
end

function ClutterLimiter.init()
    if not ClutterLimiter._clientEventsHooked then
        ClutterLimiter._clientEventsHooked = true

        if Events and Events.OnFillWorldObjectContextMenu then
            Events.OnFillWorldObjectContextMenu.Add(ClutterLimiter.onFillWorldObjectContextMenu)
        end

        if Events and Events.OnServerCommand then
            Events.OnServerCommand.Add(ClutterLimiter.onServerCommand)
        end

        ClutterLimiter.AddChatCommands()
        Events.OnGameStart.Add(ClutterLimiter.OnGameStart)
    end
end

ClutterLimiter.init()

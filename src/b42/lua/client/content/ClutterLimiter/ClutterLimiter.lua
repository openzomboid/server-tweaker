--
-- Copyright (c) 2026 outdead and Kilenhad.
-- Use of this source code is governed by the MIT license
-- that can be found in the LICENSE file.
--

local logger = ConsoleLogger.new()

local safehouseClutterCache = {}
local safehouseClutterCacheCount = 0
local safehouseClutterCacheLimit = 32

local CLUTTER_CACHE_TTL_MS = 500

ClutterLimiter = {}

--- CountTileClutter counts 3D placed world inventory objects on a single square (ignores dropped trash)
--- @param sq IsoGridSquare
--- @return number
function ClutterLimiter.CountTileClutter(sq)
    if not sq then return 0 end

    local wObjs = sq:getWorldObjects()
    if not wObjs then return 0 end

    local count = 0

    for i = 0, wObjs:size() - 1 do
        local wObj = wObjs:get(i)

        if ClutterLimiterShared.IsPlacedWorldObject(wObj) then
            count = count + 1
        end
    end

    return count
end

--- GetSafehouseClutterCached retrieves the number of 3D world items in a safehouse, utilizing a time-bounded client-side cache
--- when permitted or calculating directly via ClutterLimiterShared.CountSafehouseClutter.
--- @param sh SafeHouse The safehouse instance whose clutter items are being counted.
--- @param maxPerSh number The maximum allowed item limit for the safehouse, used as an early-exit threshold during counting.
--- @param allowCache boolean|nil Whether reading from and updating the local safehouse clutter cache is allowed (bypassed on the server).
--- @return number count The current count of 3D placed world items in the safehouse.
function ClutterLimiter.GetSafehouseClutterCached(sh, maxPerSh, allowCache)
    if not allowCache or (isServer and isServer()) then
        return ClutterLimiterShared.CountSafehouseClutter(sh, maxPerSh)
    end

    local now = openutils.Now()
    local shKey = tostring((sh.getId and sh:getId()) or (tostring(sh:getX()) .. "," .. tostring(sh:getY())))
    local entry = safehouseClutterCache[shKey]

    if entry and now > 0 and (now - entry.ts) < CLUTTER_CACHE_TTL_MS then
        return entry.count
    end

    local count = ClutterLimiterShared.CountSafehouseClutter(sh, maxPerSh)
    if safehouseClutterCacheCount >= safehouseClutterCacheLimit then
        safehouseClutterCache = {}
        safehouseClutterCacheCount = 0
    end

    if not safehouseClutterCache[shKey] then
        safehouseClutterCacheCount = safehouseClutterCacheCount + 1
    end

    safehouseClutterCache[shKey] = { count = count, ts = now }

    return count
end

--- CanPlaceItem checks whether a character is allowed to place a 3D world item on the target grid square based on admin
--- immunity, protected zone settings, tile density limits, and safehouse item limits.
--- @param character IsoPlayer|IsoGameCharacter
--- @param sq IsoGridSquare
--- @param allowCache boolean|nil
--- @return boolean canPlace
--- @return string|nil reason
function ClutterLimiter.CanPlaceItem(character, sq, allowCache)
    if not ClutterLimiterShared.GetOption("EnableClutterLimiter", true) then
        return true, nil
    end

    -- Absolute admin immunity
    if ClutterLimiterShared.IsPlayerAdmin(character) then
        return true, nil
    end

    if not sq then return true, nil end

    -- Scope check: if ClutterLimiterProtectedZonesOnly is enabled (default = true),
    -- limits apply ONLY inside Safehouses and LD_CustomLocations public zones.
    -- In the open world, placement is unrestricted.
    if ClutterLimiterShared.GetOption("ClutterLimiterProtectedZonesOnly", true) then
        if not openutils.IsProtectedZone(sq) then
            return true, nil
        end
    end

    -- Check tile density limit (default 4 items)
    local maxPerTile = ClutterLimiterShared.GetOption("ClutterLimiterMaxItemsPerTile", ClutterLimiterShared.DefaultClutterLimiterMaxItemsPerTile)
    local tileCount = ClutterLimiter.CountTileClutter(sq)

    if tileCount >= maxPerTile then
        return false, "TileLimit"
    end

    -- Check safehouse clutter limit (default 80 items)
    if SafeHouse and SafeHouse.getSafeHouse then
        local sh = SafeHouse.getSafeHouse(sq)

        if sh then
            local maxPerSh = ClutterLimiterShared.GetOption("ClutterLimiterMaxItemsPerSafehouse", ClutterLimiterShared.DefaultClutterLimiterMaxItemsPerSafehouse)
            local shCount = ClutterLimiter.GetSafehouseClutterCached(sh, maxPerSh, allowCache)

            logger.Debug("ClutterLimiter: CanPlaceItem: ClutterLimiterMaxItemsPerSafehouse = " .. tostring(maxPerSh))

            if shCount >= maxPerSh then
                return false, "SafehouseLimit"
            end
        end
    end

    return true, nil
end

--- OnClientClutterBlocked handles client-side UI feedback and server logging when placing a world item is blocked due to clutter limits.
--- @param action ISDropWorldItemAction The drop world item action instance that was blocked (contains target square `sq`, `item`, and deduplication flag `_ldClutterLogged`).
--- @param character IsoPlayer The player character attempting to drop or place the item.
--- @param reason string The block reason identifier (e.g., `"TileLimit"` or `"SafehouseLimit"`), used to select the localized halo text and log entry.
function ClutterLimiter.OnClientClutterBlocked(action, character, reason)
    if not action or action._ldClutterLogged then return end
    action._ldClutterLogged = true

    if character then
        local textKey = (reason == "TileLimit") and "IGUI_ClutterLimiter_ClutterLimit_Tile" or "IGUI_ClutterLimiter_ClutterLimit_Safehouse"
        openutils.AddHaloText(character, getText(textKey), false)
    end

    if isClient() and character and action.sq then
        sendClientCommand(character, "ServerTweaker", "LogClutterBlock", {
            reason = reason or "Unknown",
            item = action.item and action.item:getFullType() or "Unknown",
            x = action.sq:getX(),
            y = action.sq:getY(),
            z = action.sq:getZ()
        })
    end
end

--- OnGameStart initializes client and shared hooks on game start by wrapping ISPlace3DItemCursor:isValid and
--- ISDropWorldItemAction:isValid to enforce clutter limits and trigger client feedback when item placement is blocked.
function ClutterLimiter.OnGameStart()
    logger.Debug("ClutterLimiter: initClientHooks")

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

            local canPlace = ClutterLimiter.CanPlaceItem(character, square, true)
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
                local character = self.character or self.chr or getPlayer()

                local canPlace, reason = ClutterLimiter.CanPlaceItem(character, self.sq, true)
                if not canPlace then
                    ClutterLimiter.OnClientClutterBlocked(self, character, reason)
                    return false
                end
            end

            return true
        end
    end
end

--- AddChatCommands wraps ISChat:onCommandEntered to intercept and handle admin
--- `/clutter scan` and `/clutter pack` chat commands, forwarding requests to the
--- server and clearing the chat input.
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

            if ClutterLimiterShared.IsPlayerAdmin(character) then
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
                        openutils.AddHaloText(character, getText("IGUI_ClutterLimiter_NoSafehouse"), false)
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

--- OnFillWorldObjectContextMenu adds ClutterLimiter admin options to context menu.
function ClutterLimiter.OnFillWorldObjectContextMenu(playerNum, context, worldobjects, test)
    if test then return end
    local playerObj = getSpecificPlayer(playerNum)
    if not ClutterLimiterShared.IsPlayerAdmin(playerObj) then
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

--- OnServerCommand handles incoming server commands for the "ServerTweaker" module to display clutter
--- scan reports and safehouse packing feedback in chat and floating halo text.
--- @param module string The mod or module identifier of the incoming server command (filtered for "ServerTweaker").
--- @param command string The command name to process ("ClutterScanReport" or "PackClutterFeedback").
--- @param args table|nil Payload data sent from the server containing scan entries or packing status details.
function ClutterLimiter.OnServerCommand(module, command, args)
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
                    openutils.AddHaloText(character, haloText, true)
                else
                    openutils.AddHaloText(character, haloText, false)
                end
            end

            if chatText ~= "" then
                openutils.PrintToChat(chatText)
            end
        end
    end
end

--- init registers client-side event listeners, initializes chat commands, and hooks game start logic once per session.
function ClutterLimiter.init()
    if ClutterLimiter._clientEventsHooked then
        return
    end

    ClutterLimiter._clientEventsHooked = true

    Events.OnFillWorldObjectContextMenu.Add(ClutterLimiter.OnFillWorldObjectContextMenu)
    Events.OnServerCommand.Add(ClutterLimiter.OnServerCommand)
    Events.OnGameStart.Add(ClutterLimiter.OnGameStart)

    ClutterLimiter.AddChatCommands()
end

ClutterLimiter.init()

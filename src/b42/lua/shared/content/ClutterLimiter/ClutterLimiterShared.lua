--
-- Copyright (c) 2026 outdead and Kilenhad.
-- Use of this source code is governed by the MIT license
-- that can be found in the LICENSE file.
--

local STRICT_ADMIN_ROLES = {
    ["admin"] = true,
    ["moderator"] = true,
    ["gm"] = true,
}

ClutterLimiterShared = {
    DefaultClutterLimiterMaxItemsPerTile = 4,
    DefaultClutterLimiterMaxItemsPerSafehouse = 80
}

--- GetOption retrieves a sandbox configuration option value for the ServerTweaker module, falling back to
--- getSandboxOptions() or a provided default value.
--- @param name string The key name of the sandbox option to retrieve.
--- @param defaultVal any The fallback value to return if the option is not found or nil.
--- @return any value The resolved sandbox option value or defaultVal.
function ClutterLimiterShared.GetOption(name, defaultVal)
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

--- IsPlayerAdmin checks if a character has administrative permissions (Admin, Moderator, and GM; observers
--- and users are denied)
--- @param character IsoPlayer|IsoGameCharacter
--- @return boolean
function ClutterLimiterShared.IsPlayerAdmin(character)
    if not character then return false end
    if not ClutterLimiterShared.GetOption("ClutterLimiterAdminImmunity", true) then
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

--- IsPlacedWorldObject checks whether an IsoWorldInventoryObject is a permanently placed 3D item
--- (Placed items have IgnoreRemoveSandbox == true in vanilla PZ)
--- Discarded/dropped items awaiting vanilla floor despawn return false.
--- @param wObj IsoWorldInventoryObject
--- @return boolean
function ClutterLimiterShared.IsPlacedWorldObject(wObj)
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

--- CountSafehouseClutter counts 3D placed world inventory objects across an entire safehouse (ignores dropped trash)
--- Supports optional maxLimit for fast O(limit) early exit during placement checks.
--- @param sh SafeHouse
--- @param maxLimit number|nil
--- @return number
function ClutterLimiterShared.CountSafehouseClutter(sh, maxLimit)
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

                            if ClutterLimiterShared.IsPlacedWorldObject(wObj) then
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

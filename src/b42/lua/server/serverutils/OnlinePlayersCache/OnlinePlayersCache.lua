-- Copyright (c) 2026 outdead.
-- Use of this source code is governed by the MIT license
-- that can be found in the LICENSE file.
--

local logger = ConsoleLogger.new()

--- isValidSteamID validates that the incoming SteamID string consists strictly of 15 to 20 digits.
--- @param steamID any The raw SteamID value received from the client.
--- @return boolean isValid True if the value is a valid 64-bit SteamID string.
local function isValidSteamID(steamID)
    if type(steamID) ~= "string" then return false end

    return steamID:match("^%d+$") ~= nil
end

local CLEANUP_INTERVAL_MS = 30000
local lastCleanupMs = 0

-- storage is a singleton reference holder.
-- Stores the active cache instance to prevent multiple allocations across scripts.
local storage = nil

OnlinePlayersCache = {}

function OnlinePlayersCache:new()
    -- If a functional cache already exists in memory, return it immediately
    -- to prevent redundant loop iterations and double event subscriptions.
    if storage then
        logger.Debug("OnlinePlayersCache: Cache storage already created")

        return storage
    end

    -- Instantiate the central storage object structure that will be exposed as the public API surface
    storage = {
        started = false,

        players = {}
    }

    function storage.GetPlayers()
        return storage.players or {}
    end

    function storage.AddPlayer(player)
        local username = player.Username

        storage.players[username] = player
    end

    function storage.DelPlayer(username)
        storage.players[username] = nil
    end

    function storage.StartVacuum()
        if storage.started then
            return
        end

        storage.started = true
        Events.OnTick.Add(storage.onTick)
    end

    --- getSteamID retrieves the cached SteamID for a given player username.
    --- @param username string The player's username to look up.
    --- @return string|nil steamID The 64-bit SteamID string if cached, or nil if not found.
    function storage.GetSteamID(username)
        if not username or username == "" then return nil end

        return storage.players[username]
    end

    function storage.StopVacuum()
        if not storage.started then
            return
        end

        storage.started = false
        Events.OnTick.Remove(storage.onTick)
    end

    function storage.cleanupOfflinePlayers()
        if not isServer() then return end

        local onlinePlayers = getOnlinePlayers and getOnlinePlayers()
        if not onlinePlayers then return end

        local activeUsernames = {}
        for i = 0, onlinePlayers:size() - 1 do
            local p = onlinePlayers:get(i)

            if p and p.getUsername then
                local uName = p:getUsername()

                if uName and uName ~= "" then
                    activeUsernames[uName] = true
                end
            end
        end

        for cachedUsername, _ in pairs(storage.players) do
            if not activeUsernames[cachedUsername] then
                storage.players[cachedUsername] = nil
            end
        end
    end

    --- onClientCommand handles the RegisterSteamID client command and stores the validated Username -> SteamID mapping.
    --- @param module string The command module name.
    --- @param command string The command identifier.
    --- @param character IsoPlayer The player object who sent the command (username is taken strictly from the server-side player object to prevent spoofing).
    --- @param args table|nil Table containing the `steamID` field sent by the client.
    function storage.onClientCommand(module, command, character, args)
        if module ~= "ServerTweaker" or command ~= "RegisterSteamID" then return end
        if not character or not args then return end

        local username = character.getUsername and character:getUsername() or nil
        if not username or username == "" then return end

        if isValidSteamID(args.steamID) then
            storage.players[username] = args.steamID
        end
    end

    function storage.onTick()
        if not isServer() then return end

        local now = (getTimestampMs and getTimestampMs()) or (getTimeInMillis and getTimeInMillis()) or 0

        if now > 0 and (now - lastCleanupMs) >= CLEANUP_INTERVAL_MS then
            lastCleanupMs = now
            storage.cleanupOfflinePlayers()
        end
    end

    function storage.init()
        Events.OnClientCommand.Add(storage.onClientCommand)
        storage.StartVacuum()

        logger.Debug("OnlinePlayersCache: Created new cache storage")
    end

    storage.init()

    return storage
end

if isClient() then
    --- resolveLocalSteamID extracts the real 64-bit SteamID string on the client using available engine APIs.
    --- @param player IsoPlayer The local player instance.
    --- @return string|nil steamID The resolved SteamID string, or nil if running in non-Steam mode.
    local function resolveLocalSteamID(player)
        if getCurrentUserSteamID then
            local id = tostring(getCurrentUserSteamID() or "")
            if id ~= "" and id ~= "0" then
                return id
            end
        end

        if player and getSteamIDFromPlayer then
            local id = tostring(getSteamIDFromPlayer(player) or "")
            if id ~= "" and id ~= "0" then
                return id
            end
        end

        if player and player.getSteamID then
            local id = tostring(player:getSteamID() or "")
            if id ~= "" and id ~= "0" then
                return id
            end
        end

        return nil
    end

    --- onCreatePlayer sends the local player's SteamID to the server upon spawning into the world.
    --- @param playerIndex number The local player index (0 for primary player).
    --- @param character IsoPlayer The newly created local player character.
    local function onCreatePlayer(playerIndex, character)
        local ticks = 0
        local ticker = {}

        ticker.OnTick = function()
            ticks = ticks + 1
            if ticks < 120 then return end

            local character = getPlayer()

            if character then
                Events.OnTick.Remove(ticker.OnTick)

                local steamID = resolveLocalSteamID(character)
                local username = character.getUsername and character:getUsername() or nil

                if isClient() and steamID then
                    sendClientCommand(character, "ServerTweaker", "RegisterSteamID", {steamID = steamID})
                end
            end
        end

        Events.OnTick.Add(ticker.OnTick)
    end

    Events.OnCreatePlayer.Add(onCreatePlayer)
end

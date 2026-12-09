-- Copyright (c) 2026 outdead.
-- Use of this source code is governed by the MIT license
-- that can be found in the LICENSE file.
--

local logger = ConsoleLogger.new()

if isServer() then
    local STEAM_ID_MIN_LEN = 15
    local STEAM_ID_MAX_LEN = 20

    local CLEANUP_INTERVAL_MS = 30000

    --- isValidSteamID validates that the provided value is a numeric string whose length falls within valid 64-bit SteamID bounds.
    --- @param steamID any The raw SteamID value received from a client or external caller.
    --- @return boolean isValid True if steamID is a valid numeric string between 15 and 20 characters, false otherwise.
    local function isValidSteamID(steamID)
        if type(steamID) ~= "string" then return false end
        local len = #steamID
        if len < STEAM_ID_MIN_LEN or len > STEAM_ID_MAX_LEN then return false end

        return steamID:match("^%d+$") ~= nil
    end

    local lastCleanupMs = 0
    local storage = nil

    OnlinePlayersCache = OnlinePlayersCache or {}

    --- new creates or returns the singleton OnlinePlayersCache storage instance used to manage Username-to-SteamID mappings on the server.
    --- @return table storage The singleton cache storage instance exposing public API methods.
    function OnlinePlayersCache:new()
        if storage then
            logger.Debug("OnlinePlayersCache: Cache storage already created")
            return storage
        end

        storage = {
            started = false,
            players = {}
        }

        --- GetPlayers returns a shallow copy of the currently cached Username-to-SteamID map to prevent external mutation.
        --- @return table<string, string> copy A shallow copy of the cached player entries.
        function storage.GetPlayers()
            local copy = {}
            for k, v in pairs(storage.players) do
                copy[k] = v
            end
            return copy
        end

        --- addPlayer validates and stores a Username-to-SteamID mapping in the cache.
        --- @param character IsoPlayer.
        --- @param steamID string The player's 64-bit SteamID string to associate with the username.
        --- @return boolean added True if the username and SteamID were valid and stored, false otherwise.
        local function addPlayer(character, steamID)
            if not character then return false end
            if not isValidSteamID(steamID) then return false end

            local username = character.getUsername and character:getUsername() or nil
            if not username or username == "" then return false end

            local serverDouble = character.getSteamID and character:getSteamID()

            logger.Debug("OnlinePlayersCache: addPlayer", { username = username, steamID = steamID, serverDouble = serverDouble })

            if not serverDouble or serverDouble <= 0 or tonumber(steamID) == serverDouble then
                storage.players[username] = steamID
                return true
            end

            return false
        end

        --- delPlayer removes a player's cached SteamID entry by username.
        --- @param username string|nil The username key to remove from the cache.
        local function delPlayer(username)
            if username then
                storage.players[username] = nil
            end
        end

        --- GetSteamID retrieves the cached SteamID for a given player username.
        --- @param username string|nil The player's username to look up.
        --- @return string|nil steamID The 64-bit SteamID string if found in the cache, or nil otherwise.
        function storage.GetSteamID(username)
            if not username or username == "" then return nil end
            return storage.players[username]
        end

        --- StartVacuum starts the periodic background cleanup task that purges disconnected players from the cache.
        function storage.StartVacuum()
            if storage.started then return end
            storage.started = true
            Events.EveryOneMinute.Add(storage.onPeriodicCleanup)
        end

        --- StopVacuum stops the periodic background cleanup task by unsubscribing from EveryOneMinute.
        function storage.StopVacuum()
            if not storage.started then return end
            storage.started = false
            Events.EveryOneMinute.Remove(storage.onPeriodicCleanup)
        end

        --- cleanupOfflinePlayers cross-checks cached usernames against currently connected players and removes entries for players who have disconnected.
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

        --- onClientCommand handles incoming RegisterSteamID client commands, stores the validated SteamID, and replies with an AckSteamID confirmation.
        --- @param module string The command module identifier (filtered for "ServerTweaker").
        --- @param command string The command name (filtered for "RegisterSteamID").
        --- @param character IsoPlayer The server-side player instance that sent the command.
        --- @param args table|nil Payload table containing the `steamID` string sent by the client.
        function storage.onClientCommand(module, command, character, args)
            if not character or not args then return end

            if module ~= "ServerTweaker" or command ~= "RegisterSteamID" then return end

            if addPlayer(character, args.steamID) and isServer() then
                sendServerCommand(character, "ServerTweaker", "AckSteamID", {})
            end
        end

        --- onPeriodicCleanup throttles and triggers cleanupOfflinePlayers based on CLEANUP_INTERVAL_MS.
        function storage.onPeriodicCleanup()
            if not isServer() then return end

            local now = openutils.Now()
            if now == 0 or (now - lastCleanupMs) >= CLEANUP_INTERVAL_MS then
                lastCleanupMs = now
                storage.cleanupOfflinePlayers()
            end
        end

        --- init subscribes the cache to OnClientCommand and starts the background offline-player cleanup routine.
        function storage.init()
            Events.OnClientCommand.Add(storage.onClientCommand)
            storage.StartVacuum()

            logger.Debug("OnlinePlayersCache: Created new cache storage")
        end

        storage.init()

        return storage
    end

    OnlinePlayersCache:new()
end

if isClient() then
    local CLIENT_RETRY_INTERVAL_MS = 2000
    local CLIENT_MAX_RETRIES = 10

    local confirmedPlayers = {}

    --- onServerCommand listens for AckSteamID responses from the server to mark the local player's SteamID registration as confirmed.
    --- @param module string The command module identifier (filtered for "ServerTweaker").
    --- @param command string The command name (filtered for "AckSteamID").
    --- @param args table|nil Optional payload table sent by the server.
    local function onServerCommand(module, command, args)
        if module == "ServerTweaker" and command == "AckSteamID" then
            local player = getPlayer()
            local username = player and player.getUsername and player:getUsername()
            if username then
                confirmedPlayers[username] = true
            end
        end
    end

    --- onCreatePlayer periodically transmits the local player's SteamID to the server upon spawn until acknowledged or retry limit is reached.
    --- @param playerIndex number The local player slot index (0 for primary player).
    --- @param character IsoPlayer The newly created local player character.
    local function onCreatePlayer(playerIndex, character)
        local attempts = 0
        local lastSendMs = 0
        local ticker = {}

        local initialName = character and character.getUsername and character:getUsername()
        if initialName then
            confirmedPlayers[initialName] = nil
        end

        ticker.OnTick = function()
            local player = getSpecificPlayer and getSpecificPlayer(playerIndex) or getPlayer()
            if not player then return end

            local username = player.getUsername and player:getUsername() or nil
            if (username and confirmedPlayers[username]) or attempts >= CLIENT_MAX_RETRIES then
                Events.OnTick.Remove(ticker.OnTick)
                return
            end

            local now = openutils.Now()
            if now > 0 and (now - lastSendMs) < CLIENT_RETRY_INTERVAL_MS then
                return
            end

            lastSendMs = now
            attempts = attempts + 1

            local steamID = getCurrentUserSteamID()
            if isClient() and steamID then
                sendClientCommand(player, "ServerTweaker", "RegisterSteamID", { steamID = steamID })
            end
        end

        Events.OnTick.Add(ticker.OnTick)
    end

    Events.OnServerCommand.Add(onServerCommand)
    Events.OnCreatePlayer.Add(onCreatePlayer)
end

# Online Players Cache

SteamID cache for online players.

The **OnlinePlayersCache** module solves a Project Zomboid multiplayer issue where the `character:getSteamID()` method on the server side returns a `double` number with precision loss in the last digits of a 64-bit SteamID.

The module automatically collects accurate 64-bit SteamIDs from connecting clients, verifies them on the server, and provides an API to retrieve a `SteamID` by character name (`username`).

---

## How It Works

1. **Acknowledged Transmission (ACK):** After a character spawns, the client sends its 64-bit SteamID (`getCurrentUserSteamID()`) to the server every 2 seconds (up to 10 attempts) until the server replies with an `AckSteamID` confirmation. This guarantees delivery even under high latency or heavy chunk loading upon login.
2. **Anti-Spoofing Protection:** The server maps the `SteamID` strictly to `character:getUsername()` from the server-side `IsoPlayer` object, validates the string format (15–20 digits), and cross-checks its numeric representation against `character:getSteamID()`.
3. **Automatic Cleanup (Vacuum):** Every 30 seconds, the server compares the cache against the list of active players (`getOnlinePlayers()`) and removes entries for players who have disconnected.

---

## Importing the Module

To use the API in your server-side script, import the module via `require` (assuming your mod depends on **Server Tweaker**):

```lua
require "serverutils/OnlinePlayersCache/OnlinePlayersCache"
```

> **Note:** The module initializes automatically on the server side upon loading. No additional `init()` calls are required.

---

## API Reference (Server-Side)

### `OnlinePlayersCache.GetSteamID(username)`
Returns the exact 64-bit SteamID of a player as a string by their in-game username.

* **Parameters:**
    * `username` (`string`) — the player's username (`character:getUsername()`).
* **Returns:**
    * `string | nil` — a 17-digit SteamID64 string (e.g., `"76561198012345679"`) if the player is online and their ID is registered, or `nil`.

---

### `OnlinePlayersCache.GetPlayers()`
Returns a shallow copy of the current dictionary of all online players in the cache.

* **Returns:**
    * `table<string, string>` — a table formatted as `{ ["Username"] = "76561198012345679", ... }`. Modifying the returned table does not affect the module's internal cache.

---

### `OnlinePlayersCache.AddPlayer(character, steamID)`
Manually registers or updates an entry for the specified `IsoPlayer` object after passing all validation checks.

* **Parameters:**
    * `character` (`IsoPlayer`) — the server-side player object.
    * `steamID` (`string`) — the 64-bit SteamID as a string.
* **Returns:**
    * `boolean` — `true` if the data passed validation and was stored in the cache, `false` otherwise.

---

### `OnlinePlayersCache.DelPlayer(username)`
Forcibly removes a player's entry from the cache by their username.

* **Parameters:**
    * `username` (`string`) — the username to remove.

---

## Usage Example

```lua
local function logPlayerAction(character, actionName)
    if not character then return end

    local username = character:getUsername()
    local steamID = OnlinePlayersCache.GetSteamID(username) or "unknown"

    print(string.format("[MyMod] Player '%s' [%s] performed: %s", username, steamID, actionName))
end
```

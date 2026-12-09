# Changelog
All notable changes to this project will be documented in this file.

**ATTN**: This project uses [semantic versioning](http://semver.org/).

## [Unreleased]

## [v0.9.0] - 2026-12-09

### Added
- Added a 3D item density control module for the map (Clutter Limiter). The **Clutter Limiter** module protects the server from FPS drops, lag, and chunk desynchronization when loading player bases. The system tracks the number of 3D items placed in the world using the **"Place Item"** mechanic and prevents safehouses from turning into overloaded storage dumps. You can read more about the module in the [documentation](https://github.com/openzomboid/server-tweaker/tree/master/docs/EN/modules/ClutterLimiter.md).
- Added the ability to retrieve the accurate SteamID on the server side (useful for mod developers).

### Removed
- Removed the synchronization fix for objects placed via the Brush Tool, as this issue has been fixed by the game developers and is no longer required.

## [v0.8.0] - 2026-09-29
### Fixed
- Fixed an issue in the admin shelter creation interface where extra tiles were added to the south and east; the shelter is now created exactly within the visible boundaries.

### Added
- Added an option to enable improvements for the on-screen text overlay in the bottom-right corner:
- the text has been decluttered and made more informative and compact
- server name display can now be toggled in the server settings
- removed the large text overlay displaying active admin abilities
- added a green text notification ("YOU ARE IN A NON-PVP ZONE") when entering a PvE zone on a PvP server
- Added an option to save selected active admin abilities so they persist after reconnecting to the server.
- Added an option to disable the in-game ticketing system found in the client menu.
- Added an option to view the map in "satellite" mode (similar to online map services).
- Added protection against sledgehammer damage for structures located on the outermost tiles of a protected area.
- Added protection against picking up items via the "forage" action if they are located on the outermost tiles of a protected area.

## [v0.7.1] - 2026-08-21
### Fixed
- Fixed the vehicle detachment function in the SafehouseVehicleProtection module.

## [v0.7.0] - 2026-08-20
### Added
- Added the ability to teleport to any point on the global map for GMs, moderators, and other roles with extended permissions
- Fixed the Brush Tool functionality - placed items are now synchronized with the server and other players - special thanks to James "J" Kelly and his Astaroth server for their assistance in development

### Changed
- Server Tweaker has been adapted for b42. The following functions have been adapted: Safehouse Highlighting, Coordinate Display in the character panel, Chat command for character suicide, Additional options when creating a claim by an admin, Protection against theft and dismantling of vehicles parked within a claim
- Refactored and documented within the code itself the shared libraries that can be used in other mods as helper functions:
    - ConsoleLogger.lua - a simple, lightweight logging library
    - OptionsStorage.lua - an in-memory key/value storage with saving to an .ini file in the \Zomboid\Lua folder
    - ClientOptions.lua - allows dynamically adding checkboxes to the user panel (UserPanel) and using them as quick-access client settings

### Removed
- During the adaptation of Server Tweaker, many previously added improvements were removed. Everything not listed above has been cut from the mod (some things will be added back in future updates, some will not)

## [v0.6.2] - 2024-12-16 - Cancelled
### Fixed
- Added forgotten translation to IGUI_DbViewer_Add.

## [v0.6.1] - 2024-12-15
### Fixed
- Hided "See OpenDB" button from admin panel if no one databases created.

## [v0.6.0] - 2024-12-12
### Fixed
- Fixed panic in `openutils.ObjectLen`.

### Added
- Added `ConvertTableToJson` and `ConvertJsonToTable`, `GetGlobalFunctions`, `GetRandomElements`, `CopyObject`, `DeepCopyObject`, `ExecAfterTicks`, `ExecAfterCharacterCreated`, `GetOrCreateContextOptionWithMenu` functions to shared `openutils.lua`.
- Added server sided `openutils.lua` utils file and added `GetOnlineCharacterFromUsername` function to server sided `openutils.lua` utils file.
- Added client sided `openutils.lua` utils file and added `GetOnlineCharacterFromUsername` function to client sided `openutils.lua` utils file.
- Added ConsoleLogger shared util. ConsoleLogger implements simple logger to `server-console.txt` file.
- Added server-sided json-based database.
- Added suicide command to chat with confirmation window. The character will immediately die after entering this command and confirmation.
- Added fix in main options to enable show your username option. To enable this tweak set `FixOptionShowYourUsername` to true in sandbox options.

### Changed
- Moved DisableAimOutline, HighlightSafehouse, IncreaseFirearmsSoundRadius, StoreAdminPower, TweakOverlayText functionality to own folders.
- Function `IsPlayerMemmberOfSafehouse` in `openutils.lua` was deprecated. It will be deleted on next release. Use `openutils.IsUsernameMemberOfSafehouse` instead.

## [v0.5.1] - 2024-06-16
### Fixed
- Fixed the ability for the administrator to interact with a vehicle that is in another player’s safehouse. Switch Vehicles Mechanics cheat to turn it on or off.

### Added
- Added more functions to shared openutils.

## [v0.5.0] - 2024-05-11
### Fixed
- Added translation to Coordinates block on characters detail view.

### Added
- Added tweak for destroy cursor in safehouses. Now you cannot destroy stuff inside last lines of Safehouses. To enable this tweak set `FixDestroyCursorInSafehouse` to true in sandbox options.
- Added new features to admins in the vehicle mechanics window. Now admins can reset truck repairs count and can change engine quality. Thanks Di-Crash for basic implementation!
- Added allowing for GM (and higher levelled users) to change character's stats. To enable this tweak set `AllowAdminToolsForGM` to true in sandbox options.
- Added for GM (and higher levelled users) "Change recording" function to VHS.
- Added protection to extra walls on the south and east sides under Safehouse. To enable this tweak set `ProtectSafehouseExtraLines` to true in sandbox options.

### Changed
- Renamed OpenUserStorage to OpenCache.

## [v0.4.1] - 2023-12-28
### Fixed
- Fixed "attempted index: item of non-table: null" error in MapSpawnSelect.lua.

## [v0.4.0] - 2023-12-21
### Fixed
- Fixed function getSpawnRegions when file server_spawnregions.lua returns nothing.
- Fixed function TweakISSafehouseAddPlayerUI.drawPlayers when option AdminsFreeAddToSafehouse is false. Thanks DaNiG for report and fix.

### Changed
- Default value of option "Add Safehouse to spawn locations" sets to false.

### Added
- Added tweak to hide trade option and medical check option with invisible players. To enable this tweak set `ContextMenuClickedPlayersInvisibleFix` to true in sandbox options.
- Added tweak to selecting a player to interact with in the context menu. To enable this tweak set `ContextMenuClickedPlayersSelection` to true in sandbox options.

## [v0.3.2] - 2023-05-09
### Fixed
- Fixed TweakWorldObjectContextMenu for Joypads #3.

## [v0.3.1] - 2023-05-02
### Fixed
- Fixed "attempted index: addOption of non-table" on TweakISAdminPowerUI #2.

## [v0.3.0] - 2023-04-30
### Added
- Added disabling `Tickets` button in client menu. To enable this tweak set `HideTicketsFromPlayers` to true in sandbox options.
- Added storage for admin powers. The values of the checkboxes in the admin powers window are saved and powered user does not need to change options after rejoining the server. Also adds "Show admin tag" option to Admin Powers checkboxes. To enable this tweak set `SaveAdminPower` to true in sandbox options.
- Added Safehouse to spawn locations and moved it as first location. To enable this tweak set `AddSafehouseToSpawnLocations` to true in sandbox options.
- Added allowing for GM (and higher levelled users) to add anyone to safehouse without limits. To enable this tweak set `AdminsFreeAddToSafehouse` to true in sandbox options.
- Added limits to take Safehouse function. It's include Safehouse area limit, intersection with another Safehouses and dead zone between Safehouses. To enable this tweak set `TakeSafehouseLimitations` to true in sandbox options.

## [v0.2.0] - 2023-03-29
### Added
- Added Thai translation. Thanks [rikoprushka](https://github.com/rikoprushka) for first PR!
- Added Brazilian Portuguese translation. Thanks [BryanXim](https://steamcommunity.com/id/BryanXim).
- Added tweak to disable direct trade with players. To enable this tweak set `DisableTradeWithPlayers` to true in sandbox options.
- Added tweak to disallow to spawn items for Observer. To enable this tweak set `DisallowSpawnItemsForObservers` to true in sandbox options.

### Removed
- Removed changing the names of books, paints, colored bulbs and seeds.

## [v0.1.0] - 2023-03-25
### Added
- Added tweak to change default chat stream to /all instead /say. To enable this tweak set `SetGeneralChatStreamAsDefault` to true in sandbox options.
- Added tweak to display coordinates in character info screen (needs Digital Watch in main inventory). To enable this tweak set `DisplayCharacterCoordinates` to true in sandbox options.
- Added tweak to forced disabling of Aim Outline client option. To enable this tweak set `DisableAimOutline` to true in sandbox options.
- Added tweak to returning ranged weapons sound radius as in b41.56 values. To enable this tweak set `TweakFirearmsSoundRadius` to true in sandbox options.
- Added tweak to protection Vehicles in safehouses. It hides Radial Menu, Forbids to enter vehicle and forbids to click on "Vehicles Mechanics". To enable this tweak set `ProtectVehicleInSafehouse` to true in sandbox options.
- Added tweak to allowing Moderators and GM to make teleports on world map (M). To enable this tweak set `AllowAdminToolsForGM` to true in sandbox options.
- Added tweak to allowing GMs to use admin tools in context menu. To enable this tweak set `AllowAdminToolsForGM` to true in sandbox options.
- Added tweak to set blackout the screen upon death. To enable this tweak set `ScreenBlackoutOnDeath` to true in sandbox options.
- Added tweak to color highlight safehouses for members. To enable this tweak set `HighlightSafehouse` to true in sandbox options. If enabled players can switch this in client panel.
- Added a "satellite" view switch to the map interface (M). It makes the map display closer to the one on the online map (https://map.projectzomboid.com/). To enable this tweak set `AddSatelliteViewToMap` to true in sandbox options.
- Added safehouse area size to Safehouse view interface. To enable this tweak set `DisplaySafehouseAreaSize` to true in sandbox options.
- Added allowing to create custom safezone by Moderator. To enable this tweak set `CustomSafezoneAdminTweaks` to true in sandbox options.
- Added changing min area size to 1 in custom safezone creation interface. To enable this tweak set `CustomSafezoneAdminTweaks` to true in sandbox options.
- Added possibility to set members in custom safezone creation interface. To enable this tweak set `CustomSafezoneAdminTweaks` to true in sandbox options.
- Added fix for safezone size calculation in custom safezone creation interface. To enable this tweak set `CustomSafezoneAdminTweaks` to true in sandbox options.
- Added "YOU'RE IN A NON PVP ZONE" text to right bottom corner. To enable this tweak set `TweakOverlayText` to true in sandbox options.
- Added changing connection info message on right bottom corner to more readable format. To enable this tweak set `TweakOverlayText` to true in sandbox options.
- Added disabling `Show connection info` checkbox in client menu and pinned to `true` value. To enable this tweak set `PinOverlayServerInfoText` to true in sandbox options.
- Added disabling `Show server info` checkbox in client menu and pinned to `false` value. To enable this tweak set `PinOverlayServerInfoText` to true in sandbox options.
- Added disabling `See Server Options` button in client menu. To enable this tweak set `HideServerOptionsFromPlayers` to true in sandbox options.
- Added storage for client options. The values of the checkboxes in the client menu are saved and the player does not need to change options after rejoining the server. To enable this tweak set `SaveClientOptions` to true in sandbox options.
- Added client cache. To enable this tweak set `AddClientCache` to true in sandbox options.
- Added renaming skill books to improve sorting (English). Cannot be disabled.
- Added renaming paints to improve sorting (English). Cannot be disabled.
- Added renaming light bulbs to improve sorting (English). Cannot be disabled.
- Added renaming seeds and seeds packets to improve sorting (English). Cannot be disabled.

[Unreleased]: https://github.com/openzomboid/server-tweaker/compare/v0.9.0...HEAD
[v0.9.0]: https://github.com/openzomboid/server-tweaker/compare/v0.8.0...v0.9.0
[v0.8.0]: https://github.com/openzomboid/server-tweaker/compare/v0.7.1...v0.8.0
[v0.7.1]: https://github.com/openzomboid/server-tweaker/compare/v0.7.0...v0.7.1
[v0.7.0]: https://github.com/openzomboid/server-tweaker/compare/v0.6.1...v0.7.0
[v0.6.1]: https://github.com/openzomboid/server-tweaker/compare/v0.6.0...v0.6.1
[v0.6.0]: https://github.com/openzomboid/server-tweaker/compare/v0.5.1...v0.6.0
[v0.5.1]: https://github.com/openzomboid/server-tweaker/compare/v0.5.0...v0.5.1
[v0.5.0]: https://github.com/openzomboid/server-tweaker/compare/v0.4.1...v0.5.0
[v0.4.1]: https://github.com/openzomboid/server-tweaker/compare/v0.4.0...v0.4.1
[v0.4.0]: https://github.com/openzomboid/server-tweaker/compare/v0.3.2...v0.4.0
[v0.3.2]: https://github.com/openzomboid/server-tweaker/compare/v0.3.1...v0.3.2
[v0.3.1]: https://github.com/openzomboid/server-tweaker/compare/v0.3.0...v0.3.1
[v0.3.0]: https://github.com/openzomboid/server-tweaker/compare/v0.2.0...v0.3.0
[v0.2.0]: https://github.com/openzomboid/server-tweaker/compare/v0.1.0...v0.2.0
[v0.1.0]: https://github.com/openzomboid/server-tweaker/compare/d4868cbb05ad290ba3f0431e82592894d999bd56...v0.1.0

# Clutter Limiter

3D Item Density Control.

The **Clutter Limiter** module protects the server from FPS drops, lag, and chunk desynchronization when loading player bases. The system tracks the number of 3D items placed in the world using the **"Place Item"** mechanic and prevents safehouses from turning into overloaded storage dumps.

> **Important:** Restrictions apply **only** to 3D items deliberately placed by players on floors, tables, and shelves. Regular loot dropped on the ground (awaiting despawn) is excluded from the count.

## How It Works for Players

1. **Visual Placement Feedback:** When attempting to place an item via the 3D cursor (`ISPlace3DItemCursor`), the mod automatically checks tile and safehouse limits. If a limit is reached, the item outline turns red and placement is blocked.
2. **Notifications:** Attempting to bypass the limit displays a floating halo notification above the character's head explaining the block reason (tile limit or safehouse limit reached).
3. **Full Vertical Tracking:** Items inside a safehouse are counted across its entire footprint and height.

## Sandbox Options

| Parameter | System Name | Default | Description |
| :--- | :--- | :---: | :--- |
| **3D Item Density Control** | `EnableClutterLimiter` | `Enabled` | Enables protection against lag and chunk desynchronization by limiting the number of 3D items placed by players on tables, shelves, and floors. |
| **Limit Clutter in Protected Zones Only** | `ClutterLimiterProtectedZonesOnly` | `Enabled` | When enabled, the per-tile item limit applies only inside safehouses and `LD_CustomLocations` public zones. In the open world, placement is unrestricted. When disabled, the limit applies across the entire map. |
| **Max Items per Tile/Surface** | `ClutterLimiterMaxItemsPerTile` | `4` | Maximum number of 3D items a player can place on a single map tile or surface using the "Place Item" feature. |
| **Max Placed Items per Safehouse** | `ClutterLimiterMaxItemsPerSafehouse` | `80` | Maximum total number of 3D items placed by players on floors and surfaces within a single safehouse territory. |
| **Admin Limit Immunity** | `ClutterLimiterAdminImmunity` | `Enabled` | Players with Admin, Moderator, or GM permissions completely ignore all item density limits and can decorate the world and events without restrictions. |

## Administrator Tools

Administrators, Moderators, and GMs have access to built-in monitoring and automated cleanup tools for overloaded bases:

* **Context Menu (Right-click on the ground in the world):**
    * *Scan Safehouses* — outputs a sorted list of all active safehouses containing placed 3D items to chat in descending order (displaying title, owner, item count, and coordinates).
    * *Pack Items in This Safehouse* — available when clicking inside a safehouse territory; automatically collects excess 3D items above the limit and distributes them into storage containers.
* **Chat Commands:**
    * `/clutter scan` — runs a scan across all safehouses and prints the report to chat.
    * `/clutter pack` — packs excess items inside the safehouse where the administrator is currently standing.

## Auto-Packing Behavior (`/clutter pack`)

* **Preserves Allowed Limit:** The feature does not wipe every item—it only collects excess items, leaving the configured allowed amount (default 80) in place.
* **Safe Container Selection:** Items are distributed across crates, cabinets, and shelves based on their available weight capacity. The mod intentionally ignores stoves, microwaves, fridges, freezers, campfires, barbecues, fireplaces, composters, corpses, mannequins, and vehicles to prevent food spoilage or inventory bugs.

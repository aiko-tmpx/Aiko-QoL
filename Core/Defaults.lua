local addonName, ns = ...

ns.Defaults = {
    version = "1.9.1",
    profile = {
        modules = {
            nameplates = { enabled = false, notifications = false },
            audio = { enabled = false, notifications = false },
            tooltip = { enabled = false, showZone = false, showDistance = false, armoryLink = false },
            chat = { enabled = false, whisperSound = false, arrowKeys = false },
            scale = { enabled = false, value = 0.59 },
            loot = {
                enabled = false,
                minQuality = 3,
                direction = "UP",
                width = 240,
                anchorX = 350,
                anchorY = 0,
            },
            friendList = {
                enabled = false,
                factionColors = false,
                groups = false,
                compact = false,
                collapsed = {},
            },
        },
        zones = {
            raid = { players = false, npcs = false },
            dungeon = { players = false, npcs = false },
            arena = { players = false, npcs = false },
            battleground = { players = false, npcs = false },
            openWorld = { players = false, npcs = false },
        },
        audio = {
            enabledRules = {
                music = { raid = true, dungeon = true, arena = true, battleground = true, openWorld = true },
                effects = { raid = true, dungeon = true, arena = true, battleground = true, openWorld = true },
                ambience = { raid = true, dungeon = true, arena = true, battleground = true, openWorld = true },
                dialog = { raid = true, dungeon = true, arena = true, battleground = true, openWorld = true },
            },
            volumes = nil,
        },
    },
}

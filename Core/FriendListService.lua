local addonName, ns = ...

if not ns.isForever and not ns.IsDev then
    return
end

ns.Core = ns.Core or {}
local FriendListService = {}
ns.Core.FriendListService = FriendListService

local L = ns.L or {}

local CLASS_TOKEN_MAP = {
    ["WARRIOR"] = "WARRIOR", ["Warrior"] = "WARRIOR", ["Воин"] = "WARRIOR",
    ["PALADIN"] = "PALADIN", ["Paladin"] = "PALADIN", ["Паладин"] = "PALADIN",
    ["HUNTER"] = "HUNTER", ["Hunter"] = "HUNTER", ["Охотник"] = "HUNTER",
    ["ROGUE"] = "ROGUE", ["Rogue"] = "ROGUE", ["Разбойник"] = "ROGUE",
    ["PRIEST"] = "PRIEST", ["Priest"] = "PRIEST", ["Жрец"] = "PRIEST",
    ["DEATHKNIGHT"] = "DEATHKNIGHT", ["Death Knight"] = "DEATHKNIGHT", ["Рыцарь смерти"] = "DEATHKNIGHT",
    ["SHAMAN"] = "SHAMAN", ["Shaman"] = "SHAMAN", ["Шаман"] = "SHAMAN",
    ["MAGE"] = "MAGE", ["Mage"] = "MAGE", ["Маг"] = "MAGE",
    ["WARLOCK"] = "WARLOCK", ["Warlock"] = "WARLOCK", ["Чернокнижник"] = "WARLOCK",
    ["MONK"] = "MONK", ["Monk"] = "MONK", ["Монах"] = "MONK",
    ["DRUID"] = "DRUID", ["Druid"] = "DRUID", ["Друид"] = "DRUID",
    ["DEMONHUNTER"] = "DEMONHUNTER", ["Demon Hunter"] = "DEMONHUNTER", ["Охотник на демонов"] = "DEMONHUNTER",
    ["EVOKER"] = "EVOKER", ["Evoker"] = "EVOKER", ["Пробудитель"] = "EVOKER",
}

local FALLBACK_CLASS_COLORS = {
    DEATHKNIGHT = "ffc41e3a",
    MONK = "ff00ff98",
    DEMONHUNTER = "ffa330c9",
    EVOKER = "ff33937f",
}

local FOREVER_SHARDS = {
    [6794] = "Normal", [6796] = "Normal", [6797] = "Normal",
    [6798] = "PvP",    [6800] = "PvP",    [6801] = "PvP",
    [6921] = "Normal", [6922] = "PvP",    [6923] = "Normal",
    [6924] = "PvP",    [6925] = "Normal", [6926] = "PvP",
    [6927] = "RP-PvP", [6929] = "Normal", [6930] = "PvP",
    [6931] = "Normal", [6932] = "PvP",    [6933] = "Normal",
    [6934] = "PvP",    [6936] = "RP-PvP", [7055] = "RP",
}

-- =========================================================================
-- SETTINGS & COLLAPSED STATE
-- =========================================================================

function FriendListService:GetSettings()
    local profile = ns.Core.Repository and ns.Core.Repository:GetProfile()
    if profile and profile.modules and profile.modules.friendList then
        return profile.modules.friendList
    end
    return { enabled = false, factionColors = false, groups = false, collapsed = {} }
end

function FriendListService:IsEnabled()
    return self:GetSettings().enabled == true
end

function FriendListService:GetCollapsedTable()
    local s = self:GetSettings()
    s.collapsed = s.collapsed or {}
    return s.collapsed
end

-- =========================================================================
-- NOTE TAG PARSING
-- =========================================================================

function FriendListService:ParseGroupsFromNote(note)
    local groups = {}
    if not note or note == "" then return groups end

    for tag in note:gmatch("#([^#%[%]\r\n]+)") do
        local trimmed = tag:match("^%s*(.-)%s*$")
        if trimmed and trimmed ~= "" then
            groups[trimmed] = true
        end
    end
    for tag in note:gmatch("%[([^%[%]]+)%]") do
        local trimmed = tag:match("^%s*(.-)%s*$")
        if trimmed and trimmed ~= "" and not trimmed:match("^BFL:") then
            groups[trimmed] = true
        end
    end
    return groups
end

-- =========================================================================
-- DATA RESOLUTION & GROUPING
-- =========================================================================

function FriendListService:ResolveGameAccountInfo(friendIndex, accountInfo)
    local gameInfo = accountInfo and accountInfo.gameAccountInfo
    if gameInfo and gameInfo.isOnline and gameInfo.clientProgram == BNET_CLIENT_WOW
        and gameInfo.characterName and gameInfo.characterName ~= "" then
        return gameInfo
    end
    if friendIndex and C_BattleNet and C_BattleNet.GetFriendNumGameAccounts and C_BattleNet.GetFriendGameAccountInfo then
        local numGames = C_BattleNet.GetFriendNumGameAccounts(friendIndex) or 0
        for j = 1, numGames do
            local ga = C_BattleNet.GetFriendGameAccountInfo(friendIndex, j)
            if ga and ga.isOnline and ga.clientProgram == BNET_CLIENT_WOW
                and ga.characterName and ga.characterName ~= "" then
                return ga
            end
        end
    end
    return gameInfo
end

function FriendListService:GetClassColorString(className)
    if not className or className == "" then return nil end
    local token = CLASS_TOKEN_MAP[className] or className
    if not (RAID_CLASS_COLORS and RAID_CLASS_COLORS[token]) and not FALLBACK_CLASS_COLORS[token] then
        for _, tbl in ipairs({ LOCALIZED_CLASS_NAMES_MALE, LOCALIZED_CLASS_NAMES_FEMALE }) do
            if type(tbl) == "table" then
                for t, loc in pairs(tbl) do
                    if loc == className then
                        token = t
                        break
                    end
                end
            end
        end
    end
    local color = token and RAID_CLASS_COLORS and RAID_CLASS_COLORS[token]
    if color then
        if color.colorStr then
            return color.colorStr
        end
        return string.format("ff%02x%02x%02x", color.r * 255, color.g * 255, color.b * 255)
    end
    return token and FALLBACK_CLASS_COLORS[token] or nil
end

function FriendListService:CleanRealmName(raw)
    if not raw or raw == "" then return nil end
    local camwowType = raw:match("CAMWOW%s+[A-Za-z0-9]+%s+Realm%s+%d+%s+(%a+)")
        or raw:match("CAMWOW.-(%a+)$")
    if camwowType then
        local upper = camwowType:upper()
        if upper == "PVP" then return "PvP"
        elseif upper == "PVE" or upper == "NORMAL" then return "Normal"
        elseif upper == "RP" then return "RP"
        elseif upper == "RPPVP" or upper == "RPVP" then return "RP-PvP"
        end
        return camwowType
    end
    return raw
end

function FriendListService:ParseRichPresenceZoneRealm(presence)
    if type(presence) ~= "string" or presence == "" then return nil, nil end
    local left, right = presence:match("^(.-)%s+%-%s+(.+)$")
    if left and right and left ~= "" and right ~= "" then
        return left, right
    end
    return nil, nil
end

function FriendListService:IsRealmLikeString(str, gameInfo, realm)
    if not str or str == "" then return false end
    if realm and str == realm then return true end
    if gameInfo and ((gameInfo.realmName and str == gameInfo.realmName)
        or (gameInfo.realmDisplayName and str == gameInfo.realmDisplayName)) then
        return true
    end
    return str:match("^CAMWOW") ~= nil or str:match("^Forever%s+%-%s+") ~= nil or str == "Forever"
end

function FriendListService:GetFriendRealm(gameInfo)
    if not gameInfo then return nil end

    for _, raw in ipairs({ gameInfo.realmDisplayName, gameInfo.realmName }) do
        if raw and raw ~= "" then
            local cleaned = self:CleanRealmName(raw)
            if cleaned then return cleaned end
        end
    end

    if gameInfo.realmID and FOREVER_SHARDS[gameInfo.realmID] then
        return FOREVER_SHARDS[gameInfo.realmID]
    end

    local isCrossProject = gameInfo.wowProjectID and WOW_PROJECT_ID and gameInfo.wowProjectID ~= WOW_PROJECT_ID
    local presence = gameInfo.richPresence
    if type(presence) == "string" and presence ~= "" then
        local _, part2, part3 = presence:match("^(.-)%s+%-%s+(.-)%s+%-%s+(.+)$")
        if part2 and part3 then
            local cleaned = self:CleanRealmName(part2)
            if cleaned then return cleaned end
        end
        local left, right = presence:match("^(.-)%s+%-%s+(.+)$")
        if left and right then
            local cleaned = self:CleanRealmName(right)
            if cleaned and cleaned ~= right then return cleaned end
            cleaned = self:CleanRealmName(left)
            if cleaned and cleaned ~= left then return cleaned end
        end
        if isCrossProject then
            local _, rpRealm = self:ParseRichPresenceZoneRealm(presence)
            if rpRealm then
                return self:CleanRealmName(rpRealm)
            end
        end
    end

    if not isCrossProject then
        local playerRealm = GetRealmName and GetRealmName()
        if playerRealm and playerRealm ~= "" then
            return self:CleanRealmName(playerRealm)
        end
    end

    return nil
end

function FriendListService:BuildGroupedBuckets()
    local favoritesGroup = L["FRIENDLIST_FAVORITES"] or "Favorites"
    local ungroupedGroup = L["FRIENDLIST_UNGROUPED"] or "Ungrouped"

    local buckets = {}
    local function GetBucket(name)
        if not buckets[name] then
            buckets[name] = { name = name, members = {}, onlineCount = 0 }
        end
        return buckets[name]
    end

    local function AddMemberToGroups(member, note, isFavorite)
        if isFavorite then
            local b = GetBucket(favoritesGroup)
            b.members[#b.members + 1] = member
            if member.isOnline then b.onlineCount = b.onlineCount + 1 end
            return
        end

        local hasCustom = false
        for g in pairs(self:ParseGroupsFromNote(note)) do
            hasCustom = true
            local b = GetBucket(g)
            b.members[#b.members + 1] = member
            if member.isOnline then b.onlineCount = b.onlineCount + 1 end
        end

        if not hasCustom then
            local b = GetBucket(ungroupedGroup)
            b.members[#b.members + 1] = member
            if member.isOnline then b.onlineCount = b.onlineCount + 1 end
        end
    end

    local numBNet = BNGetNumFriends and BNGetNumFriends() or 0
    for i = 1, numBNet do
        local accountInfo = C_BattleNet.GetFriendAccountInfo(i)
        if accountInfo then
            local gameInfo = self:ResolveGameAccountInfo(i, accountInfo)
            local isOnline = gameInfo and gameInfo.isOnline == true
            local priority = not isOnline and 3 or (gameInfo.clientProgram == BNET_CLIENT_WOW and 1 or 2)
            local member = {
                buttonType = FRIENDS_BUTTON_TYPE_BNET or 1,
                id = i,
                accountInfo = accountInfo,
                gameInfo = gameInfo,
                isOnline = isOnline,
                priority = priority,
                name = accountInfo.accountName or "",
            }
            AddMemberToGroups(member, accountInfo.note, accountInfo.isFavorite)
        end
    end

    local sortedBuckets = {}
    if buckets[favoritesGroup] and #buckets[favoritesGroup].members > 0 then
        sortedBuckets[#sortedBuckets + 1] = buckets[favoritesGroup]
    end

    local custom = {}
    for name, b in pairs(buckets) do
        if name ~= favoritesGroup and name ~= ungroupedGroup then
            custom[#custom + 1] = b
        end
    end
    table.sort(custom, function(a, b) return a.name < b.name end)
    for _, b in ipairs(custom) do
        sortedBuckets[#sortedBuckets + 1] = b
    end

    if buckets[ungroupedGroup] and #buckets[ungroupedGroup].members > 0 then
        sortedBuckets[#sortedBuckets + 1] = buckets[ungroupedGroup]
    end

    for _, b in ipairs(sortedBuckets) do
        table.sort(b.members, function(a, c)
            if a.priority ~= c.priority then
                return a.priority < c.priority
            end
            return (a.name or ""):lower() < (c.name or ""):lower()
        end)
    end

    return sortedBuckets
end

-- =========================================================================
-- LIFECYCLE
-- =========================================================================

function FriendListService:Refresh()
    if ns.UI.FriendListView and ns.UI.FriendListView.Refresh then
        ns.UI.FriendListView:Refresh()
    end
end

function FriendListService:Init()
    if self.initialized then return end
    self.initialized = true

    if ns.UI.FriendListView and ns.UI.FriendListView.Init then
        ns.UI.FriendListView:Init()
    end
end

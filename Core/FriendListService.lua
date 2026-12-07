local addonName, ns = ...

local FriendListService = {}
ns.Core.FriendListService = FriendListService

local isRu = GetLocale() == "ruRU"
local DEFAULT_GROUP_UNGROUPED = isRu and "Без группы" or "Ungrouped"
local FAVORITES_GROUP = isRu and "Избранное" or "Favorites"

local MENU_TITLE_GROUP = isRu and "Группа" or "Group"
local MENU_NEW_GROUP = isRu and "Новая группа..." or "New group..."
local POPUP_PROMPT = isRu and "Новая группа друзей:" or "New friend group:"

local FACTION_COLOR_HORDE = { r = 0.70, g = 0.08, b = 0.08, a = 0.35 }
local FACTION_COLOR_ALLIANCE = { r = 0.06, g = 0.32, b = 0.80, a = 0.35 }
local COLOR_NEUTRAL_ONLINE = { r = 0x15 / 255, g = 0x1c / 255, b = 0x26 / 255, a = 0.88 }
local COLOR_OFFLINE = { r = 0.05, g = 0.05, b = 0.06, a = 0.60 }

local isUpdatingList = false
local isUpdatingSocialUI = false

function FriendListService:GetSettings()
    local profile = ns.Core.Repository and ns.Core.Repository:GetProfile()
    if profile and profile.modules and profile.modules.friendList then
        return profile.modules.friendList
    end
    return { enabled = false, factionColors = false, groups = false, collapsed = {} }
end

function FriendListService:IsEnabled()
    local s = self:GetSettings()
    return s.enabled == true
end

function FriendListService:GetCollapsedTable()
    local s = self:GetSettings()
    s.collapsed = s.collapsed or {}
    return s.collapsed
end

function FriendListService:ParseGroupsFromNote(note)
    local groups = {}
    if not note or note == "" then return groups end
    for tag in note:gmatch("#([%w_%-%sа-яА-ЯёЁ]+)") do
        local trimmed = tag:match("^%s*(.-)%s*$")
        if trimmed and trimmed ~= "" then
            groups[trimmed] = true
        end
    end
    for tag in note:gmatch("%[([%w_%-%sа-яА-ЯёЁ]+)%]") do
        local trimmed = tag:match("^%s*(.-)%s*$")
        if trimmed and trimmed ~= "" then
            groups[trimmed] = true
        end
    end
    return groups
end

function FriendListService:GetCleanNote(note)
    if not note or note == "" then return "" end
    local clean = note:gsub("#[%w_%-%sа-яА-ЯёЁ]+", ""):gsub("%[[%w_%-%sа-яА-ЯёЁ]+%]", "")
    clean = clean:match("^%s*(.-)%s*$") or ""
    return clean
end

function FriendListService:GetRawNote(isBNet, id)
    if isBNet then
        local accountInfo = C_BattleNet.GetAccountInfoByID(id) or C_BattleNet.GetFriendAccountInfo(id)
        return accountInfo and accountInfo.note or ""
    else
        local friendInfo = C_FriendList.GetFriendInfo(id) or (type(id) == "number" and C_FriendList.GetFriendInfoByIndex(id))
        return friendInfo and friendInfo.notes or ""
    end
end

function FriendListService:SetRawNote(isBNet, id, newNote)
    if isBNet then
        local bnetID = type(id) == "number" and id or (id and id.bnetAccountID)
        if C_BattleNet and C_BattleNet.SetFriendNote then
            C_BattleNet.SetFriendNote(bnetID, newNote)
        elseif BNSetFriendNote then
            BNSetFriendNote(bnetID, newNote)
        end
    else
        if C_FriendList and C_FriendList.SetFriendNotes then
            C_FriendList.SetFriendNotes(id, newNote)
        end
    end
end

function FriendListService:AddFriendToGroup(isBNet, id, groupName)
    local note = self:GetRawNote(isBNet, id)
    local groups = self:ParseGroupsFromNote(note)
    groups[groupName] = true
    local cleanNote = self:GetCleanNote(note)
    local newNote = cleanNote
    for g in pairs(groups) do
        newNote = (newNote == "" and "" or (newNote .. " ")) .. "#" .. g
    end
    self:SetRawNote(isBNet, id, newNote)
    C_Timer.After(0.2, function()
        self:RefreshAll()
    end)
end

function FriendListService:RemoveFriendFromGroup(isBNet, id, groupName)
    local note = self:GetRawNote(isBNet, id)
    local groups = self:ParseGroupsFromNote(note)
    groups[groupName] = nil
    local cleanNote = self:GetCleanNote(note)
    local newNote = cleanNote
    for g in pairs(groups) do
        newNote = (newNote == "" and "" or (newNote .. " ")) .. "#" .. g
    end
    self:SetRawNote(isBNet, id, newNote)
    C_Timer.After(0.2, function()
        self:RefreshAll()
    end)
end

function FriendListService:GetAllKnownGroups()
    local set = {}
    local numBNet = BNGetNumFriends and BNGetNumFriends() or 0
    for i = 1, numBNet do
        local acc = C_BattleNet.GetFriendAccountInfo(i)
        if acc and acc.note then
            local grps = self:ParseGroupsFromNote(acc.note)
            for g in pairs(grps) do set[g] = true end
        end
    end
    local numWoW = C_FriendList.GetNumFriends and C_FriendList.GetNumFriends() or 0
    for i = 1, numWoW do
        local info = C_FriendList.GetFriendInfoByIndex(i)
        if info and info.notes then
            local grps = self:ParseGroupsFromNote(info.notes)
            for g in pairs(grps) do set[g] = true end
        end
    end
    local list = {}
    for g in pairs(set) do table.insert(list, g) end
    table.sort(list)
    return list
end

function FriendListService:RefreshAll()
    local view = SocialUIFrame and SocialUIFrame.FriendsList
    if view and view.ScrollBox and view:IsVisible() then
        if self:IsEnabled() and self:GetSettings().groups then
            C_Timer.After(0, function()
                self:BuildSocialUIGroups()
            end)
        else
            if view.Refresh and not isUpdatingSocialUI then
                isUpdatingSocialUI = true
                view:Refresh()
                isUpdatingSocialUI = false
            end
        end
    elseif FriendsList_Update then
        FriendsList_Update()
    end
end

--------------------------------------------------------------------------------
-- 12.1+ Modern Social UI Support (SocialUIFrame.FriendsList)
--------------------------------------------------------------------------------

local function ApplyGradientTexture(texture, r, g, b, aLeft, aRight)
    if not texture then return end
    texture:SetColorTexture(1, 1, 1, 1)
    if texture.SetGradient and CreateColor then
        local cLeft = CreateColor(r, g, b, aLeft)
        local cRight = CreateColor(r * 0.35, g * 0.35, b * 0.35, aRight or (aLeft * 0.35))
        local ok = pcall(texture.SetGradient, texture, "HORIZONTAL", cLeft, cRight)
        if ok then return end
    end
    texture:SetColorTexture(r, g, b, aLeft)
end

local function ResolveGameAccountInfo(friendIndex, accountInfo)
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

function FriendListService:ApplySocialCardFaction(card)
    if not card or not card.Background then return end
    if not self:IsEnabled() then return end
    local s = self:GetSettings()

    local node = card.GetElementData and card:GetElementData()
    local data = node and (type(node.GetData) == "function" and node:GetData() or node)
    local accountInfo = data and data.accountInfo
    local gameInfo = ResolveGameAccountInfo(data and data.friendIndex, accountInfo)

    if gameInfo and gameInfo.isOnline then
        local faction = gameInfo.factionName
        if s.factionColors and faction == "Horde" then
            ApplyGradientTexture(card.Background, 0.72, 0.10, 0.10, 0.45, 0.15)
        elseif s.factionColors and faction == "Alliance" then
            ApplyGradientTexture(card.Background, 0.06, 0.35, 0.82, 0.45, 0.15)
        else
            ApplyGradientTexture(card.Background, 0x15 / 255, 0x1c / 255, 0x26 / 255, 0.90, 0.55)
        end
    else
        ApplyGradientTexture(card.Background, 0.06, 0.06, 0.07, 0.60, 0.25)
    end
end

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

local function GetClassColorString(className)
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
        else
            return string.format("ff%02x%02x%02x", color.r * 255, color.g * 255, color.b * 255)
        end
    end
    return token and FALLBACK_CLASS_COLORS[token] or nil
end

local FOREVER_SHARDS = {
    [6794] = "Normal", [6796] = "Normal", [6797] = "Normal",
    [6798] = "PvP",    [6800] = "PvP",    [6801] = "PvP",
    [6921] = "Normal", [6922] = "PvP",    [6923] = "Normal",
    [6924] = "PvP",    [6925] = "Normal", [6926] = "PvP",
    [6927] = "RP-PvP", [6929] = "Normal", [6930] = "PvP",
    [6931] = "Normal", [6932] = "PvP",    [6933] = "Normal",
    [6934] = "PvP",    [6936] = "RP-PvP", [7055] = "RP",
}

local function CleanRealmName(raw)
    if not raw or raw == "" then return nil end
    local camwowType = raw:match("CAMWOW%s+[A-Za-z0-9]+%s+Realm%s+%d+%s+(%a+)")
        or raw:match("CAMWOW.-(%a+)$")
    if camwowType then
        local upper = camwowType:upper()
        if upper == "PVP" then return "PvP"
        elseif upper == "PVE" or upper == "NORMAL" then return "Normal"
        elseif upper == "RP" then return "RP"
        elseif upper == "RPPVP" or upper == "RPVP" then return "RP-PvP"
        else return camwowType
        end
    end
    return raw
end

local function ParseRichPresenceZoneRealm(presence)
    if not presence or type(presence) ~= "string" or presence == "" then return nil, nil end
    local left, right = presence:match("^(.-)%s+%-%s+(.+)$")
    if left and right and left ~= "" and right ~= "" then
        return left, right
    end
    return nil, nil
end

local function IsRealmLikeString(str, gameInfo, realm)
    if not str or str == "" then return false end
    if realm and str == realm then return true end
    if gameInfo and ((gameInfo.realmName and str == gameInfo.realmName)
        or (gameInfo.realmDisplayName and str == gameInfo.realmDisplayName)) then
        return true
    end
    if str:match("^CAMWOW") or str:match("^Forever%s+%-%s+") or str == "Forever" then
        return true
    end
    return false
end

local function GetFriendRealm(gameInfo)
    if not gameInfo then return nil end

    local r = gameInfo.realmDisplayName
    if r and r ~= "" then
        local cleaned = CleanRealmName(r)
        if cleaned then return cleaned end
    end

    r = gameInfo.realmName
    if r and r ~= "" then
        local cleaned = CleanRealmName(r)
        if cleaned then return cleaned end
    end

    if gameInfo.realmID and FOREVER_SHARDS[gameInfo.realmID] then
        return FOREVER_SHARDS[gameInfo.realmID]
    end

    local isCrossProject = gameInfo.wowProjectID and WOW_PROJECT_ID and gameInfo.wowProjectID ~= WOW_PROJECT_ID
    local presence = gameInfo.richPresence
    if presence and type(presence) == "string" and presence ~= "" then
        local part1, part2, part3 = presence:match("^(.-)%s+%-%s+(.-)%s+%-%s+(.+)$")
        if part1 and part2 and part3 then
            local cleaned = CleanRealmName(part2)
            if cleaned then return cleaned end
        end
        local left, right = presence:match("^(.-)%s+%-%s+(.+)$")
        if left and right then
            local cleaned = CleanRealmName(right)
            if cleaned and cleaned ~= right then return cleaned end
            cleaned = CleanRealmName(left)
            if cleaned and cleaned ~= left then return cleaned end
        end
        if isCrossProject then
            local _, rpRealm = ParseRichPresenceZoneRealm(presence)
            if rpRealm then
                return CleanRealmName(rpRealm)
            end
        end
    end

    if not isCrossProject then
        local playerRealm = GetRealmName and GetRealmName()
        if playerRealm and playerRealm ~= "" then
            return CleanRealmName(playerRealm)
        end
    end

    return nil
end

function FriendListService:FormatSocialCard(card)
    if not card then return end
    if not self:IsEnabled() then return end

    local node = card.GetElementData and card:GetElementData()
    local data = node and (type(node.GetData) == "function" and node:GetData() or node)
    local accountInfo = data and data.accountInfo
    if not accountInfo then return end

    local gameInfo = ResolveGameAccountInfo(data.friendIndex, accountInfo)
    local friendName = accountInfo.accountName or ""
    local charName = gameInfo and gameInfo.characterName
    local className = gameInfo and gameInfo.className
    local classColorStr = GetClassColorString(className)

    local isOnline = gameInfo and gameInfo.isOnline
    local isInWoW = isOnline and gameInfo.clientProgram == BNET_CLIENT_WOW

    -- Top Line: FriendName (BNet blue #82c5ff) - CharacterName (Class colored)
    local topText
    if isInWoW then
        if charName and charName ~= "" and charName ~= friendName then
            if classColorStr then
                topText = string.format("|cff82c5ff%s|r - |c%s%s|r", friendName, classColorStr, charName)
            else
                topText = string.format("|cff82c5ff%s|r - %s", friendName, charName)
            end
        else
            if classColorStr then
                topText = string.format("|c%s%s|r", classColorStr, friendName)
            else
                topText = string.format("|cff82c5ff%s|r", friendName)
            end
        end
    elseif isOnline then
        if charName and charName ~= "" and charName ~= friendName then
            topText = string.format("|cff82c5ff%s - %s|r", friendName, charName)
        else
            topText = string.format("|cff82c5ff%s|r", friendName)
        end
    else
        if charName and charName ~= "" and charName ~= friendName then
            topText = string.format("|cff686c73%s - %s|r", friendName, charName)
        else
            topText = string.format("|cff686c73%s|r", friendName)
        end
    end

    local isAway = (accountInfo and accountInfo.isAFK) or (gameInfo and (gameInfo.isAFK or gameInfo.isGameAFK))

    -- Bottom Line: Lvl, Zone, Realm if in WoW, Away/In App if in BNet app, Offline if disconnected
    local bottomText = ""
    if isInWoW then
        local level = gameInfo.characterLevel
        local zone = gameInfo.areaName or ""
        if zone == "" and gameInfo.richPresence and type(gameInfo.richPresence) == "string" and gameInfo.richPresence ~= "" then
            local rpZone = ParseRichPresenceZoneRealm(gameInfo.richPresence)
            if rpZone then
                zone = rpZone
            elseif gameInfo.wowProjectID and WOW_PROJECT_ID and gameInfo.wowProjectID ~= WOW_PROJECT_ID then
                zone = gameInfo.richPresence
            end
        end
        local realm = GetFriendRealm(gameInfo)
        if IsRealmLikeString(zone, gameInfo, realm) then
            zone = ""
        end
        local parts = {}
        if level and level > 0 then
            table.insert(parts, string.format("Lvl %d", level))
        end
        if zone and zone ~= "" then
            table.insert(parts, zone)
        end
        if realm and realm ~= "" then
            table.insert(parts, realm)
        end
        bottomText = table.concat(parts, ", ")
        if bottomText == "" and isAway then
            bottomText = "Away"
        end
    elseif isOnline then
        if isAway then
            bottomText = "Away"
        else
            bottomText = gameInfo.richPresence or "In App"
        end
    else
        bottomText = "Offline"
    end

    if card.FriendName then
        local fPath, fSize, fFlags = card.FriendName:GetFont()
        if fPath and fSize and fSize ~= 12 then
            card.FriendName:SetFont(fPath, 12, fFlags)
        end
        card.FriendName:SetText(topText)
        card.FriendName:ClearAllPoints()
        card.FriendName:SetPoint("TOPLEFT", card, "TOPLEFT", 33, -4)
        card.FriendName:SetPoint("TOPRIGHT", card, "TOPRIGHT", -70, -4)
        card.FriendName:SetWordWrap(false)
    end

    if card.Location then
        local lPath, lSize, lFlags = card.Location:GetFont()
        if lPath and lSize and lSize ~= 11 then
            card.Location:SetFont(lPath, 11, lFlags)
        end
        card.Location:SetText(bottomText)
        card.Location:ClearAllPoints()
        card.Location:SetPoint("TOPLEFT", card.FriendName, "BOTTOMLEFT", 0, -2)
        card.Location:SetPoint("RIGHT", card.FriendName, "RIGHT", 0, 0)
        card.Location:SetWordWrap(false)
        if not isOnline then
            card.Location:SetTextColor(0x45 / 255, 0x48 / 255, 0x4d / 255)
        elseif not isInWoW then
            card.Location:SetTextColor(0x6e / 255, 0x7d / 255, 0x8f / 255)
        else
            card.Location:SetTextColor(0.65, 0.65, 0.65)
        end
    end

    if card.Name then card.Name:SetText("") end
    if card.Level then card.Level:SetText("") end
    if card.Class then card.Class:SetText("") end

    if card.StateDisplay then card.StateDisplay:Hide() end
    if card.FavoriteIcon then card.FavoriteIcon:Hide() end

    if card.PresenceHolder then
        card.PresenceHolder:ClearAllPoints()
        card.PresenceHolder:SetPoint("LEFT", card, "LEFT", 10, 0)
    elseif card.Status then
        card.Status:ClearAllPoints()
        card.Status:SetPoint("LEFT", card, "LEFT", 10, 0)
    end

    if card.GameIconHolder then
        card.GameIconHolder:ClearAllPoints()
        card.GameIconHolder:SetPoint("RIGHT", card, "RIGHT", -39, 0)
        card.GameIconHolder:SetSize(22, 22)
        if card.GameIconHolder.Icon then
            card.GameIconHolder.Icon:SetSize(22, 22)
        end
    end

    if card.PartyButton then
        card.PartyButton:ClearAllPoints()
        card.PartyButton:SetPoint("RIGHT", card, "RIGHT", -6, 0)
        if card.PartyButton.SetSize then
            card.PartyButton:SetSize(26, 26)
        end
    end
end

local socialCardExtentCalculatorInstalled = false
local function InstallSocialCardExtentCalculator(view)
    if socialCardExtentCalculatorInstalled then return true end
    local scrollBox = view and view.ScrollBox
    local scrollView = scrollBox and type(scrollBox.GetView) == "function" and scrollBox:GetView()
    if not scrollView or type(scrollView.SetElementExtentCalculator) ~= "function" then return false end
    if type(view.CalculateTemplateExtent) ~= "function" then return false end

    scrollView:SetElementExtentCalculator(function(_, node)
        local data = node and type(node.GetData) == "function" and node:GetData()
        if data and data.isSpacer then
            return view:CalculateTemplateExtent("SocialUIScrollableSpacerTemplate")
        elseif data and data.headerText ~= nil then
            return view:CalculateTemplateExtent("SocialUIScrollableHeaderTemplate")
        else
            if not FriendListService:IsEnabled() then
                return view:CalculateTemplateExtent("FriendsListSocialCardTemplate")
            end
            local base = 34
            local reg = view.TemplateRegistrations and view.TemplateRegistrations["FriendsListSocialCardTemplate"]
            if type(TextSizeManager) == "table" then
                if reg and reg.useScaleWeightForHeight then
                    return TextSizeManager:GetScaledValueWeighted(base, reg)
                end
                return TextSizeManager:GetScaledValue(base)
            end
            return base
        end
    end)
    socialCardExtentCalculatorInstalled = true
    return true
end

local socialUIUpdateTimer = nil
local function RequestSocialUIUpdate()
    if not (SocialUIFrame and SocialUIFrame.FriendsList and SocialUIFrame.FriendsList:IsVisible()) then return end
    if socialUIUpdateTimer then return end
    socialUIUpdateTimer = C_Timer.NewTimer(0.1, function()
        socialUIUpdateTimer = nil
        FriendListService:BuildSocialUIGroups()
    end)
end

local socialEventFrame = CreateFrame("Frame")
socialEventFrame:RegisterEvent("BN_FRIEND_INFO_CHANGED")
socialEventFrame:RegisterEvent("BN_FRIEND_LIST_SIZE_CHANGED")
socialEventFrame:RegisterEvent("FRIENDLIST_UPDATE")
socialEventFrame:SetScript("OnEvent", function()
    RequestSocialUIUpdate()
end)

local function UpdateEventDiet()
    local view = SocialUIFrame and SocialUIFrame.FriendsList
    if not view or type(view.UnregisterEvent) ~= "function" then return end
    if FriendListService:IsEnabled() and FriendListService:GetSettings().groups and view:IsVisible() then
        pcall(view.UnregisterEvent, view, "BN_FRIEND_INFO_CHANGED")
    else
        pcall(view.RegisterEvent, view, "BN_FRIEND_INFO_CHANGED")
    end
end

function FriendListService:BuildSocialUIGroups()
    local view = SocialUIFrame and SocialUIFrame.FriendsList
    if not view or not view.ScrollBox then return end
    if not self:IsEnabled() then return end
    local settings = self:GetSettings()
    if not settings.groups then return end
    if type(CreateTreeDataProvider) ~= "function" then return end

    InstallSocialCardExtentCalculator(view)

    local collapsed = self:GetCollapsedTable()
    local groupBuckets = {}
    local function GetBucket(name)
        if not groupBuckets[name] then
            groupBuckets[name] = { name = name, members = {}, onlineCount = 0 }
        end
        return groupBuckets[name]
    end

    local favoritesBucket = nil
    local numBNet = BNGetNumFriends and BNGetNumFriends() or 0

    for i = 1, numBNet do
        local accountInfo = C_BattleNet.GetFriendAccountInfo(i)
        if accountInfo then
            local gameInfo = ResolveGameAccountInfo(i, accountInfo)
            local isOnline = gameInfo and gameInfo.isOnline
            local member = { friendIndex = i, accountInfo = accountInfo, gameInfo = gameInfo, isOnline = isOnline, name = accountInfo.accountName or "" }

            if accountInfo.isFavorite then
                favoritesBucket = favoritesBucket or GetBucket(FAVORITES_GROUP)
                table.insert(favoritesBucket.members, member)
                if isOnline then favoritesBucket.onlineCount = favoritesBucket.onlineCount + 1 end
            else
                local grps = self:ParseGroupsFromNote(accountInfo.note)
                local hasCustomGroup = false
                for g in pairs(grps) do
                    hasCustomGroup = true
                    local b = GetBucket(g)
                    table.insert(b.members, member)
                    if isOnline then b.onlineCount = b.onlineCount + 1 end
                end

                if not hasCustomGroup then
                    local b = GetBucket(DEFAULT_GROUP_UNGROUPED)
                    table.insert(b.members, member)
                    if isOnline then b.onlineCount = b.onlineCount + 1 end
                end
            end
        end
    end

    local sortedBuckets = {}
    if favoritesBucket and #favoritesBucket.members > 0 then
        table.insert(sortedBuckets, favoritesBucket)
    end

    local customBuckets = {}
    for name, b in pairs(groupBuckets) do
        if name ~= FAVORITES_GROUP and name ~= DEFAULT_GROUP_UNGROUPED then
            table.insert(customBuckets, b)
        end
    end
    table.sort(customBuckets, function(a, b) return a.name < b.name end)
    for _, b in ipairs(customBuckets) do
        table.insert(sortedBuckets, b)
    end

    if groupBuckets[DEFAULT_GROUP_UNGROUPED] and #groupBuckets[DEFAULT_GROUP_UNGROUPED].members > 0 then
        table.insert(sortedBuckets, groupBuckets[DEFAULT_GROUP_UNGROUPED])
    end

    local function GetMemberPriority(m)
        local gameInfo = m.gameInfo or (m.accountInfo and m.accountInfo.gameAccountInfo)
        if not (gameInfo and gameInfo.isOnline) then
            return 3
        end
        if gameInfo.clientProgram == BNET_CLIENT_WOW then
            return 1
        end
        return 2
    end

    for _, b in ipairs(sortedBuckets) do
        table.sort(b.members, function(m1, m2)
            local p1 = GetMemberPriority(m1)
            local p2 = GetMemberPriority(m2)
            if p1 ~= p2 then
                return p1 < p2
            end
            local name1 = (m1.name or ""):lower()
            local name2 = (m2.name or ""):lower()
            return name1 < name2
        end)
    end

    local provider = CreateTreeDataProvider()
    local isFirst = true

    for _, b in ipairs(sortedBuckets) do
        if #b.members > 0 then
            if not isFirst then
                provider:Insert({ isSpacer = true })
            end
            isFirst = false

            local countStr = string.format("%d/%d", b.onlineCount, #b.members)
            local groupName = b.name
            local headerNode = provider:Insert({
                headerText = string.format("%s %s", groupName, countStr),
                groupName = groupName,
                headerType = groupName,
            })

            local isCollapsed = collapsed[groupName] == true
            headerNode:SetCollapsed(isCollapsed, false, true)

            headerNode:Insert({ isSpacer = true })

            for _, m in ipairs(b.members) do
                headerNode:Insert({
                    id = m.friendIndex,
                    friendIndex = m.friendIndex,
                    accountInfo = m.accountInfo,
                    buttonType = FRIENDS_BUTTON_TYPE_BNET or 1,
                })
            end
        end
    end

    isUpdatingSocialUI = true
    view.ScrollBox:SetDataProvider(provider, ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition)
    isUpdatingSocialUI = false

    if type(view.ScrollBox.ForEachFrame) == "function" then
        view.ScrollBox:ForEachFrame(function(frame)
            if frame.ButtonText and not frame.FriendName then
                local text = frame.ButtonText or frame.HeaderText or frame.Text
                if text and text.GetFont and not frame.aikoOriginalFontSize then
                    local fPath, fSize, fFlags = text:GetFont()
                    if fSize and fSize > 10 then
                        frame.aikoOriginalFontSize = fSize
                        text:SetFont(fPath, math.floor(fSize - 1), fFlags)
                    end
                end
            end
        end)
    end
end

local function FormatSocialHeader(header)
    if not header then return end
    local text = header.ButtonText or header.HeaderText or header.Text
    if text and text.GetFont then
        if not header.aikoOriginalFontSize then
            local fPath, fSize, fFlags = text:GetFont()
            if fSize and fSize > 10 then
                header.aikoOriginalFontSize = fSize
                text:SetFont(fPath, math.floor(fSize - 1), fFlags)
            end
        end
    end
end

function FriendListService:InitSocialUI()
    if self.socialUIInitialized then
        UpdateEventDiet()
        self:RefreshAll()
        return
    end

    if SocialUIScrollableHeaderMixin and SocialUIScrollableHeaderMixin.Initialize then
        hooksecurefunc(SocialUIScrollableHeaderMixin, "Initialize", function(header)
            if FriendListService:IsEnabled() then
                FormatSocialHeader(header)
            end
        end)
    end

    if FriendsListSocialCardMixin and FriendsListSocialCardMixin.InitializeDisplay then
        hooksecurefunc(FriendsListSocialCardMixin, "InitializeDisplay", function(card)
            FriendListService:FormatSocialCard(card)
            FriendListService:ApplySocialCardFaction(card)
        end)
    end

    local view = SocialUIFrame and SocialUIFrame.FriendsList
    if view and view.Refresh then
        InstallSocialCardExtentCalculator(view)

        if view.SaveHeaderCollapsedState then
            hooksecurefunc(view, "SaveHeaderCollapsedState", function(selfView, headerType, isCollapsed)
                if headerType and type(headerType) == "string" then
                    local coll = FriendListService:GetCollapsedTable()
                    coll[headerType] = isCollapsed
                end
            end)
        end

        hooksecurefunc(view, "Refresh", function()
            if isUpdatingSocialUI then return end
            if not FriendListService:IsEnabled() then return end
            local s = FriendListService:GetSettings()
            if not s.groups then return end
            C_Timer.After(0, function()
                if SocialUIFrame and SocialUIFrame.FriendsList and SocialUIFrame.FriendsList:IsVisible() then
                    FriendListService:BuildSocialUIGroups()
                end
            end)
        end)

        view:HookScript("OnShow", function()
            UpdateEventDiet()
            if not FriendListService:IsEnabled() then return end
            local s = FriendListService:GetSettings()
            if not s.groups then return end
            C_Timer.After(0, function()
                if SocialUIFrame and SocialUIFrame.FriendsList and SocialUIFrame.FriendsList:IsVisible() then
                    FriendListService:BuildSocialUIGroups()
                end
            end)
        end)
        view:HookScript("OnHide", UpdateEventDiet)

        self.socialUIInitialized = true
    end
end

--------------------------------------------------------------------------------
-- Legacy FriendsListFrame Support (Clients without SocialUIFrame)
--------------------------------------------------------------------------------

function FriendListService:InitLegacyView()
    if not FriendsListFrame or not FriendsListFrame.ScrollBox then return end
    if self.legacyViewInitialized then return end

    local view = CreateScrollBoxListLinearView()
    view:SetElementFactory(function(factory, elementData)
        local buttonType = elementData.buttonType
        if buttonType == FRIENDS_BUTTON_TYPE_DIVIDER then
            factory("AikoFriendDividerTemplate", function(button, data)
                FriendListService:UpdateLegacyDivider(button, data)
            end)
        elseif buttonType == FRIENDS_BUTTON_TYPE_INVITE_HEADER then
            factory("FriendsPendingInviteHeaderButtonTemplate", FriendsPendingInviteHeaderButton_Init or FriendsFrame_UpdateFriendInviteHeaderButton)
        elseif buttonType == FRIENDS_BUTTON_TYPE_INVITE then
            factory("FriendsFrameFriendInviteTemplate", FriendsFrame_UpdateFriendInviteButton)
        elseif buttonType == FRIENDS_BUTTON_TYPE_BNET or buttonType == FRIENDS_BUTTON_TYPE_WOW then
            factory("FriendsListButtonTemplate", function(button, data)
                FriendListService:UpdateLegacyFriendButton(button, data)
            end)
        end
    end)

    ScrollUtil.InitScrollBoxListWithScrollBar(FriendsListFrame.ScrollBox, FriendsListFrame.ScrollBar, view)
    self.legacyViewInitialized = true
end

function FriendListService:UpdateLegacyDivider(button, elementData)
    if not button then return end
    local groupName = elementData.groupName or ""
    button.groupName = groupName

    if button.name then button.name:SetText(groupName) end
    if button.info then
        if elementData.onlineCount and elementData.totalCount then
            button.info:SetText(string.format("%d / %d", elementData.onlineCount, elementData.totalCount))
        elseif elementData.totalCount then
            button.info:SetText(tostring(elementData.totalCount))
        else
            button.info:SetText("")
        end
    end

    local collapsed = self:GetCollapsedTable()
    local isCollapsed = collapsed[groupName] == true

    if button.arrow then
        if isCollapsed then
            if not (button.arrow.SetAtlas and button.arrow:SetAtlas("Campaign_HeaderIcon_Closed")) then
                button.arrow:SetTexture("Interface\\Buttons\\UI-PlusButton-UP")
            end
        else
            if not (button.arrow.SetAtlas and button.arrow:SetAtlas("Campaign_HeaderIcon_Open")) then
                button.arrow:SetTexture("Interface\\Buttons\\UI-MinusButton-UP")
            end
        end
    end

    button:SetScript("OnClick", function(selfButton)
        if not selfButton.groupName or selfButton.groupName == "" then return end
        local coll = FriendListService:GetCollapsedTable()
        coll[selfButton.groupName] = not coll[selfButton.groupName]
        if FriendsList_Update then FriendsList_Update() end
    end)
end

function FriendListService:ApplyLegacyFactionColor(button)
    if not button or not button.background then return end
    local s = self:GetSettings()
    if not s.factionColors then return end

    local faction = nil
    if button.buttonType == FRIENDS_BUTTON_TYPE_BNET then
        local accountInfo = C_BattleNet.GetFriendAccountInfo(button.id)
        local game = accountInfo and accountInfo.gameAccountInfo
        if game and game.isOnline and game.clientProgram == BNET_CLIENT_WOW then
            faction = game.factionName
        end
    elseif button.buttonType == FRIENDS_BUTTON_TYPE_WOW then
        local friendInfo = C_FriendList.GetFriendInfoByIndex(button.id)
        if friendInfo and friendInfo.connected then
            faction = UnitFactionGroup("player")
        end
    end

    if faction == "Horde" then
        button.background:SetColorTexture(FACTION_COLOR_HORDE.r, FACTION_COLOR_HORDE.g, FACTION_COLOR_HORDE.b, FACTION_COLOR_HORDE.a)
    elseif faction == "Alliance" then
        button.background:SetColorTexture(FACTION_COLOR_ALLIANCE.r, FACTION_COLOR_ALLIANCE.g, FACTION_COLOR_ALLIANCE.b, FACTION_COLOR_ALLIANCE.a)
    end
end

function FriendListService:UpdateLegacyFriendButton(button, elementData)
    if not button then return end
    button.buttonType = elementData.buttonType
    button.id = elementData.id

    if FriendsFrame_UpdateFriendButton then
        FriendsFrame_UpdateFriendButton(button)
    end

    self:ApplyLegacyFactionColor(button)
end

function FriendListService:BuildLegacyGroupedList()
    if not FriendsListFrame or not FriendsListFrame.ScrollBox then return end
    local settings = self:GetSettings()
    if not settings.groups then return end

    local collapsed = self:GetCollapsedTable()
    local groupMap = {}
    local function GetOrCreateGroup(name)
        if not groupMap[name] then
            groupMap[name] = { name = name, members = {}, onlineCount = 0 }
        end
        return groupMap[name]
    end

    local favoritesGroup = nil
    local numBNet = BNGetNumFriends and BNGetNumFriends() or 0
    for i = 1, numBNet do
        local acc = C_BattleNet.GetFriendAccountInfo(i)
        if acc then
            local isOnline = acc.gameAccountInfo and acc.gameAccountInfo.isOnline
            local member = { buttonType = FRIENDS_BUTTON_TYPE_BNET, id = i, online = isOnline, name = acc.accountName or "" }

            if acc.isFavorite then
                favoritesGroup = favoritesGroup or GetOrCreateGroup(FAVORITES_GROUP)
                table.insert(favoritesGroup.members, member)
                if isOnline then favoritesGroup.onlineCount = favoritesGroup.onlineCount + 1 end
            else
                local grps = self:ParseGroupsFromNote(acc.note)
                local hasCustomGroup = false
                for g in pairs(grps) do
                    hasCustomGroup = true
                    local grp = GetOrCreateGroup(g)
                    table.insert(grp.members, member)
                    if isOnline then grp.onlineCount = grp.onlineCount + 1 end
                end
                if not hasCustomGroup then
                    local grp = GetOrCreateGroup(DEFAULT_GROUP_UNGROUPED)
                    table.insert(grp.members, member)
                    if isOnline then grp.onlineCount = grp.onlineCount + 1 end
                end
            end
        end
    end

    local sortedGroups = {}
    if favoritesGroup and #favoritesGroup.members > 0 then table.insert(sortedGroups, favoritesGroup) end

    local customGroups = {}
    for name, grp in pairs(groupMap) do
        if name ~= FAVORITES_GROUP and name ~= DEFAULT_GROUP_UNGROUPED then
            table.insert(customGroups, grp)
        end
    end
    table.sort(customGroups, function(a, b) return a.name < b.name end)
    for _, grp in ipairs(customGroups) do table.insert(sortedGroups, grp) end

    if groupMap[DEFAULT_GROUP_UNGROUPED] and #groupMap[DEFAULT_GROUP_UNGROUPED].members > 0 then
        table.insert(sortedGroups, groupMap[DEFAULT_GROUP_UNGROUPED])
    end

    for _, grp in ipairs(sortedGroups) do
        table.sort(grp.members, function(a, b)
            if a.online ~= b.online then return a.online == true end
            return (a.name or "") < (b.name or "")
        end)
    end

    local dataProvider = CreateDataProvider()
    local numInvites = BNGetNumFriendInvites and BNGetNumFriendInvites() or 0
    if numInvites > 0 then
        dataProvider:Insert({ buttonType = FRIENDS_BUTTON_TYPE_INVITE_HEADER })
        for i = 1, numInvites do dataProvider:Insert({ buttonType = FRIENDS_BUTTON_TYPE_INVITE, id = i }) end
    end

    for _, grp in ipairs(sortedGroups) do
        if #grp.members > 0 then
            dataProvider:Insert({
                buttonType = FRIENDS_BUTTON_TYPE_DIVIDER,
                groupName = grp.name,
                onlineCount = grp.onlineCount,
                totalCount = #grp.members,
            })
            if not collapsed[grp.name] then
                for _, m in ipairs(grp.members) do
                    dataProvider:Insert({ buttonType = m.buttonType, id = m.id })
                end
            end
        end
    end

    FriendsListFrame.ScrollBox:SetDataProvider(dataProvider, true)
end

--------------------------------------------------------------------------------
-- Popups and Menus
--------------------------------------------------------------------------------

function FriendListService:InitPopups()
    if StaticPopupDialogs["AIKO_QOL_NEW_FRIEND_GROUP"] then return end
    StaticPopupDialogs["AIKO_QOL_NEW_FRIEND_GROUP"] = {
        text = POPUP_PROMPT,
        button1 = ACCEPT,
        button2 = CANCEL,
        hasEditBox = true,
        maxLetters = 24,
        OnAccept = function(dialog, data)
            local text = dialog.editBox:GetText()
            if text and text:match("%S") and data then
                FriendListService:AddFriendToGroup(data.isBNet, data.id, text:match("^%s*(.-)%s*$"))
            end
        end,
        EditBoxOnEnterPressed = function(editBox, data)
            local text = editBox:GetText()
            if text and text:match("%S") and data then
                FriendListService:AddFriendToGroup(data.isBNet, data.id, text:match("^%s*(.-)%s*$"))
            end
            editBox:GetParent():Hide()
        end,
        EditBoxOnEscapePressed = function(editBox)
            editBox:GetParent():Hide()
        end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
    }
end

function FriendListService:InitMenu()
    if not Menu or not Menu.ModifyMenu then return end

    local function OnAddGroupMenu(ownerRegion, rootDescription, contextData)
        if not FriendListService:IsEnabled() then return end
        local settings = FriendListService:GetSettings()
        if not settings.groups then return end
        if not contextData then return end

        local bnetID = contextData.bnetIDAccount
        local charName = contextData.name
        if not bnetID and not charName then return end

        local isBNet = bnetID ~= nil
        local targetID = isBNet and bnetID or charName
        local rawNote = FriendListService:GetRawNote(isBNet, targetID)
        local currentGroups = FriendListService:ParseGroupsFromNote(rawNote)

        local submenu = rootDescription:CreateButton(MENU_TITLE_GROUP)
        local allGroups = FriendListService:GetAllKnownGroups()

        for _, grp in ipairs(allGroups) do
            local isChecked = currentGroups[grp] == true
            submenu:CreateCheckbox(grp, function()
                return isChecked
            end, function()
                if isChecked then
                    FriendListService:RemoveFriendFromGroup(isBNet, targetID, grp)
                else
                    FriendListService:AddFriendToGroup(isBNet, targetID, grp)
                end
            end)
        end

        submenu:CreateDivider()
        submenu:CreateButton(MENU_NEW_GROUP, function()
            StaticPopup_Show("AIKO_QOL_NEW_FRIEND_GROUP", nil, nil, { isBNet = isBNet, id = targetID })
        end)
    end

    Menu.ModifyMenu("MENU_UNIT_BN_FRIEND", OnAddGroupMenu)
    Menu.ModifyMenu("MENU_UNIT_BN_FRIEND_OFFLINE", OnAddGroupMenu)
    Menu.ModifyMenu("MENU_UNIT_FRIEND", OnAddGroupMenu)
    Menu.ModifyMenu("MENU_UNIT_FRIEND_OFFLINE", OnAddGroupMenu)
end

function FriendListService:Init()
    if self.initialized then return end

    self:InitPopups()
    self:InitMenu()

    -- 12.1+ SocialUIFrame Support
    self:InitSocialUI()

    -- Legacy FriendsListFrame Support
    if FriendsFrame_UpdateFriendButton then
        hooksecurefunc("FriendsFrame_UpdateFriendButton", function(button)
            if not self:IsEnabled() then return end
            self:ApplyLegacyFactionColor(button)
        end)
    end

    if FriendsList_Update then
        hooksecurefunc("FriendsList_Update", function()
            if isUpdatingList then return end
            if not self:IsEnabled() then return end

            self:InitLegacyView()

            isUpdatingList = true
            self:BuildLegacyGroupedList()
            isUpdatingList = false
        end)
    end

    self.initialized = true
end

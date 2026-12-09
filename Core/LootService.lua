local addonName, ns = ...

if not ns.isForever and not ns.IsDev then
    return
end

ns.Core = ns.Core or {}
local LootService = {}
ns.Core.LootService = LootService

local QUALITY_HEX_MAP = {
    ["1eff00"] = 2, -- Uncommon
    ["0070dd"] = 3, -- Rare
    ["a335ee"] = 4, -- Epic
    ["ff8000"] = 5, -- Legendary
}

local function CanAccess(val)
    if not val then return false end
    if canaccessvalue and not canaccessvalue(val) then return false end
    if issecretvalue and issecretvalue(val) then return false end
    return true
end

-- =========================================================================
-- CONFIG & STATE
-- =========================================================================
function LootService:GetProfile()
    local profile = ns.Core.Repository and ns.Core.Repository:GetProfile()
    return profile and profile.modules and profile.modules.loot
end

function LootService:IsEnabled()
    local p = self:GetProfile()
    return p and p.enabled and true or false
end

function LootService:GetMinQuality()
    local p = self:GetProfile()
    return p and tonumber(p.minQuality) or 3 -- 2: Uncommon, 3: Rare, 4: Epic
end

function LootService:GetDirection()
    local p = self:GetProfile()
    return (p and p.direction == "DOWN") and "DOWN" or "UP"
end

function LootService:GetWidth()
    local p = self:GetProfile()
    local w = p and tonumber(p.width)
    return (w and w >= 180 and w <= 360) and w or 240
end

function LootService:GetAnchorCoords()
    local p = self:GetProfile()
    local x = p and tonumber(p.anchorX) or 350
    local y = p and tonumber(p.anchorY) or 0
    return x, y
end

-- =========================================================================
-- ANCHOR INTERFACE (Delegated to LootToastView)
-- =========================================================================
function LootService:ToggleAnchor()
    if ns.UI.LootToastView then
        return ns.UI.LootToastView:ToggleAnchor()
    end
    return false
end

function LootService:LockAnchor()
    if ns.UI.LootToastView then
        return ns.UI.LootToastView:LockAnchor()
    end
    return false
end

function LootService:IsAnchorUnlocked()
    if ns.UI.LootToastView then
        return ns.UI.LootToastView:IsAnchorUnlocked()
    end
    return false
end

-- =========================================================================
-- TOAST SPAWN & DEDUPLICATION
-- =========================================================================
local recentDedupe = {}

function LootService:SpawnToast(winnerName, playerClass, itemLink, rollType, rollNumber)
    if not self:IsEnabled() then return end
    if not CanAccess(winnerName) or not CanAccess(itemLink) then return end
    if type(itemLink) ~= "string" or type(winnerName) ~= "string" then return end

    local itemID = tonumber(itemLink:match("item:(%d+)"))
    local quality = tonumber(itemLink:match("|cnIQ(%d):"))
    if not quality and C_Item and C_Item.GetItemQualityByID and itemID then
        local q = C_Item.GetItemQualityByID(itemID)
        if q and q > 0 then quality = q end
    end
    if not quality then
        local _, _, q = C_Item.GetItemInfo(itemLink)
        if q and q > 0 then quality = q end
    end
    if not quality then
        local rawHex = itemLink:match("|c[fF][fF](%x%x%x%x%x%x)")
        if rawHex then
            quality = QUALITY_HEX_MAP[rawHex:lower()]
        end
    end
    quality = tonumber(quality) or 1

    if quality < self:GetMinQuality() then
        return
    end

    -- Deduplicate identical wins within 2.5s and purge stale entries
    local key = tostring(itemLink) .. ":" .. tostring(winnerName)
    local now = GetTime()
    for k, ts in pairs(recentDedupe) do
        if now - ts >= 2.5 then
            recentDedupe[k] = nil
        end
    end
    if recentDedupe[key] then
        return
    end
    recentDedupe[key] = now

    if ns.UI.LootToastView then
        ns.UI.LootToastView:Spawn(winnerName, playerClass, itemLink, quality, rollType, rollNumber)
    end
end

-- =========================================================================
-- LOOT ROLL LISTENERS (CHAT_MSG_LOOT & PLAYER_REGEN_DISABLED)
-- =========================================================================
local function StripLootPrefix(str)
    if not str or type(str) ~= "string" then return "" end
    str = str:gsub("|HlootHistory:[^|]*|h.-|h:?%s*", "")
    str = str:gsub("^%[Loot%]:%s*", "")
    str = str:gsub("^%[Добыча%]:%s*", "")
    return str
end

local function Invert(fmt)
    if not fmt or type(fmt) ~= "string" then return nil end
    local p = StripLootPrefix(fmt)
    p = p:gsub("[%(%)%.%+%-%*%?%[%^%$]", "%%%1")
    p = p:gsub("%%%d%$s", "(.-)")
    p = p:gsub("%%%d%$d", "(%%d+)")
    p = p:gsub("%%s", "(.-)")
    p = p:gsub("%%d", "(%%d+)")
    return "^" .. p
end

local patterns = nil
local function GetLootPatterns()
    if patterns then return patterns end
    patterns = {
        lootOther   = Invert(_G.LOOT_ITEM),
        lootOtherM  = Invert(_G.LOOT_ITEM_MULTIPLE),
        lootSelf    = Invert(_G.LOOT_ITEM_SELF),
        lootSelfM   = Invert(_G.LOOT_ITEM_SELF_MULTIPLE),
        rollOther   = Invert(_G.LOOT_ROLL_WON),
        rollSelf    = Invert(_G.LOOT_ROLL_YOU_WON),
    }
    return patterns
end

local pendingRolls = {}
local selfSelectedRolls = {}

local function GetFirstWord(name)
    return name and name:match("^([^%s%-]+)") or name
end

local function ParseRollType(str)
    if not str or type(str) ~= "string" then return 0 end
    local lower = str:lower()
    if lower:find("need") or str:find("Нужн") or lower:find("нужн") then
        return 1
    elseif lower:find("greed") or str:find("Не откажусь") or lower:find("не откажусь") then
        return 2
    elseif lower:find("disenchant") or str:find("Распыл") or lower:find("распыл") then
        return 3
    end
    return 0
end

local function CleanupExpiredRolls()
    local now = GetTime()
    for itemKey, players in pairs(pendingRolls) do
        for name, data in pairs(players) do
            if now - data.time > 60 then
                players[name] = nil
            end
        end
        if not next(players) then
            pendingRolls[itemKey] = nil
        end
    end
    for itemKey, data in pairs(selfSelectedRolls) do
        if now - data.time > 60 then
            selfSelectedRolls[itemKey] = nil
        end
    end
end

local function CleanPlayerName(name)
    if not name or type(name) ~= "string" then return "" end
    name = name:gsub("|Hplayer:[^|]*|h%[?([^%]|]*)%]?|h", "%1")
    name = name:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    name = name:gsub("[%[%]]", "")
    name = name:gsub("%s*%+%s*Role Bonus%.?$", "")
    name = name:gsub("^%s+", ""):gsub("%s+$", ""):gsub("%.$", "")
    name = name:match("^([^-]+)") or name
    if name == "You" or name == "Вы" or name == "вы" or (_G.YOU and name == _G.YOU) then
        name = UnitName("player") or name
    end
    return name
end

local function ParseActiveRoll(clean)
    -- enUS: Need/Greed/Disenchant/Transmog Roll - 91 for [Item] by Player (+ Role Bonus)
    local rTypeStr, rNum, rName = clean:match("^(%a+)%s+Roll%s*%-%s*(%d+)%s+for%s+.-%s+by%s+(.+)")
    if rTypeStr then return rTypeStr, rNum, rName end

    -- enUS legacy: Player has rolled Need - 91 for [Item]
    rName, rTypeStr, rNum = clean:match("^(.+)%s+has rolled%s+(%a+)%s*%-%s*(%d+)%s+for")
    if rTypeStr then return rTypeStr, rNum, rName end

    -- ruRU Need / Greed: разыгрывается предмет "[Item]". Результат броска "Мне это нужно" у игрока Name: 32.
    rTypeStr, rName, rNum = clean:match('Результат броска%s+"(.-)"%s+у игрока%s+(.-):%s*(%d+)')
    if rTypeStr then return rTypeStr, rNum, rName end

    -- ruRU Transmog: разыгрывается предмет "[Item]". Результат броска у игрока Name: 32
    rName, rNum = clean:match("Результат броска%s+у игрока%s+(.-):%s*(%d+)")
    if rName then return "", rNum, rName end

    -- ruRU Disenchant / Role Bonus: Результат броска Name ("Распылить" / "Нужно") за предмет [Item]: 32...
    rName, rTypeStr, rNum = clean:match('^Результат броска%s+(.-)%s+%("(.-)"%)%s+за предмет%s+.-:%s*(%d+)')
    if rTypeStr then return rTypeStr, rNum, rName end

    return nil
end

local function FindDeclinedPendingRoll(rolls, winner)
    if not rolls or not winner then return nil, nil end

    local shortWinner = GetFirstWord(winner)
    for rollName, data in pairs(rolls) do
        if GetFirstWord(rollName) == shortWinner then
            return data, rollName
        end
    end

    if not DeclineName or not GetNumDeclensionSets then return nil, nil end
    local sex = UnitSex(winner)
    local sexes = sex and { sex } or { 2, 3 }
    for _, s in ipairs(sexes) do
        local numSets = GetNumDeclensionSets(winner, s) or 0
        for declensionSet = 1, numSets do
            local g, d, a, i, p = DeclineName(winner, s, declensionSet)
            for _, declined in ipairs({ g, d, a, i, p }) do
                if declined then
                    if rolls[declined] then
                        return rolls[declined], declined
                    end
                    for rollName, data in pairs(rolls) do
                        if GetFirstWord(rollName) == declined then
                            return data, rollName
                        end
                    end
                end
            end
        end
    end
    return nil, nil
end

function LootService:InitListeners()
    if self.listenersInitialized then return end
    self.listenersInitialized = true

    local frame = CreateFrame("Frame")
    frame:RegisterEvent("CHAT_MSG_LOOT")
    frame:RegisterEvent("PLAYER_REGEN_DISABLED")

    frame:SetScript("OnEvent", function(_, event, msg)
        if event == "PLAYER_REGEN_DISABLED" then
            LootService:LockAnchor()
            return
        end

        if not LootService:IsEnabled() then return end
        if event ~= "CHAT_MSG_LOOT" or not msg or not CanAccess(msg) then return end

        local itemLink = msg:match("(|c.-|Hitem:[^|]+|h%[[^%]]+%]%|h|r)")
            or msg:match("(|Hitem:[^|]+|h%[[^%]]+%]%|h)")
        if not itemLink or not CanAccess(itemLink) then return end

        local clean = StripLootPrefix(msg)
        CleanupExpiredRolls()

        local itemID = tonumber(itemLink:match("item:(%d+)"))
        local key = itemID or itemLink:match("%[(.-)%]") or itemLink
        local playerShort = UnitName("player")

        -- 0a. Intercept active roll lines
        local rTypeStr, rNum, rName = ParseActiveRoll(clean)
        if rTypeStr and rNum and rName then
            local cleanName = CleanPlayerName(rName)
            if cleanName ~= "" then
                pendingRolls[key] = pendingRolls[key] or {}
                pendingRolls[key][cleanName] = {
                    rollType = ParseRollType(rTypeStr),
                    rollNum = tonumber(rNum),
                    time = GetTime()
                }
            end
            return
        end

        -- 0b. Intercept player roll selection lines
        if clean:find("You have selected") or clean:find("Вы сказали:") or clean:find("Вы выбрали") then
            local rType = ParseRollType(clean)
            if rType > 0 then
                selfSelectedRolls[key] = { rollType = rType, time = GetTime() }
            end
            return
        end

        local p = GetLootPatterns()
        local winner = nil
        local isRoll = false
        local isSelf = false

        -- 1. Roll won by player (standard + NO_SPAM)
        if (p.rollSelf and clean:match(p.rollSelf))
            or clean:match("^You%s+%(.-%)%s+Won:")
            or clean:find("^You have won")
            or clean:find("^You won")
            or clean:find("^вы выиграли")
            or clean:find("^Вы выиграли")
            or clean:find("^вы выигрываете")
            or clean:find("^Вы выигрываете")
        then
            winner = playerShort
            isRoll = true
            isSelf = true
        -- 2. Roll won by another player (NO_SPAM + standard)
        elseif clean:match("^(.-)%s+%([^%)]+%)%s+Won:") then
            winner = clean:match("^(.-)%s+%([^%)]+%)%s+Won:")
            isRoll = true
        elseif p.rollOther and clean:match(p.rollOther) then
            winner = clean:match(p.rollOther)
            isRoll = true
        elseif clean:match("^(.-)%s+[Ww]on:") then
            winner = clean:match("^(.-)%s+[Ww]on:")
            isRoll = true
        elseif clean:match("^(.-)%s+выигрывает предмет%s+") then
            winner = clean:match("^(.-)%s+выигрывает предмет%s+")
            isRoll = true
        elseif clean:find("побеждает в розыгрыше") then
            winner = clean:match("^(.-)%s+побеждает в розыгрыше")
            isRoll = true
        -- 3. Direct loot by player
        elseif (p.lootSelf and clean:match(p.lootSelf))
            or (p.lootSelfM and clean:match(p.lootSelfM))
            or clean:find("^You receive loot")
            or clean:find("^Ваша добыча")
            or clean:find("^Вы получаете добычу")
        then
            winner = playerShort
            isSelf = true
        -- 4. Direct loot by another player
        elseif p.lootOther and clean:match(p.lootOther) then
            winner = clean:match(p.lootOther)
        elseif p.lootOtherM and clean:match(p.lootOtherM) then
            winner = clean:match(p.lootOtherM)
        elseif clean:find("receives loot") then
            winner = clean:match("^(.-)%s+receives loot")
        elseif clean:find("получает добычу") then
            winner = clean:match("^(.-)%s+получает добычу")
        end

        if not winner or not CanAccess(winner) then return end
        winner = CleanPlayerName(winner)
        if winner == "" then return end

        local textWithoutLink = clean:gsub("|c.-|Hitem:[^|]+|h%[[^%]]+%]%|h|r", "")
            :gsub("|Hitem:[^|]+|h%[[^%]]+%]%|h", "")
        local rollType = 0
        local rollNum = tonumber(textWithoutLink:match("%([^%)]*(%d+)[^%)]*%)"))

        if isRoll then
            local matchedKey = winner
            local cached = pendingRolls[key] and pendingRolls[key][winner]

            if not cached and pendingRolls[key] then
                cached, matchedKey = FindDeclinedPendingRoll(pendingRolls[key], winner)
            end

            if cached then
                rollType = cached.rollType
                rollNum = cached.rollNum
                pendingRolls[key][matchedKey] = nil
            else
                rollType = ParseRollType(textWithoutLink)
                if rollType == 0 and isSelf and selfSelectedRolls[key] then
                    rollType = selfSelectedRolls[key].rollType
                end
            end
            if isSelf then
                selfSelectedRolls[key] = nil
            end
        end

        local shortName = GetFirstWord(winner) or winner
        local playerClass = isSelf and select(2, UnitClass("player"))
            or select(2, UnitClass(winner))
            or (shortName ~= winner and select(2, UnitClass(shortName)) or nil)
        LootService:SpawnToast(winner, playerClass, itemLink, rollType, rollNum)
    end)
    self.eventFrame = frame
end

-- =========================================================================
-- TEST GENERATOR
-- =========================================================================
local testItems = {
    { id = 19019, name = "Thunderfury, Blessed Blade of the Windseeker", q = 5 },
    { id = 16832, name = "Bloodfang Hood", q = 4 },
    { id = 13386, name = "Archivist Cape", q = 3 },
    { id = 14562, name = "Warmonger's Belt", q = 2 },
}

local testPlayers = {
    { name = "Aiko", class = "ROGUE" },
    { name = "Khadgar", class = "MAGE" },
    { name = "Varian", class = "WARRIOR" },
    { name = "Thrall", class = "SHAMAN" },
    { name = "Anduin", class = "PRIEST" },
    { name = "Malfurion", class = "DRUID" },
}

function LootService:SpawnTestToast()
    local item = testItems[math.random(1, #testItems)]
    local player = testPlayers[math.random(1, #testPlayers)]
    local rNum = math.random(40, 100)
    local isSelf = math.random() > 0.5

    -- Passes authentic WoW Forever chat string into the event handler
    local realChatLine
    if isSelf then
        realChatLine = string.format("You have won: |cnIQ%d:|Hitem:%d::::::::43:1488::1::1:28:5245:::::|h[%s]|h|r (%d)",
            item.q, item.id, item.name, rNum)
    else
        realChatLine = string.format("|HlootHistory:1|h[Loot]|h: %s won: |cnIQ%d:|Hitem:%d::::::::43:1488::1::1:28:5245:::::|h[%s]|h|r (Need - %d)",
            player.name, item.q, item.id, item.name, rNum)
    end

    if self.eventFrame then
        local onEvent = self.eventFrame:GetScript("OnEvent")
        if onEvent then
            onEvent(self.eventFrame, "CHAT_MSG_LOOT", realChatLine)
            return
        end
    end

    local fakeLink = string.format("|cnIQ%d:|Hitem:%d::::::::43:1488::1::1:28:5245:::::|h[%s]|h|r",
        item.q, item.id, item.name)
    self:SpawnToast(player.name, player.class, fakeLink, 1, rNum)
end

-- =========================================================================
-- LIFECYCLE
-- =========================================================================
function LootService:Init()
    if ns.UI.LootToastView then
        ns.UI.LootToastView:Init()
    end
    self:InitListeners()
end

function LootService:Update()
    if ns.UI.LootToastView then
        ns.UI.LootToastView:Update()
    end
end

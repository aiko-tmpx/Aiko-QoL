local addonName, ns = ...

if not ns.isForever and not ns.IsDev then
    return
end

ns.UI = ns.UI or {}
local FriendListView = {}
ns.UI.FriendListView = FriendListView

local L = ns.L or {}

local isUpdatingSocialUI = false
local socialCardExtentCalculatorInstalled = false
local socialUIUpdateTimer = nil
local socialEventFrame = nil

local function GetService()
    return ns.Core and ns.Core.FriendListService
end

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

local function ShrinkHeaderFont(frame)
    if not frame then return end
    local text = frame.ButtonText or frame.HeaderText or frame.Text
    if text and text.GetFont and not frame.aikoOriginalFontSize then
        local fPath, fSize, fFlags = text:GetFont()
        if fSize and fSize > 10 then
            frame.aikoOriginalFontSize = fSize
            text:SetFont(fPath, math.floor(fSize - 1), fFlags)
        end
    end
end

-- =========================================================================
-- 12.1+ MODERN SOCIAL UI (SocialUIFrame.FriendsList)
-- =========================================================================

function FriendListView:ApplySocialCardFaction(card)
    local svc = GetService()
    if not svc or not svc:IsEnabled() or not card or not card.Background then return end

    local s = svc:GetSettings()
    if not s.factionColors and not s.compact then return end

    local node = card.GetElementData and card:GetElementData()
    local data = node and (type(node.GetData) == "function" and node:GetData() or node)
    local accountInfo = data and data.accountInfo
    local gameInfo = svc:ResolveGameAccountInfo(data and data.friendIndex, accountInfo)

    if gameInfo and gameInfo.isOnline then
        local faction = gameInfo.factionName
        if s.factionColors and faction == "Horde" then
            ApplyGradientTexture(card.Background, 0.72, 0.10, 0.10, 0.45, 0.15)
        elseif s.factionColors and faction == "Alliance" then
            ApplyGradientTexture(card.Background, 0.06, 0.35, 0.82, 0.45, 0.15)
        elseif s.compact then
            ApplyGradientTexture(card.Background, 0x15 / 255, 0x1c / 255, 0x26 / 255, 0.90, 0.55)
        end
    elseif s.compact then
        ApplyGradientTexture(card.Background, 0.06, 0.06, 0.07, 0.60, 0.25)
    end
end

function FriendListView:FormatSocialCard(card)
    local svc = GetService()
    if not svc or not svc:IsEnabled() or not card then return end
    local s = svc:GetSettings()
    if not s.compact then return end

    local node = card.GetElementData and card:GetElementData()
    local data = node and (type(node.GetData) == "function" and node:GetData() or node)
    local accountInfo = data and data.accountInfo
    if not accountInfo then return end

    local gameInfo = svc:ResolveGameAccountInfo(data.friendIndex, accountInfo)
    local friendName = accountInfo.accountName or ""
    local charName = gameInfo and gameInfo.characterName
    local classColorStr = svc:GetClassColorString(gameInfo and gameInfo.className)

    local isOnline = gameInfo and gameInfo.isOnline
    local isInWoW = isOnline and gameInfo.clientProgram == BNET_CLIENT_WOW

    local topText
    if isInWoW then
        if charName and charName ~= "" and charName ~= friendName then
            if classColorStr then
                topText = string.format("|cff82c5ff%s|r - |c%s%s|r", friendName, classColorStr, charName)
            else
                topText = string.format("|cff82c5ff%s|r - %s", friendName, charName)
            end
        elseif classColorStr then
            topText = string.format("|c%s%s|r", classColorStr, friendName)
        else
            topText = string.format("|cff82c5ff%s|r", friendName)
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
    local awayLabel = L["FRIENDLIST_AWAY"] or "Away"
    local bottomText = ""

    if isInWoW then
        local level = gameInfo.characterLevel
        local zone = gameInfo.areaName or ""
        if zone == "" and type(gameInfo.richPresence) == "string" and gameInfo.richPresence ~= "" then
            local rpZone = svc:ParseRichPresenceZoneRealm(gameInfo.richPresence)
            if rpZone then
                zone = rpZone
            elseif gameInfo.wowProjectID and WOW_PROJECT_ID and gameInfo.wowProjectID ~= WOW_PROJECT_ID then
                zone = gameInfo.richPresence
            end
        end
        local realm = svc:GetFriendRealm(gameInfo)
        if svc:IsRealmLikeString(zone, gameInfo, realm) then
            zone = ""
        end
        local parts = {}
        if level and level > 0 then
            table.insert(parts, string.format(L["FRIENDLIST_LVL"] or "Lvl %d", level))
        end
        if zone ~= "" then
            table.insert(parts, zone)
        end
        if realm and realm ~= "" then
            table.insert(parts, realm)
        end
        bottomText = table.concat(parts, ", ")
        if bottomText == "" and isAway then
            bottomText = awayLabel
        end
    elseif isOnline then
        bottomText = isAway and awayLabel or (gameInfo.richPresence or L["FRIENDLIST_IN_APP"] or "In App")
    else
        bottomText = L["FRIENDLIST_OFFLINE"] or "Offline"
    end

    if card.FriendName then
        local fPath, fSize, fFlags = card.FriendName:GetFont()
        if fPath and fSize and fSize ~= 12 then
            card.FriendName:SetFont(fPath, 12, fFlags)
        end
        card.FriendName:SetText(topText)
        card.FriendName:ClearAllPoints()
        card.FriendName:SetPoint("TOPLEFT", card, "TOPLEFT", 32, -4)
        card.FriendName:SetPoint("TOPRIGHT", card, "TOPRIGHT", -68, -4)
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
        card.PresenceHolder:SetPoint("LEFT", card, "LEFT", 8, 0)
    elseif card.Status then
        card.Status:ClearAllPoints()
        card.Status:SetPoint("LEFT", card, "LEFT", 8, 0)
    end

    if card.GameIconHolder then
        card.GameIconHolder:ClearAllPoints()
        card.GameIconHolder:SetPoint("RIGHT", card, "RIGHT", -40, 0)
        card.GameIconHolder:SetSize(24, 24)
        if card.GameIconHolder.Icon then
            card.GameIconHolder.Icon:SetSize(24, 24)
        end
    end

    if card.PartyButton then
        card.PartyButton:ClearAllPoints()
        card.PartyButton:SetPoint("RIGHT", card, "RIGHT", -4, 0)
        if card.PartyButton.SetSize then
            card.PartyButton:SetSize(24, 24)
        end
    end
end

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
        end

        local svc = GetService()
        if not svc or not svc:IsEnabled() or not svc:GetSettings().compact then
            return view:CalculateTemplateExtent("FriendsListSocialCardTemplate")
        end

        local base = 36
        local reg = view.TemplateRegistrations and view.TemplateRegistrations["FriendsListSocialCardTemplate"]
        if type(TextSizeManager) == "table" then
            if reg and reg.useScaleWeightForHeight then
                return TextSizeManager:GetScaledValueWeighted(base, reg)
            end
            return TextSizeManager:GetScaledValue(base)
        end
        return base
    end)
    socialCardExtentCalculatorInstalled = true
    return true
end

local function RequestSocialUIUpdate()
    local svc = GetService()
    if not svc or not svc:IsEnabled() or not svc:GetSettings().groups then return end
    if not (SocialUIFrame and SocialUIFrame.FriendsList and SocialUIFrame.FriendsList:IsVisible()) then return end
    if socialUIUpdateTimer then return end

    socialUIUpdateTimer = C_Timer.NewTimer(0.1, function()
        socialUIUpdateTimer = nil
        FriendListView:BuildSocialUIGroups()
    end)
end

local function UpdateEventDiet()
    local svc = GetService()
    local view = SocialUIFrame and SocialUIFrame.FriendsList
    if not view or type(view.UnregisterEvent) ~= "function" then return end

    local active = svc and svc:IsEnabled() and svc:GetSettings().groups and view:IsVisible()
    if active then
        pcall(view.UnregisterEvent, view, "BN_FRIEND_INFO_CHANGED")
    else
        pcall(view.RegisterEvent, view, "BN_FRIEND_INFO_CHANGED")
    end

    if socialEventFrame then
        if active then
            socialEventFrame:RegisterEvent("BN_FRIEND_INFO_CHANGED")
            socialEventFrame:RegisterEvent("BN_FRIEND_LIST_SIZE_CHANGED")
            socialEventFrame:RegisterEvent("FRIENDLIST_UPDATE")
        else
            socialEventFrame:UnregisterAllEvents()
        end
    end
end

function FriendListView:BuildSocialUIGroups()
    local svc = GetService()
    local view = SocialUIFrame and SocialUIFrame.FriendsList
    if not svc or not view or not view.ScrollBox then return end
    if not svc:IsEnabled() or not svc:GetSettings().groups then return end
    if type(CreateTreeDataProvider) ~= "function" then return end

    InstallSocialCardExtentCalculator(view)

    local collapsed = svc:GetCollapsedTable()
    local sortedBuckets = svc:BuildGroupedBuckets()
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

            headerNode:SetCollapsed(collapsed[groupName] == true, false, true)
            headerNode:Insert({ isSpacer = true })

            for _, m in ipairs(b.members) do
                headerNode:Insert({
                    id = m.id,
                    friendIndex = m.id,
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
                ShrinkHeaderFont(frame)
            end
        end)
    end
end

function FriendListView:InitSocialUI()
    local svc = GetService()
    if not svc then return end

    if self.socialUIInitialized then
        UpdateEventDiet()
        return
    end

    if not socialEventFrame then
        socialEventFrame = CreateFrame("Frame")
        socialEventFrame:SetScript("OnEvent", RequestSocialUIUpdate)
    end

    if SocialUIScrollableHeaderMixin and SocialUIScrollableHeaderMixin.Initialize then
        hooksecurefunc(SocialUIScrollableHeaderMixin, "Initialize", function(header)
            if svc:IsEnabled() then
                ShrinkHeaderFont(header)
            end
        end)
    end

    if FriendsListSocialCardMixin and FriendsListSocialCardMixin.InitializeDisplay then
        hooksecurefunc(FriendsListSocialCardMixin, "InitializeDisplay", function(card)
            FriendListView:FormatSocialCard(card)
            FriendListView:ApplySocialCardFaction(card)
        end)
    end

    local view = SocialUIFrame and SocialUIFrame.FriendsList
    if view and view.Refresh then
        InstallSocialCardExtentCalculator(view)

        if view.SaveHeaderCollapsedState then
            hooksecurefunc(view, "SaveHeaderCollapsedState", function(_, headerType, isCollapsed)
                if headerType and type(headerType) == "string" then
                    svc:GetCollapsedTable()[headerType] = isCollapsed
                end
            end)
        end

        hooksecurefunc(view, "Refresh", function()
            if isUpdatingSocialUI then return end
            if not svc:IsEnabled() or not svc:GetSettings().groups then return end
            C_Timer.After(0, function()
                if SocialUIFrame and SocialUIFrame.FriendsList and SocialUIFrame.FriendsList:IsVisible() then
                    FriendListView:BuildSocialUIGroups()
                end
            end)
        end)

        view:HookScript("OnShow", function()
            UpdateEventDiet()
            if not svc:IsEnabled() or not svc:GetSettings().groups then return end
            C_Timer.After(0, function()
                if SocialUIFrame and SocialUIFrame.FriendsList and SocialUIFrame.FriendsList:IsVisible() then
                    FriendListView:BuildSocialUIGroups()
                end
            end)
        end)
        view:HookScript("OnHide", UpdateEventDiet)

        self.socialUIInitialized = true
    end
end

-- =========================================================================
-- REFRESH & LIFECYCLE
-- =========================================================================

function FriendListView:Refresh()
    local svc = GetService()
    if not svc then return end

    UpdateEventDiet()

    local view = SocialUIFrame and SocialUIFrame.FriendsList
    if view and view.ScrollBox and view:IsVisible() then
        if svc:IsEnabled() and svc:GetSettings().groups then
            C_Timer.After(0, function()
                self:BuildSocialUIGroups()
            end)
        elseif view.Refresh and not isUpdatingSocialUI then
            isUpdatingSocialUI = true
            view:Refresh()
            isUpdatingSocialUI = false
        end
    end
end

function FriendListView:Init()
    if self.initialized then return end
    self.initialized = true

    self:InitSocialUI()
end

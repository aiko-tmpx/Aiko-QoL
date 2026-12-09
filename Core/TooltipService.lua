local addonName, ns = ...

if not ns.isForever and not ns.IsDev then
    return
end

local TooltipService = {}
ns.Core.TooltipService = TooltipService

local function IsSafe(v)
    if v == nil then
        return false
    end
    if issecretvalue and issecretvalue(v) then
        return false
    end
    if canaccessvalue and not canaccessvalue(v) then
        return false
    end
    return true
end

local function GetTooltipUnit(tooltip)
    if tooltip and tooltip.GetUnit then
        local ok, _, unit = pcall(tooltip.GetUnit, tooltip)
        if ok and IsSafe(unit) and UnitExists(unit) then
            return unit
        end
    end

    local owner = tooltip and tooltip:GetOwner()
    if owner and not owner:IsForbidden() and owner.unit and IsSafe(owner.unit) and UnitExists(owner.unit) then
        return owner.unit
    end

    if UnitExists("mouseover") then
        return "mouseover"
    end

    return nil
end

local function GetParentZoneName(unit)
    if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetMapInfo) then
        return nil
    end

    local okMap, mapID = pcall(C_Map.GetBestMapForUnit, unit)
    if not okMap or not IsSafe(mapID) or not mapID or mapID <= 0 then
        return nil
    end

    local okInit, initialInfo = pcall(C_Map.GetMapInfo, mapID)
    if not okInit or not initialInfo or not IsSafe(initialInfo.name) then
        return nil
    end

    local currentID = mapID
    while currentID and currentID > 0 do
        local okInfo, info = pcall(C_Map.GetMapInfo, currentID)
        if not okInfo or not info then
            break
        end

        if info.mapType == Enum.UIMapType.Zone and IsSafe(info.name) then
            return info.name
        end

        if info.mapType == Enum.UIMapType.Continent or info.mapType == Enum.UIMapType.World then
            break
        end

        currentID = info.parentMapID
    end

    return initialInfo.name
end

local function GetUnitDistanceText(unit)
    local ydsUnit = (ns.L and ns.L["TOOLTIP_YARDS"]) or "yds"
    -- 1. Try modern UnitDistanceSquared API
    if UnitDistanceSquared then
        local ok, distSq = pcall(UnitDistanceSquared, unit)
        if ok and IsSafe(distSq) and type(distSq) == "number" and distSq >= 0 then
            local dist = math.floor(math.sqrt(distSq) + 0.5)
            return dist .. " " .. ydsUnit
        end
    end

    -- 2. Try UnitPosition coordinates comparison
    if UnitPosition then
        local okP, py, px, _, pInst = pcall(UnitPosition, "player")
        local okU, uy, ux, _, uInst = pcall(UnitPosition, unit)
        if okP and okU and IsSafe(px) and IsSafe(py) and IsSafe(ux) and IsSafe(uy) and IsSafe(pInst) and IsSafe(uInst) then
            if pInst == uInst and type(px) == "number" and type(ux) == "number" then
                local dx = px - ux
                local dy = py - uy
                local dist = math.floor(math.sqrt(dx * dx + dy * dy) + 0.5)
                return dist .. " " .. ydsUnit
            end
        end
    end

    return (ns.L and ns.L["UNKNOWN"]) or "Unknown"
end

function TooltipService:OnTooltipSetUnit(tooltip)
    if not tooltip or tooltip:IsForbidden() then
        return
    end

    local profile = ns.Core.Repository:GetProfile()
    if not profile or not profile.modules or not profile.modules.tooltip or not profile.modules.tooltip.enabled then
        return
    end

    -- Enable only in the open world
    if IsInInstance and IsInInstance() then
        return
    end

    local unit = GetTooltipUnit(tooltip)
    if not unit or not UnitExists(unit) then
        return
    end

    -- Skip self
    if UnitIsUnit(unit, "player") then
        return
    end

    -- Only friendly players in party or raid
    if not UnitIsPlayer(unit) then
        return
    end

    if not UnitIsFriend("player", unit) then
        return
    end

    if not (UnitInParty(unit) or UnitInRaid(unit)) then
        return
    end

    local showZone = profile.modules.tooltip.showZone == true
    local showDistance = profile.modules.tooltip.showDistance == true

    if showZone then
        local zone = GetParentZoneName(unit) or (ns.L and ns.L["UNKNOWN"]) or "Unknown"
        tooltip:AddDoubleLine(ns.L["TOOLTIP_ZONE_LABEL"] or "Zone:", zone, 1, 0.82, 0, 1, 1, 1)
    end

    if showDistance then
        local distance = GetUnitDistanceText(unit)
        tooltip:AddDoubleLine(ns.L["TOOLTIP_DISTANCE_LABEL"] or "Distance:", distance, 1, 0.82, 0, 1, 1, 1)
    end
end

local ARMORY_MENU_TYPES = {
    "MENU_UNIT_SELF",
    "MENU_UNIT_PLAYER",
    "MENU_UNIT_TARGET",
    "MENU_UNIT_FOCUS",
    "MENU_UNIT_PARTY",
    "MENU_UNIT_RAID_PLAYER",
    "MENU_UNIT_RAID",
    "MENU_UNIT_FRIEND",
    "MENU_UNIT_FRIEND_OFFLINE",
    "MENU_UNIT_CHAT_ROSTER",
    "MENU_UNIT_GUILD",
    "MENU_UNIT_ENEMY_PLAYER",
    "MENU_UNIT_ARENA_ENEMY",
}

local function IsArmoryLinkEnabled()
    local profile = ns.Core.Repository and ns.Core.Repository:GetProfile()
    local tooltip = profile and profile.modules and profile.modules.tooltip
    return tooltip and tooltip.enabled == true and tooltip.armoryLink == true
end

local function FormatArmoryUrl(first, last)
    if not first or first == "" then
        return nil
    end

    local trimmedFirst = first:match("^%s*(.-)%s*$")
    if not trimmedFirst or trimmedFirst == "" then
        return nil
    end

    local normalizedFirst = trimmedFirst:gsub("%s+", "-")
    local slug = (last and last ~= "") and (normalizedFirst .. "-" .. last) or normalizedFirst

    local portal = "eu"
    local getter = (C_CVar and C_CVar.GetCVar) or GetCVar
    if getter then
        local ok, val = pcall(getter, "portal")
        if ok and IsSafe(val) and type(val) == "string" and val ~= "" then
            portal = string.lower(val)
        end
    end

    return string.format("https://armorywowforever.com/c/forever/%s/pvp/%s", portal, slug)
end

local function BuildArmoryLink(contextData)
    if not contextData then
        return nil
    end

    local unit = IsSafe(contextData.unit) and contextData.unit or nil
    if unit and UnitExists(unit) and not UnitIsPlayer(unit) then
        return nil
    end

    local first = IsSafe(contextData.name) and type(contextData.name) == "string" and contextData.name ~= "" and contextData.name or nil
    local last = IsSafe(contextData.surname) and type(contextData.surname) == "string" and contextData.surname ~= "" and contextData.surname or nil

    if unit and UnitExists(unit) and UnitFullName then
        local ok, uName, uSurname = pcall(UnitFullName, unit)
        if ok then
            if (not first or first == "") and IsSafe(uName) and type(uName) == "string" and uName ~= "" then
                first = uName
            end
            if (not last or last == "") and IsSafe(uSurname) and type(uSurname) == "string" and uSurname ~= "" then
                last = uSurname
            end
        end
    end

    return FormatArmoryUrl(first, last)
end

local function GetHoveredLfgForeverRow()
    local focus = (GetMouseFoci and GetMouseFoci()[1]) or (GetMouseFocus and GetMouseFocus())
    if not focus or (focus.IsForbidden and focus:IsForbidden()) then
        return nil
    end
    if focus.lfgfDetached and type(focus.resultID) == "number" then
        return focus
    end
    local parent = focus.GetParent and focus:GetParent()
    if parent and not (parent.IsForbidden and parent:IsForbidden()) and parent.lfgfDetached and type(parent.resultID) == "number" then
        return parent
    end
    return nil
end

local function BuildLfgForeverArmoryLink(row)
    if not (row and C_LFGList and C_LFGList.GetSearchResultInfo) then
        return nil
    end
    local ok, info = pcall(C_LFGList.GetSearchResultInfo, row.resultID)
    if not ok or not info or not IsSafe(info.leaderName) or type(info.leaderName) ~= "string" then
        return nil
    end
    return FormatArmoryUrl(info.leaderName)
end

local lastArmoryCtrlUp = 0

local function EnsureArmoryCopyPopup()
    if StaticPopupDialogs["AIKO_QOL_ARMORY_LINK"] then
        return
    end

    StaticPopupDialogs["AIKO_QOL_ARMORY_LINK"] = {
        text = ns.L["TOOLTIP_ARMORY_POPUP_TEXT"] or "Copy Armory Link (Ctrl+C):",
        button1 = CLOSE or "Close",
        hasEditBox = true,
        editBoxWidth = 340,
        OnShow = function(dialog, data)
            local editBox = dialog.editBox or dialog.EditBox
            if not editBox then return end
            if not editBox.aikoArmoryKeyHooked then
                editBox.aikoArmoryKeyHooked = true
                editBox:HookScript("OnKeyUp", function(self, key)
                    local parent = self:GetParent()
                    if not parent or parent.which ~= "AIKO_QOL_ARMORY_LINK" then
                        return
                    end
                    if key == "LCTRL" or key == "RCTRL" then
                        lastArmoryCtrlUp = GetTime and GetTime() or 0
                        return
                    end
                    if key == "C" and (IsControlKeyDown() or ((GetTime and GetTime() or 0) - lastArmoryCtrlUp) < 0.25) then
                        parent:Hide()
                    end
                end)
            end
            local url = type(data) == "string" and data or (type(dialog.data) == "string" and dialog.data or "")
            editBox:SetText(url)
            editBox:SetFocus()
            editBox:HighlightText()
        end,
        EditBoxOnTextChanged = function(editBox, userInput)
            local dialog = editBox:GetParent()
            if userInput and dialog and type(dialog.data) == "string" then
                editBox:SetText(dialog.data)
                editBox:HighlightText()
            end
        end,
        EditBoxOnEnterPressed = function(editBox)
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

function TooltipService:InitArmoryMenu()
    if self.armoryMenuRegistered then
        return
    end
    if not IsArmoryLinkEnabled() then
        return
    end
    if not Menu or not Menu.ModifyMenu then
        return
    end

    EnsureArmoryCopyPopup()
    self.armoryMenuRegistered = true

    local function AddArmoryButton(rootDescription, url)
        rootDescription:CreateButton(ns.L["TOOLTIP_COPY_ARMORY_LINK"] or "Copy Armory Link", function()
            StaticPopup_Show("AIKO_QOL_ARMORY_LINK", nil, nil, url)
        end)
    end

    local function OnUnitMenu(_, rootDescription, contextData)
        if not IsArmoryLinkEnabled() then return end
        if InCombatLockdown and InCombatLockdown() then return end

        local url = BuildArmoryLink(contextData)
        if not url then return end

        AddArmoryButton(rootDescription, url)
    end

    for _, menuTag in ipairs(ARMORY_MENU_TYPES) do
        Menu.ModifyMenu(menuTag, OnUnitMenu)
    end

    if Menu.PopulateDescription then
        hooksecurefunc(Menu, "PopulateDescription", function(_, _, rootDescription)
            if not IsArmoryLinkEnabled() then return end
            if InCombatLockdown and InCombatLockdown() then return end
            if not rootDescription or not rootDescription.CreateButton then return end
            if rootDescription.GetTag and rootDescription:GetTag() ~= nil then return end
            if rootDescription.GetParent and rootDescription:GetParent() ~= nil then return end

            local row = GetHoveredLfgForeverRow()
            if not row then return end

            local url = BuildLfgForeverArmoryLink(row)
            if not url then return end

            AddArmoryButton(rootDescription, url)
        end)
    end
end

function TooltipService:Update()
    self:InitArmoryMenu()
end

function TooltipService:Init()
    if self.initialized then return end
    self.initialized = true

    self:InitArmoryMenu()

    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum.TooltipDataType and Enum.TooltipDataType.Unit then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tooltip)
            pcall(self.OnTooltipSetUnit, self, tooltip)
        end)
    else
        GameTooltip:HookScript("OnTooltipSetUnit", function(tip)
            pcall(self.OnTooltipSetUnit, self, tip)
            tip:Show()
        end)
    end
end

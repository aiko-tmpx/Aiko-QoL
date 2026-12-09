local addonName, ns = ...

local SettingsPanel = {}
ns.UI.SettingsPanel = SettingsPanel

local Controls = ns.UI.SettingsControls
local Descriptors = ns.UI.SettingsDescriptors

function SettingsPanel:CreateRegistry()
    return {
        items = {},
        RefreshAll = function(self)
            for _, item in ipairs(self.items) do
                if item.widget.Refresh then item.widget:Refresh() end
            end
            Controls:ApplyModuleStates(self)
        end,
    }
end

function SettingsPanel:CreateCanvas(name)
    local canvas = CreateFrame("Frame")
    canvas.name = name
    canvas:Hide()
    return canvas
end

function SettingsPanel:CreateScrollContainer(parent)
    local scrollFrame = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
    scrollFrame:SetPoint("TOPLEFT", 0, -8)
    scrollFrame:SetPoint("BOTTOMRIGHT", -28, 8)

    local content = CreateFrame("Frame", nil, scrollFrame)
    content:SetSize(680, 1)
    scrollFrame:SetScrollChild(content)

    parent.scrollFrame = scrollFrame
    parent.content = content
    return content
end

function SettingsPanel:BuildControl(parent, moduleKey, control, y, registry)
    if control.type == "checkbox" then
        Controls:CreateModuleCheckbox(parent, control.label, control.path, y, registry, moduleKey, control.requiresReload)
        return y - 30
    end
    if control.type == "cvarCheckbox" then
        Controls:CreateCVarCheckbox(parent, control.label, control.cvar, y, registry, moduleKey, control.tooltip, control.inverted, control.extraCVar, control.extraValOn, control.extraValOff)
        return y - 30
    end
    if control.type == "cvarInput" then
        Controls:CreateCVarInput(parent, control.label, control.cvar, y, registry, moduleKey, control.tooltip, control.min, control.max)
        return y - 52
    end
    if control.type == "sectionHeader" then
        Controls:CreateHeaderText(parent, control.label, 16, y, registry, moduleKey, "GameFontNormalLarge")
        return y - 28
    end
    if control.type == "optimizeButton" then
        Controls:CreateOptimizeButton(parent, control.label, moduleKey, y, registry)
        return y - 34
    end
    if control.type == "input" then
        Controls:CreateInputControl(parent, control.label, control.path, y, registry, moduleKey, control)
        return y - 48
    end
    if control.type == "dropdown" then
        Controls:CreateDropdownControl(parent, control.label, control.path, control.options, y, registry, moduleKey)
        return y - 56
    end
    if control.type == "lootActionRow" then
        Controls:CreateLootActionRow(parent, y, registry, moduleKey)
        return y - 36
    end
    if control.type == "spacer" then
        return y - (control.height or 16)
    end
    if control.type == "headerRow" then
        Controls:BuildZoneHeader(parent, y, registry)
        return y - 28
    end
    if control.type == "zoneRow" then
        Controls:BuildZoneRow(parent, control.label, control.pathBase, y, registry)
        return y - 32
    end
    if control.type == "audioMatrix" then
        return Controls:BuildAudioMatrix(parent, y, registry)
    end
    return y
end

function SettingsPanel:BuildSubPanel(moduleKey, descriptor)
    local panel = self:CreateCanvas(descriptor.title)
    local content = self:CreateScrollContainer(panel)
    local registry = self:CreateRegistry()

    Controls:CreateSectionTitle(content, descriptor.title, 16, -16)
    local descFs = Controls:CreateDescription(content, descriptor.description, 16, -44, 620)

    local descH = descFs and descFs.GetStringHeight and descFs:GetStringHeight() or 36
    local y = math.min(-84, -44 - descH - 14)
    for _, control in ipairs(descriptor.controls) do
        y = self:BuildControl(content, moduleKey, control, y, registry)
    end

    content:SetHeight(math.abs(y) + 40)
    panel.refresh = function() registry:RefreshAll() end
    panel.registry = registry
    registry:RefreshAll()
    return panel
end

function SettingsPanel:RegisterModern(root, children, orderedKeys)
    local rootCategory = Settings.RegisterCanvasLayoutCategory(root, root.name, root.name)
    Settings.RegisterAddOnCategory(rootCategory)
    self.rootCategory = rootCategory

    self.categories = {}
    for _, key in ipairs(orderedKeys or {}) do
        local panel = children[key]
        if panel then
            local category = Settings.RegisterCanvasLayoutSubcategory(rootCategory, panel, panel.name, panel.name)
            Settings.RegisterAddOnCategory(category)
            self.categories[key] = category
        end
    end
end

function SettingsPanel:Register()
    if self.isRegistered then return end

    local root = self:CreateCanvas(ns.L["ADDON_NAME"])

    local title = root:CreateFontString(nil, "ARTWORK", "QuestTitleFont")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText(ns.L["ADDON_NAME"])
    title:SetTextColor(1, 0.82, 0)

    local subtitle = root:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    subtitle:SetPoint("TOPLEFT", 16, -52)
    subtitle:SetText(ns.L["ROOT_SUBTITLE"])
    subtitle:SetTextColor(1, 0.82, 0)

    local description = root:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    description:SetPoint("TOPLEFT", 16, -84)
    description:SetWidth(650)
    description:SetJustifyH("LEFT")
    description:SetText(ns.L["ROOT_DESC"])

    local discord = root:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    discord:SetPoint("TOPLEFT", 16, -154)
    discord:SetText(ns.L["DISCORD_TAG"])
    discord:SetTextColor(0.64, 0.19, 0.79)

    local hint = root:CreateFontString(nil, "ARTWORK", "GameFontHighlightLarge")
    hint:SetPoint("TOPLEFT", 16, -194)
    hint:SetWidth(650)
    hint:SetJustifyH("LEFT")
    hint:SetText(ns.L["ROOT_HINT"])

    root.refresh = function() end

    local isForever = ns.isForever or ns.IsDev

    local panels = {
        nameplates = self:BuildSubPanel("nameplates", Descriptors.nameplates),
        audio = self:BuildSubPanel("audio", Descriptors.audio),
    }

    local orderedKeys = {}
    if isForever then
        if Descriptors.loot then
            panels.loot = self:BuildSubPanel("loot", Descriptors.loot)
            table.insert(orderedKeys, "loot")
        end
        if Descriptors.tooltip then
            panels.tooltip = self:BuildSubPanel("tooltip", Descriptors.tooltip)
        end
        if Descriptors.chat then
            panels.chat = self:BuildSubPanel("chat", Descriptors.chat)
        end
        if Descriptors.scale then
            panels.scale = self:BuildSubPanel("scale", Descriptors.scale)
        end
        if Descriptors.friendList then
            panels.friendList = self:BuildSubPanel("friendList", Descriptors.friendList)
        end
        if Descriptors.tweaks then
            panels.tweaks = self:BuildSubPanel("tweaks", Descriptors.tweaks)
        end
    end

    table.insert(orderedKeys, "nameplates")
    if isForever and panels.tooltip then table.insert(orderedKeys, "tooltip") end
    if isForever and panels.chat then table.insert(orderedKeys, "chat") end
    table.insert(orderedKeys, "audio")
    if isForever and panels.scale then table.insert(orderedKeys, "scale") end
    if isForever and panels.friendList then table.insert(orderedKeys, "friendList") end
    if isForever and panels.tweaks then table.insert(orderedKeys, "tweaks") end

    self.rootPanel = root
    self.panels = panels

    if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterCanvasLayoutSubcategory and Settings.RegisterAddOnCategory then
        self:RegisterModern(root, panels, orderedKeys)
    end

    self.isRegistered = true
end

function SettingsPanel:Open()
    if InCombatLockdown and InCombatLockdown() then
        print(string.format("|cffA330C9Aiko QoL:|r %s", ns.L["ERR_COMBAT"] or "Settings cannot be opened while in combat."))
        return
    end

    self:Register()

    if Settings and Settings.OpenToCategory and self.rootCategory then
        Settings.OpenToCategory(self.rootCategory:GetID())
    end
end

SLASH_AIKOQOL1 = "/aiko"
SLASH_AIKOQOL2 = "/aqol"
SLASH_AIKOQOL3 = "/aikoqol"
SlashCmdList["AIKOQOL"] = function()
    SettingsPanel:Open()
end

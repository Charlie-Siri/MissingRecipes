-- UI: the window. Profession tabs, search and filters, the missing-recipe list (left) and everything needed
-- to learn the selected recipe (right).
local addonName, ns = ...
local log = ns.Logger("UI")
local P, M, D = ns.Player, ns.Model, ns.Detail

local UI = { profession = nil, selected = nil, entries = {}, offset = 0, query = "" }
ns.UI = UI

local WIDTH, HEIGHT = 940, 600
local LEFT_WIDTH = 350
local ROW_HEIGHT = 32
local C = ns.Color

local frame, tabs, list, rows, slider, search, checks, detail, header, status, emptyText

---------------------------------------------------------------------------
-- Small widgets
---------------------------------------------------------------------------
local function Backdrop(f, r, g, b, a)
    if not f.SetBackdrop then return end
    f:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14,
        insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    f:SetBackdropColor(r, g, b, a)
    f:SetBackdropBorderColor(0.6, 0.5, 0.3, 1)
end

local function Check(parent, label, tooltip, onClick)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(22, 22)
    local text = cb.text or cb.Text
    if not text then
        text = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        text:SetPoint("LEFT", cb, "RIGHT", 0, 1)
    end
    text:SetFontObject("GameFontHighlightSmall")
    text:SetText(label)
    cb.label = text
    cb:SetScript("OnClick", function(self) ns.SafeCall("Check", onClick, self:GetChecked() and true or false) end)
    cb:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(label)
        GameTooltip:AddLine(tooltip, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    cb:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return cb
end

---------------------------------------------------------------------------
-- Hyperlinks in the detail text
---------------------------------------------------------------------------
local function OnHyperlinkClick(_, link, text, button)
    if ns.Waypoint.FromLink(link) then return end
    if IsModifiedClick and IsModifiedClick("CHATLINK") and ChatEdit_InsertLink then
        ChatEdit_InsertLink(text)
    elseif SetItemRef then
        SetItemRef(link, text, button)
    end
end

local function OnHyperlinkEnter(self, link)
    GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
    if link:match("^mrway:") then
        local label = link:match("^mrway:%d+:[%d%.]+:[%d%.]+:(.*)$")
        GameTooltip:AddLine(label ~= "" and label or "Waypoint")
        GameTooltip:AddLine(_G.TomTom and "Click: TomTom arrow to here." or "Click: put a pin on the map here.", 1, 1, 1, true)
    else
        local ok = pcall(GameTooltip.SetHyperlink, GameTooltip, link)
        if not ok then GameTooltip:AddLine(link) end
    end
    GameTooltip:Show()
end

---------------------------------------------------------------------------
-- Building the window
---------------------------------------------------------------------------
local function BuildList(parent)
    list = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    list:SetPoint("TOPLEFT", 12, -132)
    list:SetPoint("BOTTOMLEFT", 12, 30)
    list:SetWidth(LEFT_WIDTH)
    Backdrop(list, 0, 0, 0, 0.35)
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(_, delta) UI.Scroll(-delta * 3) end)

    slider = CreateFrame("Slider", nil, list)
    slider:SetPoint("TOPRIGHT", -4, -6)
    slider:SetPoint("BOTTOMRIGHT", -4, 6)
    slider:SetWidth(10)
    slider:SetOrientation("VERTICAL")
    slider:SetMinMaxValues(0, 0)
    slider:SetValueStep(1)
    if slider.SetObeyStepOnDrag then slider:SetObeyStepOnDrag(true) end
    local track = slider:CreateTexture(nil, "BACKGROUND")
    track:SetAllPoints()
    track:SetColorTexture(1, 1, 1, 0.06)
    slider:SetThumbTexture("Interface\\Buttons\\WHITE8X8")
    local thumb = slider:GetThumbTexture()
    if thumb then thumb:SetVertexColor(0.8, 0.65, 0.3, 0.8); thumb:SetSize(10, 40) end
    slider:SetScript("OnValueChanged", function(_, value)
        value = math.floor(value + 0.5)
        if value ~= UI.offset then UI.offset = value; UI.RenderList() end
    end)

    rows = {}
    local count = math.floor((HEIGHT - 132 - 30 - 8) / ROW_HEIGHT)
    for i = 1, count do
        local b = CreateFrame("Button", nil, list)
        b:SetHeight(ROW_HEIGHT)
        b:SetPoint("TOPLEFT", 4, -4 - (i - 1) * ROW_HEIGHT)
        b:SetPoint("TOPRIGHT", -16, -4 - (i - 1) * ROW_HEIGHT)
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        local hl = b:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 0.85, 0.4, 0.12)
        b.selectedTex = b:CreateTexture(nil, "BACKGROUND")
        b.selectedTex:SetAllPoints()
        b.selectedTex:SetColorTexture(1, 0.8, 0.3, 0.22)
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetSize(26, 26)
        b.icon:SetPoint("LEFT", 2, 0)
        b.name = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        b.name:SetPoint("TOPLEFT", b.icon, "TOPRIGHT", 6, -1)
        b.name:SetPoint("RIGHT", -40, 0)
        b.name:SetJustifyH("LEFT")
        if b.name.SetWordWrap then b.name:SetWordWrap(false) end
        b.sub = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.sub:SetPoint("BOTTOMLEFT", b.icon, "BOTTOMRIGHT", 6, 1)
        b.sub:SetPoint("RIGHT", -40, 0)
        b.sub:SetJustifyH("LEFT")
        if b.sub.SetWordWrap then b.sub:SetWordWrap(false) end   -- long places end in "..." instead of wrapping
        b.skill = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        b.skill:SetPoint("RIGHT", -4, 0)
        b.headerText = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        b.headerText:SetPoint("LEFT", 6, -4)
        b:SetScript("OnClick", function(self, button) ns.SafeCall("RowClick", UI.OnRowClick, self, button) end)
        b:SetScript("OnEnter", function(self) ns.SafeCall("RowEnter", UI.OnRowEnter, self) end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        rows[i] = b
    end

    emptyText = list:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    emptyText:SetPoint("TOPLEFT", 12, -16)
    emptyText:SetPoint("RIGHT", -20, 0)
    emptyText:SetJustifyH("LEFT")
end

local function BuildDetail(parent)
    local pane = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    pane:SetPoint("TOPLEFT", 12 + LEFT_WIDTH + 10, -64)
    pane:SetPoint("BOTTOMRIGHT", -12, 30)
    Backdrop(pane, 0, 0, 0, 0.35)

    header = {}
    header.icon = CreateFrame("Button", nil, pane)
    header.icon:SetSize(40, 40)
    header.icon:SetPoint("TOPLEFT", 12, -12)
    header.icon.tex = header.icon:CreateTexture(nil, "ARTWORK")
    header.icon.tex:SetAllPoints()
    header.icon:SetScript("OnEnter", function(self)
        local row = UI.selected
        if not row then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        local link = row.recipe.creates and ("item:" .. row.recipe.creates) or ("spell:" .. row.recipe.spell)
        if not pcall(GameTooltip.SetHyperlink, GameTooltip, link) then GameTooltip:AddLine(row.name) end
        GameTooltip:Show()
    end)
    header.icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
    header.name = pane:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    header.name:SetPoint("TOPLEFT", header.icon, "TOPRIGHT", 10, -2)
    header.name:SetPoint("RIGHT", -12, 0)
    header.name:SetJustifyH("LEFT")
    header.sub = pane:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    header.sub:SetPoint("TOPLEFT", header.name, "BOTTOMLEFT", 0, -4)
    header.sub:SetPoint("RIGHT", -12, 0)
    header.sub:SetJustifyH("LEFT")

    local scroll = CreateFrame("ScrollFrame", nil, pane)
    scroll:SetPoint("TOPLEFT", 12, -62)
    scroll:SetPoint("BOTTOMRIGHT", -12, 10)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(WIDTH - LEFT_WIDTH - 70, 10)
    scroll:SetScrollChild(child)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local max = math.max(0, child:GetHeight() - self:GetHeight())
        self:SetVerticalScroll(math.max(0, math.min(max, self:GetVerticalScroll() - delta * 40)))
    end)
    if child.SetHyperlinksEnabled then child:SetHyperlinksEnabled(true) end
    child:SetScript("OnHyperlinkClick", function(...) ns.SafeCall("Link", OnHyperlinkClick, ...) end)
    child:SetScript("OnHyperlinkEnter", function(...) ns.SafeCall("LinkEnter", OnHyperlinkEnter, ...) end)
    child:SetScript("OnHyperlinkLeave", function() GameTooltip:Hide() end)
    local text = child:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    text:SetPoint("TOPLEFT")
    text:SetWidth(WIDTH - LEFT_WIDTH - 70)
    text:SetJustifyH("LEFT")
    text:SetJustifyV("TOP")
    if text.SetSpacing then text:SetSpacing(3) end
    detail = { pane = pane, scroll = scroll, child = child, text = text }
end

local function Build()
    frame = CreateFrame("Frame", "MissingRecipesFrame", UIParent, "BackdropTemplate")
    frame:SetSize(WIDTH, HEIGHT)
    frame:SetFrameStrata("HIGH")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    Backdrop(frame, 0.06, 0.05, 0.04, 0.96)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, rel, x, y = self:GetPoint()
        ns.db.settings.point = { point, rel, x, y }
    end)
    frame:Hide()
    if UISpecialFrames then table.insert(UISpecialFrames, "MissingRecipesFrame") end

    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -12)
    title:SetText(ns.title)
    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -4, -4)

    tabs = {}

    search = CreateFrame("EditBox", "MissingRecipesSearch", frame, "InputBoxTemplate")
    search:SetSize(LEFT_WIDTH - 10, 20)
    search:SetPoint("TOPLEFT", 20, -70)
    search:SetAutoFocus(false)
    search.placeholder = search:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    search.placeholder:SetPoint("LEFT", 2, 0)
    search.placeholder:SetText("Search recipes")
    search:SetScript("OnTextChanged", function(self)
        local text = self:GetText() or ""
        self.placeholder:SetShown(text == "")
        local query = text:lower()
        if query ~= UI.query then UI.query = query; UI.offset = 0; UI.Refresh(true) end
    end)
    search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)

    checks = {}
    local s = ns.db.settings
    for i, key in ipairs(M.FILTERS) do
        local cb = Check(frame, M.FILTER_LABELS[key], "Show recipes you can get this way.", function(on)
            s.sources[key] = on
            UI.offset = 0
            UI.Refresh(true)
        end)
        cb:SetPoint("TOPLEFT", 12 + (i - 1) * 70, -92)
        checks[key] = cb
    end
    local extras = {
        { "learnableOnly", "Learnable now", "Only recipes you meet every requirement for (skill, level, reputation)." },
        { "otherFaction", "Other faction", "Also list recipes only the other faction can get." },
        { "showIgnored", "Ignored", "Also list recipes you ignored (right-click a recipe to ignore it)." },
    }
    for i, e in ipairs(extras) do
        local cb = Check(frame, e[2], e[3], function(on) s[e[1]] = on; UI.offset = 0; UI.Refresh(true) end)
        cb:SetPoint("TOPLEFT", 12 + (i - 1) * 116, -110)
        checks[e[1]] = cb
    end

    BuildList(frame)
    BuildDetail(frame)

    status = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    status:SetPoint("BOTTOMLEFT", 16, 10)
    status:SetPoint("RIGHT", -16, 0)
    status:SetJustifyH("LEFT")

    frame:SetScript("OnShow", function() ns.SafeCall("OnShow", function() P.Scan(); UI.Refresh() end) end)
end

local function Place()
    local p = ns.db.settings.point
    frame:ClearAllPoints()
    frame:SetPoint(p[1], UIParent, p[2], p[3], p[4])
end

---------------------------------------------------------------------------
-- Tabs
---------------------------------------------------------------------------
local function RenderTabs(counts)
    for _, tab in ipairs(tabs) do tab:Hide() end
    local x = 12
    for i, profID in ipairs(P.Professions()) do
        local tab = tabs[i]
        if not tab then
            tab = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
            tab:SetHeight(22)
            tab:SetScript("OnClick", function(self) ns.SafeCall("Tab", UI.SelectProfession, self.profession) end)
            tabs[i] = tab
        end
        tab.profession = profID
        local selected = profID == UI.profession
        tab:SetText(("%s %s"):format(P.ProfessionName(profID), C(selected and "ffffff" or "ffd100", counts[profID] or 0)))
        local fs = tab:GetFontString()
        tab:SetWidth(math.max(90, (fs and fs:GetStringWidth() or 80) + 24))
        tab:ClearAllPoints()
        tab:SetPoint("TOPLEFT", x, -36)
        x = x + tab:GetWidth() + 4
        if selected then tab:LockHighlight() else tab:UnlockHighlight() end
        tab:Show()
    end
end

---------------------------------------------------------------------------
-- List
---------------------------------------------------------------------------
function UI.Scroll(delta)
    local max = math.max(0, #UI.entries - #rows)
    UI.offset = math.max(0, math.min(max, UI.offset + delta))
    UI.RenderList()
end

local function SkillColor(row)
    local skill = P.Skill(row.profession)
    if not skill or not row.recipe.skill then return "ffffff" end
    local diff = row.recipe.skill - skill.rank
    if diff <= 0 then return ns.GOOD end
    if diff <= M.SOON then return ns.LINK end
    return "ff8060"
end

function UI.RenderList()
    local max = math.max(0, #UI.entries - #rows)
    slider:SetMinMaxValues(0, max)
    slider:SetShown(max > 0)
    slider:SetValue(UI.offset)
    for i, b in ipairs(rows) do
        local entry = UI.entries[UI.offset + i]
        b.entry = entry
        if not entry then
            b:Hide()
        else
            b:Show()
            local isHeader = entry.header ~= nil
            b.icon:SetShown(not isHeader)
            b.name:SetShown(not isHeader)
            b.sub:SetShown(not isHeader)
            b.skill:SetShown(not isHeader)
            b.headerText:SetShown(isHeader)
            b.selectedTex:SetShown(not isHeader and UI.selected == entry.row)
            if isHeader then
                local def = M.CATEGORIES[entry.header]
                b.headerText:SetText(C(def.color, def.label) .. C(ns.DIM, "  " .. entry.count))
            else
                local row = entry.row
                b.icon:SetTexture(row.icon)
                b.icon:SetDesaturated(row.ignored or row.otherFaction)
                b.name:SetText(row.otherFaction and C(ns.DIM, row.name) or row.name)
                b.sub:SetText(M.SourceText(row))
                b.skill:SetText(C(SkillColor(row), row.recipe.skill or "?"))
            end
        end
    end
    emptyText:SetShown(#UI.entries == 0)
end

function UI.OnRowClick(button, mouse)
    local entry = button.entry
    if not entry or not entry.row then return end
    local row = entry.row
    if mouse == "RightButton" then
        local spell = row.recipe.spell
        ns.char.ignored[spell] = not ns.char.ignored[spell] or nil
        ns.Print("%s %s.", row.name, ns.char.ignored[spell] and "ignored (tick \"Ignored\" to list it again)" or "no longer ignored")
        UI.Refresh()
        return
    end
    if IsModifiedClick and IsModifiedClick("CHATLINK") and ChatEdit_InsertLink then
        local link = row.recipe.teach and D.ItemLink(row.recipe.teach)
            or (C_Spell and C_Spell.GetSpellLink and C_Spell.GetSpellLink(row.recipe.spell))
            or (GetSpellLink and GetSpellLink(row.recipe.spell))
        if link and ChatEdit_InsertLink(link) then return end
    end
    UI.Select(row)
end

function UI.OnRowEnter(button)
    local entry = button.entry
    if not entry or not entry.row then return end
    local row = entry.row
    GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
    local link = row.recipe.creates and ("item:" .. row.recipe.creates) or ("spell:" .. row.recipe.spell)
    if not pcall(GameTooltip.SetHyperlink, GameTooltip, link) then GameTooltip:AddLine(row.name) end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Click: details. Shift-click: link in chat. Right-click: ignore.", 0.6, 0.6, 0.6, true)
    GameTooltip:Show()
end

---------------------------------------------------------------------------
-- Detail
---------------------------------------------------------------------------
function UI.RenderDetail()
    local row = UI.selected
    detail.scroll:SetVerticalScroll(0)
    if not row then
        header.icon:Hide()
        header.name:SetText("")
        header.sub:SetText("")
        local profs = P.Professions()
        if #profs == 0 then
            detail.text:SetText("This character has no professions yet.\n\nLearn one at a profession trainer, then open this window again.")
        elseif #UI.entries == 0 and #UI.rows > 0 then
            detail.text:SetText("No recipe matches your search and filters.")
        elseif #UI.rows == 0 then
            detail.text:SetText(("You know every %s recipe in the data. Well done!"):format(P.ProfessionName(UI.profession)))
        else
            detail.text:SetText("Pick a recipe on the left.")
        end
    else
        header.icon:Show()
        header.icon.tex:SetTexture(row.icon)
        header.name:SetText(row.name)
        local parts = { P.ProfessionName(row.profession) .. " " .. (row.recipe.skill or "?") }
        if row.recipe.creates then
            parts[#parts + 1] = "makes " .. D.ItemLink(row.recipe.creates)
                .. ((row.recipe.count or 1) > 1 and (" x" .. row.recipe.count) or "")
        end
        header.sub:SetText(table.concat(parts, C(ns.DIM, " · ")))
        detail.text:SetText(table.concat(D.Build(row), "\n"))
    end
    detail.child:SetHeight(math.max(10, detail.text:GetStringHeight() + 20))
end

function UI.Select(row)
    UI.selected = row
    UI.RenderList()
    UI.RenderDetail()
end

---------------------------------------------------------------------------
-- Refresh
---------------------------------------------------------------------------
-- keepSelection: filters changed but the data didn't
function UI.Refresh(filtersOnly)
    if not frame or not frame:IsShown() then return end
    local profs = P.Professions()
    if not UI.profession or not P.Skill(UI.profession) then
        UI.profession = (ns.char.profession and P.Skill(ns.char.profession)) and ns.char.profession or profs[1]
    end
    if not filtersOnly or not UI.rows then
        UI.rows = UI.profession and M.Missing(UI.profession) or {}
        RenderTabs(M.Counts())
    end
    local s = ns.db.settings
    for key, cb in pairs(checks) do
        if s.sources[key] ~= nil then cb:SetChecked(s.sources[key]) else cb:SetChecked(s[key] and true or false) end
    end

    -- Entries: a header per category, then its rows
    local byCategory = {}
    for _, row in ipairs(UI.rows) do
        if M.Passes(row, UI.query, s) then
            byCategory[row.category] = byCategory[row.category] or {}
            table.insert(byCategory[row.category], row)
        end
    end
    local entries, keep = {}, nil
    for category = 1, #M.CATEGORIES do
        local group = byCategory[category]
        if group then
            entries[#entries + 1] = { header = category, count = #group }
            for _, row in ipairs(group) do
                entries[#entries + 1] = { row = row }
                if UI.selected and row.recipe.spell == UI.selected.recipe.spell then keep = row end
            end
        end
    end
    UI.entries = entries
    UI.offset = math.min(UI.offset, math.max(0, #entries - #rows))
    if not keep then
        for _, e in ipairs(entries) do if e.row then keep = e.row break end end
    end
    UI.selected = keep

    if #profs == 0 then emptyText:SetText("No professions on this character.")
    elseif #UI.rows == 0 then emptyText:SetText("Nothing missing here.")
    else emptyText:SetText("No recipe matches.\n\nClear the search or tick more filters above.") end

    local shown = 0
    for _, e in ipairs(entries) do if e.row then shown = shown + 1 end end
    status:SetText(("%d of %d missing recipes shown.   QuestieDB: %s.   Data: %d recipes from What's Training, NPCs from QuestieDB.")
        :format(shown, #UI.rows, ns.Questie.Available() and C(ns.GOOD, "on") or C(ns.WARN, "off (fewer details)"), ns.recipeCount or 0))
    UI.RenderList()
    UI.RenderDetail()
end

function UI.SelectProfession(profID)
    UI.profession, UI.offset, UI.selected = profID, 0, nil
    ns.char.profession = profID
    UI.Refresh()
end

function UI.Show(profID, query)
    if not frame then Build() end
    Place()
    if profID then UI.profession, UI.selected, UI.offset = profID, nil, 0; ns.char.profession = profID end
    if query then search:SetText(query) end
    if frame:IsShown() then UI.Refresh() else frame:Show() end
end

function UI.Toggle()
    if frame and frame:IsShown() then frame:Hide() else UI.Show() end
end

function UI.IsShown() return frame ~= nil and frame:IsShown() end

-- Refresh when what the character knows or has changes (only while the window is open).
local refresh = ns.Debounce(0.3, "Refresh", function() UI.Refresh() end)
local refreshDetail = ns.Debounce(0.3, "RefreshDetail", function() if UI.IsShown() then UI.RenderDetail() end end)
ns.Listen("CHANGED", function() if UI.IsShown() then refresh() end end)
for _, event in ipairs({ "NEW_RECIPE_LEARNED", "LEARNED_SPELL_IN_TAB", "SPELLS_CHANGED", "PLAYER_LEVEL_UP",
    "UPDATE_FACTION", "CURRENCY_DISPLAY_UPDATE", "QUEST_TURNED_IN", "PLAYER_MONEY", "ZONE_CHANGED_NEW_AREA" }) do
    ns.On(event, function() if UI.IsShown() then refresh() end end)
end
ns.On("SPELL_DATA_LOAD_RESULT", function() if UI.IsShown() then refresh() end end)
ns.On("GET_ITEM_INFO_RECEIVED", function() if UI.IsShown() then refreshDetail() end end)

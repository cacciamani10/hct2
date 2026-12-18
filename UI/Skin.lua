-- UI/Skin.lua
-- The tracker's look: colors, fonts, textures and the building blocks of its custom-drawn pages
-- (frame, tabs, dashboard, Teams, Achievements, Rules): panels, banners, buttons, dropdowns,
-- scroll areas. Game textures here are in both WoW Forever's and Classic Era's interface data; the
-- addon's own art is in Media/ (drawn by tools/make_art.py).
local _, ns = ...

local Compat = ns.Compat

local Skin = {}
ns.Skin = Skin

local WHITE = "Interface\\Buttons\\WHITE8X8"

-- One of the addon's own images (Media/<name>.tga).
function Skin.Media(name)
    return "Interface\\AddOns\\" .. tostring(ns.name) .. "\\Media\\" .. name:gsub("/", "\\")
end

Skin.TEXTURES = {
    white = WHITE,
    stone = "Interface\\FrameGeneral\\UI-Background-Marble",
    edge = "Interface\\Tooltips\\UI-Tooltip-Border",
    bar = "Interface\\TargetingFrame\\UI-StatusBar",
    highlight = "Interface\\QuestFrame\\UI-QuestTitleHighlight",
    arrow = "Interface\\Buttons\\Arrow-Down-Up",
    grip = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up",
    gripHighlight = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight",
    gripDown = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down",
    info = "Interface\\Common\\help-i",
    alive = "Interface\\COMMON\\Indicator-Green",
    dot = {
        green = "Interface\\COMMON\\Indicator-Green",
        yellow = "Interface\\COMMON\\Indicator-Yellow",
        gray = "Interface\\COMMON\\Indicator-Gray",
    },
    -- The factions' crests.
    crest = {
        Alliance = "Interface\\PvPRankBadges\\PvPRankAlliance",
        Horde = "Interface\\PvPRankBadges\\PvPRankHorde",
    },
    -- Our own art.
    levels = Skin.Media("Icons/Levels"),
    trophy = Skin.Media("Icons/Trophy"),
    target = Skin.Media("Icons/Target"),
    star = Skin.Media("Icons/Star"),
    skull = Skin.Media("Icons/Skull"),
    bannerCloth = Skin.Media("Banner/Cloth"),
    bannerTrim = Skin.Media("Banner/Trim"),
    plaque = Skin.Media("Frame/Plaque"),
    corner = Skin.Media("Frame/Corner"),
}

-- Colors as { r, g, b[, a] } (0-1).
Skin.COLORS = {
    gold = { 1, 0.82, 0.22 },
    goldBright = { 1, 0.93, 0.62 },
    goldDim = { 0.62, 0.48, 0.2 },
    text = { 0.93, 0.9, 0.82 },
    muted = { 0.64, 0.61, 0.55 },
    faint = { 0.5, 0.48, 0.44 },
    label = { 0.8, 0.66, 0.36 },
    alive = { 0.4, 0.95, 0.4 },
    done = { 0.4, 0.95, 0.4 },
    dead = { 1, 0.32, 0.28 },
    gain = { 0.45, 1, 0.45 },
    panel = { 0.045, 0.04, 0.035, 0.85 },
}

-- Places in an every-player-for-themselves contest: gold, silver, bronze.
Skin.PLACE_COLORS = {
    { r = 0.85, g = 0.65, b = 0.15 },
    { r = 0.62, g = 0.64, b = 0.7 },
    { r = 0.7, g = 0.43, b = 0.22 },
}

-- Icons crop the 1-pixel frame baked into every Interface\Icons file.
Skin.ICON_COORDS = { 0.08, 0.92, 0.08, 0.92 }
Skin.FULL_COORDS = { 0, 1, 0, 1 }

-- An icon per definition category (Config/Definitions.lua), with the coordinates to show it.
local CATEGORY_ICONS = {
    level = { Skin.TEXTURES.levels, Skin.FULL_COORDS },
    profession = { "Interface\\Icons\\Trade_BlackSmithing" },
    dungeon = { "Interface\\Icons\\INV_Sword_04" },
    raid = { "Interface\\Icons\\INV_Misc_Head_Dragon_01" },
    attunement = { "Interface\\Icons\\Spell_Nature_MoonKey" },
    milestone = { "Interface\\Icons\\INV_Misc_Coin_02" },
    feat = { Skin.TEXTURES.star, Skin.FULL_COORDS },
    bounty = { Skin.TEXTURES.target, Skin.FULL_COORDS },
}

function Skin.SetCategoryIcon(texture, category)
    local icon = CATEGORY_ICONS[category] or CATEGORY_ICONS.milestone
    texture:SetTexture(icon[1])
    local c = icon[2] or Skin.ICON_COORDS
    texture:SetTexCoord(c[1], c[2], c[3], c[4])
end

---------------------------------------------------------------------------------------------------
-- Primitives
---------------------------------------------------------------------------------------------------

function Skin.Hex(color)
    return ns.Util.Hex(color[1], color[2], color[3])
end

function Skin.Colored(color, text)
    return ns.Util.Colorize(Skin.Hex(color), text)
end

function Skin.Texture(parent, layer, path, sublevel)
    local texture
    if sublevel then
        texture = parent:CreateTexture(nil, layer or "ARTWORK", nil, sublevel)
    else
        texture = parent:CreateTexture(nil, layer or "ARTWORK")
    end
    if path then texture:SetTexture(path) end
    return texture
end

-- A solid color.
function Skin.Fill(parent, layer, r, g, b, a, sublevel)
    local texture = Skin.Texture(parent, layer, WHITE, sublevel)
    texture:SetVertexColor(r, g, b, a or 1)
    return texture
end

-- A two-color gradient. VERTICAL runs from the bottom color to the top one, HORIZONTAL from left to
-- right. Call Skin.SetGradient to recolor it.
function Skin.Gradient(parent, layer, orientation, from, to, sublevel)
    local texture = Skin.Texture(parent, layer, nil, sublevel)
    Skin.SetGradient(texture, orientation, from, to)
    return texture
end

function Skin.SetGradient(texture, orientation, from, to)
    Compat.SetGradient(texture, orientation, from[1], from[2], from[3], from[4] or 1, to[1], to[2], to[3], to[4] or 1)
end

-- A texture repeated across its region.
function Skin.Tiled(parent, layer, path, sublevel)
    local texture = Skin.Texture(parent, layer, nil, sublevel)
    texture:SetTexture(path, "REPEAT", "REPEAT")
    texture:SetHorizTile(true)
    texture:SetVertTile(true)
    return texture
end

-- A font string in the game's own lettering (Friz Quadrata). opts: color, justify, outline, wrap,
-- layer. Large text gets a deeper shadow.
function Skin.Text(parent, size, opts)
    opts = opts or {}
    local text = parent:CreateFontString(nil, opts.layer or "OVERLAY")
    Skin.SetFontSize(text, size, opts.outline)
    text:SetShadowColor(0, 0, 0, 1)
    text:SetJustifyH(opts.justify or "LEFT")
    text:SetWordWrap(opts.wrap == true)
    Skin.SetColor(text, opts.color or Skin.COLORS.text)
    return text
end

function Skin.SetFontSize(text, size, outline)
    text:SetFont(Compat.BodyFont(), size, outline and "OUTLINE" or "")
    local shadow = size >= 16 and 2 or 1
    text:SetShadowOffset(shadow, -shadow)
end

function Skin.SetColor(region, color)
    if region:GetObjectType() == "FontString" then
        region:SetTextColor(color[1], color[2], color[3], color[4] or 1)
    else
        region:SetVertexColor(color[1], color[2], color[3], color[4] or 1)
    end
end

-- A crisp rectangular outline of `size` around a frame; returns an object with :SetColor(color).
function Skin.Border(frame, color, size, layer)
    size = size or 1
    local border = { edges = {} }
    local sides = {
        { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true },
        { "TOPLEFT", "BOTTOMLEFT", false }, { "TOPRIGHT", "BOTTOMRIGHT", false },
    }
    for i, side in ipairs(sides) do
        local edge = Skin.Texture(frame, layer or "BORDER", WHITE)
        edge:SetPoint(side[1])
        edge:SetPoint(side[2])
        if side[3] then edge:SetHeight(size) else edge:SetWidth(size) end
        border.edges[i] = edge
    end
    function border:SetColor(c)
        for _, edge in ipairs(self.edges) do Skin.SetColor(edge, c) end
    end
    border:SetColor(color or Skin.COLORS.goldDim)
    return border
end

-- A horizontal gold line that fades out at both ends.
function Skin.Divider(parent, width, alpha)
    local line = CreateFrame("Frame", nil, parent)
    line:SetSize(width or 200, 1)
    local gold = Skin.COLORS.goldDim
    local clear = { gold[1], gold[2], gold[3], 0 }
    local solid = { gold[1], gold[2], gold[3], alpha or 0.9 }
    local left = Skin.Gradient(line, "ARTWORK", "HORIZONTAL", clear, solid)
    left:SetPoint("TOPLEFT")
    left:SetPoint("BOTTOMRIGHT", line, "BOTTOM")
    local right = Skin.Gradient(line, "ARTWORK", "HORIZONTAL", solid, clear)
    right:SetPoint("TOPLEFT", line, "TOP")
    right:SetPoint("BOTTOMRIGHT")
    return line
end

-- A color darkened (f < 1) or lightened toward white (f > 1), with an optional alpha.
function Skin.Shade(color, f, alpha)
    local function Channel(v)
        if f <= 1 then return v * f end
        return v + (1 - v) * (f - 1)
    end
    return { Channel(color[1]), Channel(color[2]), Channel(color[3]), alpha or color[4] or 1 }
end

-- Frames made once and shown again on every redraw: pool:Reset() hides them all, pool:Get() hands
-- out the next one (built by build() when there are not enough).
function Skin.Pool(build)
    local pool = { items = {}, used = 0 }
    function pool:Reset()
        for _, item in ipairs(self.items) do item:Hide() end
        self.used = 0
    end
    function pool:Get()
        self.used = self.used + 1
        local item = self.items[self.used]
        if not item then
            item = build()
            self.items[self.used] = item
        end
        item:ClearAllPoints()
        item:Show()
        return item
    end
    return pool
end

---------------------------------------------------------------------------------------------------
-- Teams
---------------------------------------------------------------------------------------------------

-- A team's color as { r, g, b }, grey for no team.
function Skin.TeamColor(index, contest)
    local c = ns.Teams:Color(index, contest)
    if not c then return { 0.5, 0.5, 0.5 } end
    return { c.r, c.g, c.b }
end

-- The faction whose art a team shows: its own in Alliance vs Horde, otherwise by its color: a blue
-- team flies the Alliance's lion, a red one the Horde's crest. Other colors (and no team) get none.
function Skin.TeamFaction(index, contest)
    local faction = ns.Teams:Faction(index, contest)
    if faction then return faction end
    local c = ns.Teams:Color(index, contest)
    if not c then return nil end
    if c.b > 0.7 and c.r < 0.5 then return "Alliance" end
    if c.r > 0.7 and c.g < 0.5 and c.b < 0.5 then return "Horde" end
    return nil
end

-- A hanging banner in a team's color, with its faction's crest. banner:SetTeam(color, faction).
function Skin.Banner(parent, width)
    local height = width * 2
    local banner = CreateFrame("Frame", nil, parent)
    banner:SetSize(width, height)
    banner.cloth = Skin.Texture(banner, "ARTWORK", Skin.TEXTURES.bannerCloth)
    banner.cloth:SetAllPoints()
    banner.trim = Skin.Texture(banner, "OVERLAY", Skin.TEXTURES.bannerTrim, 1)
    banner.trim:SetAllPoints()
    -- The crest sits in the cloth's upper half (the cloth spans 75% of the width).
    banner.crest = Skin.Texture(banner, "OVERLAY", nil, 2)
    banner.crest:SetSize(width * 0.66, width * 0.66)
    banner.crest:SetPoint("CENTER", banner, "TOP", 0, -height * 0.4)

    function banner:SetTeam(color, faction)
        Skin.SetColor(self.cloth, Skin.Shade(color, 1.05))
        if faction and Skin.TEXTURES.crest[faction] then
            self.crest:SetTexture(Skin.TEXTURES.crest[faction])
            self.crest:Show()
        else
            self.crest:Hide()
        end
    end
    return banner
end

---------------------------------------------------------------------------------------------------
-- Controls
---------------------------------------------------------------------------------------------------

-- A dark panel with a gold edge and an optional title in the top left (panel.title).
function Skin.Panel(parent, title)
    local panel = CreateFrame("Frame", nil, parent, Compat.BackdropTemplate())
    if panel.SetBackdrop then
        panel:SetBackdrop({ bgFile = WHITE, edgeFile = Skin.TEXTURES.edge, edgeSize = 14,
            insets = { left = 3, right = 3, top = 3, bottom = 3 } })
        local bg, edge = Skin.COLORS.panel, Skin.COLORS.goldDim
        panel:SetBackdropColor(bg[1], bg[2], bg[3], bg[4])
        panel:SetBackdropBorderColor(edge[1], edge[2], edge[3], 1)
    end
    if title then
        panel.title = Skin.Text(panel, 15, { color = Skin.COLORS.gold })
        panel.title:SetPoint("TOPLEFT", 12, -10)
        panel.title:SetText(title)
    end
    return panel
end

-- A gold-edged button with a dark-gold face. button:SetActive(false) greys it out.
function Skin.Button(parent, text, width, onClick)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width or 120, 24)
    button.bg = Skin.Gradient(button, "BACKGROUND", "VERTICAL", { 0.22, 0.14, 0.04 }, { 0.5, 0.35, 0.09 })
    button.bg:SetAllPoints()
    button.border = Skin.Border(button, Skin.COLORS.gold)
    button.glow = Skin.Fill(button, "HIGHLIGHT", 1, 0.85, 0.4, 0.15)
    button.glow:SetAllPoints()
    button.label = Skin.Text(button, 12, { color = Skin.COLORS.goldBright, justify = "CENTER" })
    button.label:SetPoint("LEFT", 4, 0)
    button.label:SetPoint("RIGHT", -4, 0)
    button.label:SetText(text)
    button:SetScript("OnClick", function(self) ns.SafeCall("button " .. tostring(self.label:GetText()), self.onClick) end)
    button.onClick = onClick

    function button:SetActive(active)
        self:SetEnabled(active)
        self:SetAlpha(active and 1 or 0.45)
    end
    return button
end

-- A slim vertical scrollbar. bar:Update(max, value) sets its range without calling onScroll.
function Skin.Scrollbar(parent, onScroll)
    local bar = CreateFrame("Slider", nil, parent)
    bar:EnableMouse(true)
    bar:SetOrientation("VERTICAL")
    bar:SetWidth(8)
    bar:SetValueStep(1)
    bar:SetObeyStepOnDrag(true)
    bar.track = Skin.Fill(bar, "BACKGROUND", 0, 0, 0, 0.5)
    bar.track:SetAllPoints()
    local dim = Skin.COLORS.goldDim
    bar.thumb = Skin.Fill(bar, "OVERLAY", dim[1], dim[2], dim[3], 1)
    bar.thumb:SetSize(8, 28)
    bar:SetThumbTexture(bar.thumb)
    bar:SetScript("OnValueChanged", function(_, value)
        if not bar.quiet then ns.SafeCall("scrollbar", onScroll, math.floor((value or 0) + 0.5)) end
    end)
    function bar:Update(max, value)
        self.quiet = true
        self:SetMinMaxValues(0, max)
        self:SetValue(value)
        self.quiet = false
        self:SetShown(max > 0)
    end
    return bar
end

-- A vertical scroll area. A page lays its content out on area.child (as wide as
-- area:ContentWidth()), then calls area:SetContentHeight(height). The position survives redraws.
function Skin.ScrollArea(parent)
    local area = CreateFrame("Frame", nil, parent)
    local scroll = CreateFrame("ScrollFrame", nil, area)
    scroll:SetPoint("TOPLEFT")
    scroll:SetPoint("BOTTOMRIGHT", -14, 0)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(1, 1)
    scroll:SetScrollChild(child)
    area.scroll, area.child, area.offset, area.max = scroll, child, 0, 0
    area.bar = Skin.Scrollbar(area, function(value) area:ScrollTo(value) end)
    area.bar:SetPoint("TOPRIGHT", 0, 0)
    area.bar:SetPoint("BOTTOMRIGHT", 0, 0)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(_, delta) area:ScrollTo(area.offset - delta * 48) end)

    function area:ContentWidth()
        return math.max(1, scroll:GetWidth() or 0)
    end
    function area:ScrollTo(y)
        self.offset = math.max(0, math.min(self.max, math.floor(y or 0)))
        scroll:SetVerticalScroll(self.offset)
        self.bar:Update(self.max, self.offset)
    end
    function area:SetContentHeight(height)
        child:SetWidth(self:ContentWidth())
        child:SetHeight(math.max(1, height))
        self.max = math.max(0, math.floor(height - (scroll:GetHeight() or 0)))
        self:ScrollTo(self.offset)
    end
    return area
end

-- A dropdown: the chosen item, and a list to pick from. dropdown:SetItems(items, value) with
-- items = { { value = v, text = t }, ... }; onSelect(value) runs when the player picks one.
local MENU_ROWS, MENU_ROW_HEIGHT = 14, 20
local openMenu

function Skin.Dropdown(parent, width, caption, onSelect)
    local dropdown = CreateFrame("Button", nil, parent)
    dropdown:SetSize(width, 24)
    dropdown.bg = Skin.Gradient(dropdown, "BACKGROUND", "VERTICAL", { 0.04, 0.035, 0.03, 0.95 }, { 0.15, 0.12, 0.08, 0.95 })
    dropdown.bg:SetAllPoints()
    dropdown.border = Skin.Border(dropdown, Skin.COLORS.goldDim)
    dropdown.glow = Skin.Fill(dropdown, "HIGHLIGHT", 1, 0.85, 0.4, 0.08)
    dropdown.glow:SetAllPoints()
    dropdown.arrow = Skin.Texture(dropdown, "ARTWORK", Skin.TEXTURES.arrow)
    dropdown.arrow:SetSize(14, 14)
    dropdown.arrow:SetPoint("RIGHT", -5, -2)
    dropdown.text = Skin.Text(dropdown, 12)
    dropdown.text:SetPoint("LEFT", 8, 0)
    dropdown.text:SetPoint("RIGHT", dropdown.arrow, "LEFT", -4, 2)
    dropdown.caption = Skin.Text(dropdown, 11, { color = Skin.COLORS.label })
    dropdown.caption:SetPoint("BOTTOMLEFT", dropdown, "TOPLEFT", 1, 3)
    dropdown.caption:SetText(caption or "")

    local menu = CreateFrame("Frame", nil, dropdown, Compat.BackdropTemplate())
    menu:SetFrameStrata("TOOLTIP")
    menu:SetPoint("TOPLEFT", dropdown, "BOTTOMLEFT", 0, -2)
    menu:SetWidth(width)
    if menu.SetBackdrop then
        menu:SetBackdrop({ bgFile = WHITE, edgeFile = Skin.TEXTURES.edge, edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 } })
        menu:SetBackdropColor(0.05, 0.045, 0.04, 0.97)
        local edge = Skin.COLORS.gold
        menu:SetBackdropBorderColor(edge[1], edge[2], edge[3], 1)
    end
    menu:Hide()
    menu.owner, menu.rows, menu.offset = dropdown, {}, 0
    menu:EnableMouseWheel(true)
    menu:SetScript("OnMouseWheel", function(_, delta) dropdown:FillMenu(menu.offset - delta * 3) end)
    menu:SetScript("OnHide", function() if openMenu == menu then openMenu = nil end end)
    dropdown.menu = menu

    function dropdown:SetItems(items, value)
        self.items, self.value = items, value
        local shown = ""
        for _, item in ipairs(items) do
            if item.value == value then shown = item.text end
        end
        self.text:SetText(shown)
    end

    function dropdown:FillMenu(offset)
        local items = self.items or {}
        local visible = math.min(#items, MENU_ROWS)
        menu.offset = math.max(0, math.min(#items - visible, offset or 0))
        menu:SetHeight(visible * MENU_ROW_HEIGHT + 8)
        for i = 1, math.max(visible, #menu.rows) do
            local row, item = menu.rows[i], i <= visible and items[menu.offset + i]
            if item then
                if not row then
                    row = CreateFrame("Button", nil, menu)
                    row:SetHeight(MENU_ROW_HEIGHT)
                    row:SetPoint("TOPLEFT", 4, -4 - (i - 1) * MENU_ROW_HEIGHT)
                    row:SetPoint("TOPRIGHT", -4, -4 - (i - 1) * MENU_ROW_HEIGHT)
                    row.glow = Skin.Fill(row, "HIGHLIGHT", 1, 0.85, 0.4, 0.15)
                    row.glow:SetAllPoints()
                    row.text = Skin.Text(row, 12)
                    row.text:SetPoint("LEFT", 6, 0)
                    row.text:SetPoint("RIGHT", -6, 0)
                    row:SetScript("OnClick", function(r)
                        menu:Hide()
                        dropdown:SetItems(dropdown.items, r.value)
                        ns.SafeCall("dropdown " .. tostring(caption), onSelect, r.value)
                    end)
                    menu.rows[i] = row
                end
                row.value = item.value
                row.text:SetText(item.text)
                Skin.SetColor(row.text, item.value == self.value and Skin.COLORS.gold or Skin.COLORS.text)
                row:Show()
            elseif row then
                row:Hide()
            end
        end
    end

    dropdown:SetScript("OnClick", function()
        if menu:IsShown() then
            menu:Hide()
            return
        end
        if openMenu then openMenu:Hide() end
        dropdown:FillMenu(0)
        menu:Show()
        openMenu = menu
    end)
    return dropdown
end

-- A click anywhere else closes an open dropdown.
ns.Events:On("GLOBAL_MOUSE_DOWN", Skin, function()
    if openMenu and not openMenu:IsMouseOver() and not openMenu.owner:IsMouseOver() then openMenu:Hide() end
end)

---------------------------------------------------------------------------------------------------
-- Page content: headings and paragraphs laid out top-down on a scroll area
---------------------------------------------------------------------------------------------------

-- A heading: text in gold with a line under it. Returns its height.
function Skin.Heading(pool, parent, x, y, width, text, right)
    local heading = pool:Get()
    heading:SetParent(parent)
    heading:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
    heading:SetSize(width, 26)
    heading.text:SetText(text)
    heading.right:SetText(right or "")
    return 26
end

function Skin.HeadingBuilder(parent)
    return function()
        local heading = CreateFrame("Frame", nil, parent)
        heading.text = Skin.Text(heading, 15, { color = Skin.COLORS.gold })
        heading.text:SetPoint("BOTTOMLEFT", 2, 6)
        heading.right = Skin.Text(heading, 12, { color = Skin.COLORS.muted, justify = "RIGHT" })
        heading.right:SetPoint("BOTTOMRIGHT", -2, 7)
        heading.line = Skin.Fill(heading, "ARTWORK", Skin.COLORS.goldDim[1], Skin.COLORS.goldDim[2], Skin.COLORS.goldDim[3], 0.6)
        heading.line:SetPoint("BOTTOMLEFT")
        heading.line:SetPoint("BOTTOMRIGHT")
        heading.line:SetHeight(1)
        return heading
    end
end

-- A paragraph that wraps to `width`, optionally with a gold bullet. Returns its height.
function Skin.Paragraph(pool, parent, x, y, width, text, opts)
    opts = opts or {}
    local paragraph = pool:Get()
    paragraph:SetParent(parent)
    paragraph:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
    local indent = opts.bullet and 14 or 0
    paragraph.bullet:SetShown(opts.bullet == true)
    Skin.SetFontSize(paragraph.text, opts.size or 12)
    Skin.SetColor(paragraph.text, opts.color or Skin.COLORS.text)
    paragraph.text:ClearAllPoints()
    paragraph.text:SetPoint("TOPLEFT", indent, 0)
    paragraph.text:SetWidth(math.max(1, width - indent))
    paragraph.text:SetText(text)
    local height = math.max(14, math.ceil(paragraph.text:GetStringHeight() or 14))
    paragraph:SetSize(width, height)
    return height
end

function Skin.ParagraphBuilder(parent)
    return function()
        local paragraph = CreateFrame("Frame", nil, parent)
        paragraph.text = Skin.Text(paragraph, 12, { wrap = true })
        local gold = Skin.COLORS.gold
        paragraph.bullet = Skin.Fill(paragraph, "ARTWORK", gold[1], gold[2], gold[3], 1)
        paragraph.bullet:SetSize(4, 4)
        paragraph.bullet:SetPoint("TOPLEFT", 3, -5)
        return paragraph
    end
end

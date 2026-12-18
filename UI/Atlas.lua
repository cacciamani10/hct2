-- UI/Atlas.lua
-- Shared, pooled drawing primitives. Layout is in reference pixels, before the window's UI scale.
-- The atlas rectangles use source pixels so adjacent pieces can be matched without rounding UVs.
local _, ns = ...
local Skin, Util = ns.Skin, ns.Util
local A = {}
A.__index = A
ns.Atlas = A

local C = {
    gold = { 1, .82, .22 }, light = { 1, .90, .52 }, white = { 1, .98, .93 },
    muted = { .78, .74, .67 }, ink = { .09, .035, .008 }, green = { .51, 1, .26 },
    red = { 1, .42, .35 }, blue = { .45, .78, 1 }, amber = { 1, .67, .21 },
    line = { .79, .68, .47, .37 }, brown = { .28, .13, .02, .68 },
}
A.C = C
local sizes = {
    Window = { 2048, 1024 }, Panels = { 1536, 1024 }, Classes = { 1536, 1024 },
    Icons = { 1254, 1254 }, Symbols = { 1254, 1254 }, Portraits = { 1254, 1254 },
}
local files = {}
for name in pairs(sizes) do files[name] = Skin.Media("Tracker/" .. name .. ".tga") end

local icons = {
    lion={59,34,317,343}, horde={361,40,593,337}, eagle={649,38,923,344}, wolf={953,40,1219,340},
    person={62,385,288,620}, checked={363,382,597,610}, box={670,391,893,608}, badge={953,370,1216,632},
    on={73,692,284,909}, off={366,693,579,906}, alive={674,695,877,905}, skull={974,665,1187,932},
    swords={18,963,346,1205}, arrow={382,1006,585,1181}, sync={652,962,904,1214}, star={947,959,1211,1215},
}
local symbols = {
    scroll={27,39,320,320}, trophy={332,45,624,316}, level={643,29,921,321}, wreath={934,35,1239,319},
    bounty={25,329,318,622}, gear={328,332,615,618}, chart={635,345,928,609}, flag={949,322,1237,619},
    group={15,632,312,922}, mail={324,639,620,930}, crown={632,627,940,927}, notes={952,622,1232,923},
    dungeon={12,938,311,1237}, raid={315,934,630,1240}, attunement={638,937,929,1236}, profession={934,943,1249,1243},
}
local classes = {
    WARRIOR={216,19,538,344}, ROGUE={626,31,950,343}, HUNTER={1021,26,1347,350},
    DRUID={222,364,523,660}, MAGE={590,359,926,676}, SHAMAN={1020,352,1338,681},
    WARLOCK={207,686,531,1001}, PRIEST={577,685,960,997}, PALADIN={1021,675,1339,998},
}
local alias = { milestone="crown", feat="star", achievement="trophy", death="skull", joined="group" }
local faces = { Human=0, Dwarf=1, NightElf=2, Gnome=3, Orc=8, Scourge=9, Undead=9, Tauren=10, Troll=11 }
local crests = { "lion", "horde", "eagle", "wolf" }
local colors = { C.blue, C.red, C.green, C.amber }
local bands = { 202, 307, 415, 521 }

function A.Team(index)
    local side = Skin.TeamFaction(index)
    local id = side == "Alliance" and 1 or side == "Horde" and 2 or index or 1
    return crests[id], colors[id], id
end

-- Keep the blue side on the left everywhere, including custom-named red vs blue contests.
function A.Order()
    local order = {}
    for i = 1, ns.Teams:Count() do order[i] = i end
    if order[2] and Skin.TeamFaction(2) == "Alliance" then order[1], order[2] = 2, 1 end
    return order
end

function A.Place(item, parent, x, y, w, h)
    item:ClearAllPoints()
    item:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
    item:SetSize(math.max(1, w), math.max(1, h))
    return item
end

function A.New(parent)
    local root = CreateFrame("Frame", nil, parent)
    root:SetAllPoints(parent)
    return setmetatable({ root = root, pools = {} }, A)
end

function A:Begin(w, h)
    self.w, self.h = w, h
    -- Hiding a slider during its OnValueChanged handler interrupts a drag. Retire only
    -- controls that weren't reused, after positioning the new contents.
    for _, pool in pairs(self.pools) do pool.previous, pool.used = pool.used, 0 end
end

function A:Finish()
    for _, pool in pairs(self.pools) do
        for i = pool.used + 1, pool.previous or 0 do pool.items[i]:Hide() end
    end
end

local function Get(self, kind, build, x, y, w, h)
    local pool = self.pools[kind]
    if not pool then
        pool = Skin.Pool(function() return build(self.root) end)
        self.pools[kind] = pool
    end
    return A.Place(pool:Get(), self.root, x, y, w, h)
end

local function NewText(root) return Skin.Text(root, 20) end
function A:Text(x, y, w, h, value, size, color, align, wrap)
    local label = Get(self, "text", NewText, x, y, w, h)
    size, color = size or 20, color or C.white
    local ink = color == C.ink
    local flags = size >= 26 and not ink and "OUTLINE" or ""
    label:SetFont(ns.Compat.BodyFont(), size, flags)
    label:SetJustifyH(align or "LEFT")
    label:SetJustifyV("MIDDLE")
    label:SetWordWrap(wrap == true)
    label:SetShadowOffset(ink and 0 or 1.5, ink and -1 or -2)
    if ink then label:SetShadowColor(1, .93, .59, .55) else label:SetShadowColor(0, 0, 0, 1) end
    Skin.SetColor(label, color)
    label:SetText(tostring(value or ""))
    if not wrap and size > 16 then
        local measured = label:GetUnboundedStringWidth() or 0
        if measured > w then
            label:SetFont(ns.Compat.BodyFont(), math.max(16, math.floor(size * w / measured)), flags)
        end
    elseif wrap then
        while size > 16 and label:GetStringHeight() > h do
            size = size - 1
            label:SetFont(ns.Compat.BodyFont(), size, flags)
        end
    end
    return label
end

local function NewTexture(root) return Skin.Texture(root, "ARTWORK") end
local function Texture(self, x, y, w, h, z)
    local t = Get(self, "texture", NewTexture, x, y, w, h)
    t:SetDrawLayer("ARTWORK", z or 0)
    t:SetVertexColor(1, 1, 1, 1)
    t:SetDesaturated(false)
    return t
end

function A:Fill(x, y, w, h, color, z)
    local t = Texture(self, x, y, w, h, z)
    t:SetTexture(Skin.TEXTURES.white)
    t:SetTexCoord(0, 1, 0, 1)
    t:SetVertexColor(color[1], color[2], color[3], color[4] or 1)
    return t
end

function A:Art(x, y, w, h, file, left, top, right, bottom, z)
    local t = Texture(self, x, y, w, h, z)
    local sw, sh = sizes[file][1], sizes[file][2]
    t:SetTexture(files[file])
    t:SetTexCoord(left / sw, right / sw, top / sh, bottom / sh)
    return t
end

function A:Icon(key, x, y, size, height, z)
    key = alias[key] or key
    local file = classes[key] and "Classes" or symbols[key] and "Symbols" or "Icons"
    local r = classes[key] or symbols[key] or icons[key] or icons.person
    return self:Art(x, y, size, height or size, file, r[1], r[2], r[3], r[4], z or 3)
end

function A:Portrait(char, x, y, size)
    local face = faces[char.race]
    if not face then return self:Icon(char.class, x, y, size) end
    local sex = ns.Compat.PortraitSex(char.guid)
    if sex == 3 or (not sex and char.race == "NightElf") then face = face + 4 end
    local u, v = 14 + (face % 4) * 308, 13 + math.floor(face / 4) * 308
    local t = self:Art(x, y, size, size, "Portraits", u, v, u+302, v+302, 1)
    t:SetDesaturated(char.isDead == true)
    return t
end

-- Nine slices keep the trim and bevels a constant thickness on variable-height panels.
function A:Panel(x, y, w, h, title, icon)
    local edge = 20
    local ax, ay = { 366,386,1434,1454 }, { 294,314,421,441 }
    local xx, yy = { x,x+edge,x+w-edge,x+w }, { y,y+edge,y+h-edge,y+h }
    for i=1,3 do
        for j=1,3 do
            self:Art(xx[i], yy[j], xx[i+1]-xx[i], yy[j+1]-yy[j],
                "Window", ax[i], ay[j], ax[i+1], ay[j+1], -6)
        end
    end
    if title then
        if icon then self:Icon(icon, x+19, y+11, 35) end
        local pad = icon and 65 or 23
        self:Text(x+pad, y+5, w-pad-22, 47, title, 26, C.light)
        self:Fill(x+10, y+54, w-20, 1, C.line)
    end
end

function A:Band(x, y, w, h, index, iconHeight)
    local crest, color, id = A.Team(index)
    local tall = iconHeight or h-6
    local edge = .34*h
    self:Art(x, y, edge, h, "Panels", 11, bands[id], 46, bands[id]+100, -3)
    self:Art(x+edge, y, w-edge*2, h, "Panels", 46, bands[id], 1490, bands[id]+100, -3)
    self:Art(x+w-edge, y, edge, h, "Panels", 1490, bands[id], 1525, bands[id]+100, -3)
    self:Icon(crest, x+14, y+(h-tall)/2, tall*.86, tall)
    return color
end

function A:Selected(x, y, w, h)
    return self:Art(x, y, w, h, "Window", 374, 538, 1445, 571, -1)
end

function A:Progress(x, y, w, h, part, total, label)
    self:Fill(x, y, w, h, { .59, .41, .13 }, -3)
    self:Fill(x+1, y+1, w-2, h-2, { .028, .023, .02 }, -2)
    if total > 0 and part > 0 then
        self:Art(x+1, y+1, math.min(1,part/total)*(w-2), h-2, "Panels", 14, 965, 1522, 1005, -1)
    end
    if label then self:Text(x+6, y, w-12, h, label, 18, C.white, "CENTER") end
end

local function NewHit(root)
    local b = CreateFrame("Button", nil, root)
    local glow = Skin.Fill(b, "HIGHLIGHT", 1, .82, .29, .14)
    glow:SetAllPoints()
    b:SetScript("OnClick", function(button)
        GameTooltip:Hide()
        if button.click then ns.SafeCall("Tracker:Click", button.click) end
    end)
    b:SetScript("OnEnter", function(button)
        if not button.tip then return end
        GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
        for line in button.tip:gmatch("[^\n]+") do
            GameTooltip:AddLine(line, 1, .91, .69, true)
        end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

function A:Hit(x, y, w, h, click, tip)
    local b = Get(self, "button", NewHit, x, y, w, h)
    b.click, b.tip = click, tip
    b:EnableMouseWheel(self.wheel ~= nil)
    b:SetScript("OnMouseWheel", self.wheel)
    return b
end

function A:Button(x, y, w, h, label, click, tip)
    self:Art(x, y, w, h, "Window", 644, 111, 866, 167, -1)
    self:Text(x+9, y, w-18, h, label, 20, click and C.white or C.muted, "CENTER")
    return self:Hit(x, y, w, h, click, tip)
end

-- A bounded list uses only the visible row controls. Each list has independent wheel/slider state.
local function NewSlider(root)
    local bar
    bar = Skin.Scrollbar(root, function(value) bar.change(value) end)
    return bar
end

function A:List(state, key, x, y, w, h, height, count, draw)
    local visible = math.max(1, math.floor(h/height))
    local max = math.max(0, count-visible)
    local function Clamp(n) return math.min(max, math.max(0, math.floor(n or 0))) end
    state[key] = Clamp(state[key])
    local function Change(n)
        if Clamp(n) == state[key] then return end
        state[key] = Clamp(n)
        ns.MainWindow:RenderContent()
    end
    self.wheel = function(_, delta) Change(state[key] - delta * (visible > 6 and 3 or 1)) end
    local surface = Get(self, "wheel", function(root)
        local f = CreateFrame("Frame", nil, root)
        f:EnableMouseWheel(true)
        return f
    end, x, y, w, h)
    surface:SetScript("OnMouseWheel", self.wheel)
    if max > 0 then
        local slider = Get(self, "slider", NewSlider, x+w-10, y+2, 9, h-4)
        slider.change = Change
        slider:Update(max, state[key])
        w = w - 15
    end
    for i = 1, math.min(count, visible) do
        local ry = y + (i-1)*height
        if i%2 == 0 then self:Fill(x, ry, w, height, { 1, .94, .81, .035 }, -4) end
        self:Fill(x+3, ry+height-1, w-6, 1, C.line, -3)
        draw(state[key]+i, ry, w, i)
    end
    self.wheel = nil
    surface.visible = visible
    return surface
end

local function NewSelect(root)
    local dropdown
    dropdown = Skin.Dropdown(root, 180, "", function(value) dropdown.choose(value) end)
    dropdown:SetScale(1.6)
    dropdown:SetScript("OnHide", function() dropdown.menu:Hide() end)
    return dropdown
end
function A:Select(x, y, w, items, value, choose)
    local d = Get(self, "select", NewSelect, x/1.6, y/1.6, w/1.6, 24)
    d.menu:SetWidth(math.max(235, w/1.6))
    d.menu:ClearAllPoints()
    if y > self.h/2 and y+52+32*math.min(14,#items) > self.h then
        d.menu:SetPoint("BOTTOMLEFT", d, "TOPLEFT", 0, 2)
    else
        d.menu:SetPoint("TOPLEFT", d, "BOTTOMLEFT", 0, -2)
    end
    d.choose = choose
    d:SetItems(items, value)
    return d
end

function A:Sidebar(title)
    self:Art(-2, 0, 290, self.h, "Window", 70, 184, 359, 963, -6)
    self:Text(31, 20, 232, 48, title, 30, C.ink)
    self:Fill(23, 68, 243, 1.5, C.brown)
    self.menuY = 77
end

function A:Option(label, icon, selected, action, tip, height)
    local y, h = self.menuY, height or 60
    if selected then
        self:Art(18, y, 19, h-5, "Panels", 12, 890, 38, 956, -3)
        self:Art(37, y, 212, h-5, "Panels", 208, 890, 1328, 956, -3)
        self:Art(249, y, 19, h-5, "Panels", 1498, 890, 1524, 956, -3)
        self:Fill(22, y+5, 242, h-15, { 1, .79, .14, .50 }, -2)
    end
    local s = math.min(42, h-12)
    self:Icon(icon, 49-s/2, y+(h-5-s)/2, s)
    self:Text(80, y, 183, h-5, label, 22, C.ink)
    self:Fill(25, y+h-3, 236, 1, C.brown)
    self.menuY = y + h
    return self:Hit(18, y, 250, h-4, action, tip or label)
end

function A:Subheading(title)
    self:Text(31, self.menuY+8, 229, 44, title, 24, C.ink)
    self:Fill(25, self.menuY+52, 236, 1, C.brown)
    self.menuY = self.menuY+59
end

function A:Toggle(label, on, click, radio)
    local y, h = self.menuY, 41
    self:Icon(radio and (on and "on" or "off") or (on and "checked" or "box"), 31, y+6, 29)
    self:Text(68, y, 195, h, label, 20, C.ink)
    self.menuY = y+h
    return self:Hit(21, y, 244, h, click)
end

function A:Empty(message, x, y, w, h)
    self:Text(x+24, y, w-48, h, message, 21, C.muted, "CENTER", true)
end

function A:JoinPrompt(title)
    self:Sidebar(title)
    self:Option("Open Contest", "flag", true, function() ns.MainWindow:Show("contest") end)
    self:Panel(296, 0, self.w-296, self.h, "No active contest", "swords")
    self:Empty("Join a friend’s contest or create your own to see " .. title:lower() .. " here.",
        296, 55, self.w-296, self.h-145)
end

-- Character totals and team rosters are always projections of the same scoring snapshot.
function A.Entries(standings, includeExcluded)
    local list = {}
    for guid, char in pairs(ns.Store:Characters()) do
        local owner = standings.users[char.owner]
        local score = standings.characters[guid]
        if owner and (score or includeExcluded) then
            list[#list+1] = { guid=guid, char=char, score=score, team=owner.team, points=score and score.total or 0 }
        end
    end
    table.sort(list, function(a, b)
        if (a.score == nil) ~= (b.score == nil) then return a.score ~= nil end
        if a.points ~= b.points then return a.points > b.points end
        if (a.char.level or 0) ~= (b.char.level or 0) then return (a.char.level or 0) > (b.char.level or 0) end
        return a.guid < b.guid
    end)
    for i, entry in ipairs(list) do
        local previous = list[i-1]
        entry.rank = previous and previous.points == entry.points and previous.rank or i
    end
    return list
end

function A.CharacterTip(entry)
    local char, b = entry.char, entry.score
    local text = ns.Widgets.CharacterName(char) .. "\n" .. char.owner
    if entry.team then text = text .. "  ·  " .. ns.Teams:Colored(entry.team) end
    if not b then return text .. "\nExcluded by the contest’s faction rule." end
    text = text .. string.format("\nLevel points   %s\nAchievements   %s\nBounties   %s\nFeats   %s\nTotal   %s",
        Util.FormatNumber(b.level), Util.FormatNumber(b.achievements), Util.FormatNumber(b.bounties),
        Util.FormatNumber(b.feats), Util.FormatNumber(b.total))
    if char.isDead then
        text = text .. string.format("\nDied at level %s on %s\n%s points lost", char.diedLevel or char.level or "?",
            Util.FormatDate(char.diedAt), Util.FormatNumber(b.lost))
    end
    return text
end

function A.OpenAchievements(guid)
    local state = ns.MainWindow:GetPage("achievements").state
    state.character, state.section, state.category, state.offset = guid, "category", "all", 0
    ns.MainWindow:Show("achievements")
end

function A:Scores(x, y, w, h, standings)
    local order, solo = A.Order(), ns.Teams:IsSolo()
    local count = solo and math.min(3, #standings.ranking) or #order
    local cards = { list = {} }
    local versus = count == 2 and not solo
    -- Only stretch the cloth behind the labels. Keep both crests and the swords in proportion.
    local middle, side = h*1.87, h*1.39
    local space = (w-middle)/2-side
    cards.versus = self:Art(x+(w-middle)/2, y, middle, h, "Window", 799, 181, 999, 288, -4)
    cards.versus:SetShown(versus)
    if versus then
        self:Art(x, y, side, h, "Window", 366, 181, 522, 288, -4)
        self:Art(x+side, y, space, h, "Window", 522, 181, 799, 288, -4)
        self:Art(x+(w+middle)/2, y, space, h, "Window", 999, 181, 1304, 288, -4)
        self:Art(x+w-side, y, side, h, "Window", 1304, 181, 1453, 288, -4)
    end
    for i=1,count do
        local index = solo and i or order[i]
        local tag = standings.ranking[i]
        local name = solo and (tag:match("^[^#]+") or tag) or ns.Teams:Name(index)
        local points = solo and standings.users[tag].points or standings.teams[index].points
        local bx, bw = x+(i-1)*w/count, w/count
        local tx, tw = bx+85, bw-104
        local color = C.light
        if versus then
            tx, tw = x + (i == 1 and side or (w+middle)/2), space
            color = i == 1 and C.gold or {1,.68,.6}
        elseif solo then
            self:Art(bx, y, bw-4, h, "Panels", 11,639,1525,755,-4)
            self:Icon("crown", bx+18, y+h/2-28, 58)
            name = Util.Ordinal(standings.users[tag].rank) .. "   " .. name
        else
            local size = math.min(h-19, bw*.23)
            color = self:Band(bx, y, bw-4, h, index, size)
            tx, tw = bx+size*.86+22, bw-size*.86-42
        end
        local roster = ns.MainWindow.current.key == "teams"
        local card = self:Hit(bx+8, y+6, bw-16, h-12, function()
            if roster then
                local s = ns.MainWindow:GetPage("characters").state
                s.team, s.offsets = index, {}
                ns.MainWindow:Show("characters")
            else
                ns.MainWindow:GetPage("teams").state.section = "overview"
                ns.MainWindow:Show("teams")
            end
        end, name .. (roster and "\nView characters" or "\nView roster"))
        card.name = self:Text(tx, y+6, tw, h*.42, name, 31, color, "CENTER")
        self:Fill(tx+10, y+h*.48, tw-20, 1, C.line)
        self:Text(tx, y+h*.48, tw, h*.45, Util.FormatNumber(points), 37, C.gold, "CENTER")
        cards.list[index] = card
    end
    return cards
end

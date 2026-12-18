-- UI/MainWindow.lua
-- One movable, resizable window. The masthead and tabs stay put while switching pages.
local _, ns = ...
local Atlas, Util = ns.Atlas, ns.Util
local C = Atlas.C
local MainWindow = ns:NewModule("MainWindow")
ns.MainWindow = MainWindow
MainWindow.pages = {}

local FRAME_NAME = "HardcoreChallengeTrackerWindow"
local MIN_WIDTH, MIN_HEIGHT = 860, 580
local DEFAULT_WIDTH, DEFAULT_HEIGHT = 940, 640

function MainWindow:RegisterPage(page)
    assert(page.key and page.title and page.Render, "page needs key, title and Render")
    page.state = page.state or {}
    self.pages[#self.pages+1] = page
    table.sort(self.pages, function(a,b) return a.order < b.order end)
end

function MainWindow:GetPage(key)
    for _, page in ipairs(self.pages) do
        if page.key == key then return page end
    end
end

function MainWindow:OnEnable()
    self.changes = {}
    self.refresh = Util.Debounce(1, function()
        local changes = self.changes
        self.changes = {}
        ns.SafeCall("MainWindow:Refresh", self.Refresh, self, changes)
    end)
    ns.Events:Subscribe(ns.MSG.DATA_CHANGED, self, function(_, kind, key)
        if not self:IsShown() then return end
        self.changes[#self.changes+1] = { kind=kind, key=key }
        self.refresh()
    end)
end

function MainWindow:Build()
    local status = ns.Store.settings.window
    local frame = CreateFrame("Frame", FRAME_NAME, UIParent)
    frame:SetFrameStrata("FULLSCREEN_DIALOG")
    frame:SetFrameLevel(100)
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:SetResizable(true)
    ns.Compat.SetResizeBounds(frame, MIN_WIDTH, MIN_HEIGHT)
    frame:SetSize(math.max(tonumber(status.width) or DEFAULT_WIDTH, MIN_WIDTH),
        math.max(tonumber(status.height) or DEFAULT_HEIGHT, MIN_HEIGHT))
    if tonumber(status.left) and tonumber(status.top) then
        frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", status.left, status.top)
    else
        frame:SetPoint("CENTER")
    end
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(f) f:StartMoving() end)
    frame:SetScript("OnDragStop", function(f) f:StopMovingOrSizing() self:SavePosition() end)
    frame:SetScript("OnHide", function() self.current = nil GameTooltip:Hide() end)
    frame:SetScript("OnSizeChanged", function() self.resize = true end)
    frame:SetScript("OnUpdate", function(_, elapsed) self:OnUpdate(elapsed) end)
    table.insert(UISpecialFrames, FRAME_NAME)
    self.frame = frame
    self.canvas = CreateFrame("Frame", nil, frame)
    self.canvas:SetPoint("TOPLEFT")
    self.chrome = Atlas.New(self.canvas)
    self.content = CreateFrame("Frame", nil, self.canvas)
    local grip = CreateFrame("Button", nil, frame)
    grip:SetFrameLevel(frame:GetFrameLevel()+10)
    grip:SetSize(17,17)
    grip:SetPoint("BOTTOMRIGHT", -6, 6)
    grip:SetNormalTexture(ns.Skin.TEXTURES.grip)
    grip:SetHighlightTexture(ns.Skin.TEXTURES.gripHighlight)
    grip:SetPushedTexture(ns.Skin.TEXTURES.gripDown)
    grip:SetScript("OnMouseDown", function() frame:StartSizing("BOTTOMRIGHT") end)
    grip:SetScript("OnMouseUp", function() frame:StopMovingOrSizing() self:SavePosition() end)
    self:Layout()
end

function MainWindow:SavePosition()
    local f, s = self.frame, ns.Store.settings.window
    s.left, s.top = f:GetLeft(), f:GetTop()
    s.width, s.height = f:GetWidth(), f:GetHeight()
end

function MainWindow:Layout()
    local width, height = self.frame:GetWidth(), self.frame:GetHeight()
    if width < MIN_WIDTH-1 or height < MIN_HEIGHT-1 then width, height = DEFAULT_WIDTH, DEFAULT_HEIGHT end
    local scale = math.min(width/1424, height/968, 1.2)
    local w, h = width/scale, height/scale
    self.canvas:SetScale(scale)
    self.canvas:SetSize(w,h)
    self.w, self.h = w-44, h-190
    Atlas.Place(self.content, self.canvas, 20, 166, self.w, self.h)
end

function MainWindow:SyncStatus()
    if not ns.Store:Contest() or not ns.Player:IsMember() then return "gray", "No contest" end
    local ok, reason = ns.Sync:CanSend()
    if not ok then return "yellow", "Sync paused", reason end
    local online = #ns.Lobby:OnlineMembers()
    if online == 0 then return "yellow", "No one else online" end
    local channels = {}
    if #ns.Sync:MemberFriends() > 0 then channels[#channels+1] = "Battle.net" end
    if ns.Compat.GuildName() then channels[#channels+1] = "Guild" end
    return "green", string.format("Live  ·  %d %s online", online, Util.Plural(online, "player")), table.concat(channels, " + ")
end

function MainWindow:StandingsText()
    if not ns.Store:Contest() then return "Not in a contest yet." end
    local standings = ns.Scoring.Standings()
    local parts = {}
    if ns.Teams:IsSolo() then
        -- The top three, and where we stand if we're not among them.
        local me = ns.Player.battleTag
        for i, tag in ipairs(standings.ranking) do
            local user = standings.users[tag]
            if i <= 3 or tag == me then
                local name = tag == me and "You" or tag:match("^[^#]+")
                parts[#parts + 1] = string.format("%s %s %d", ns.Util.Ordinal(user.rank), name, user.points)
            end
        end
        return table.concat(parts, "     ")
    end
    for _, team in ipairs(standings.teams) do
        parts[#parts + 1] = ns.Teams:Colored(team.index) .. " " .. team.points
    end
    return table.concat(parts, "   vs   ")
end

function MainWindow:UpdateStatus()
    if not self.frame then return end
    local a = self.chrome
    local w, h = self.w+44, self.h+190
    a:Begin(w,h)
    -- Sample the blank stone, surround, skull, and individual tabs independently.
    a:Art(11, 12, w-22, h-24, "Window", 414, 307, 1390, 427, -8)
    a:Art(0, 150, 18, h-173, "Window", 53, 183, 71, 951, -7)
    a:Art(w-22, 148, 22, h-171, "Window", 1454, 183, 1476, 951, -7)
    a:Art(0, h-24, w, 24, "Window", 53, 960, 1476, 984, -6)
    a:Art(173, 0, w-221, 96, "Window", 225, 16, 1428, 112, -6)
    a:Art(w-48, 0, 54, 153, "Window", 1428, 16, 1482, 169, -5)
    a:Art(w-184, 94, 168, 59, "Window", 1296, 110, 1450, 169, -4)
    a:Art(-4, -12, 184, 178, "Window", 48, 4, 232, 182, -3)
    a:Hit(w-41, 2, 43, 42, function() self:Hide() end, "Close")
    local contest = ns.Store:Contest()
    a:Text(213, 5, w-567, 48, "Hardcore Challenge Tracker (HCT)", 39, C.gold)
    local subtitle = contest and ("Hardcore Contest  –  " .. contest.name) or "Contest lobby"
    a:Text(216, 49, w-571, 39, subtitle, 27, C.white)
    local dot, sync, via = self:SyncStatus()
    local statusColor = dot == "green" and C.green or dot == "yellow" and C.light or C.muted
    a:Fill(w-322, 15, 266, 64, {0,0,0,.38})
    if dot == "green" then
        a:Icon("alive", w-308, 23, 19)
    else
        a:Icon("on", w-308, 23, 19):SetDesaturated(dot == "gray")
    end
    self.footer = {}
    self.footer.sync = a:Text(w-281, 14, 219, 35, sync, 21, statusColor)
    local count = contest and Util.Count(contest.members) or 0
    local label = string.format("%d %s", count, Util.Plural(count, "player"))
    if contest and #contest.teams == 2 then
        local parts = {}
        for _, i in ipairs(Atlas.Order()) do parts[#parts+1] = ns.Teams:Size(contest,i) end
        label = label .. "  (" .. table.concat(parts, " vs ") .. ")"
    elseif contest and #contest.teams > 2 then
        label = label .. "  ·  "..#contest.teams.." teams"
    end
    a:Text(w-310, 46, 210, 34, contest and label or "Find a contest", 20)
    a:Icon("sync", w-92, 46, 32)
    a:Hit(w-321, 15, 265, 64, function()
        if not contest then self:Show("contest") return end
        local ok, reason = ns.Sync:CanSend()
        if ok then ns.Sync:ForceSync() else ns.Print("Cannot sync right now: %s.", reason) end
    end, sync .. (via and ("\n"..via) or "") .. (contest and ("\n"..self:StandingsText().."\nClick to sync now.") or ""))
    self.tabs = {}
    local tw = (w-361)/#self.pages
    for i, page in ipairs(self.pages) do
        local x = 179 + (i-1)*tw
        local selected = page == self.current
        local left, right = selected and 645 or 867, selected and 866 or 1093
        a:Art(x, 94, tw, 59, "Window", left, 110, right, 169, -2)
        local tab = a:Hit(x+4, 98, tw-8, 50, function()
            PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
            self:Show(page.key)
        end)
        tab.label = a:Text(x+12, 97, tw-24, 51, page.Title and page:Title() or page.title,
            25, selected and C.light or C.white, "CENTER")
        tab.page, tab.selected = page, selected
        self.tabs[i] = tab
    end
    local last = contest and ns.Store:LastUpdated()
    self.footer.updated = a:Text(w-177, 101, 151, 45,
        last and ("Last update: \n"..Util.TimeAgo(ns.Compat.Now()-last)) or "", 16, C.muted, "CENTER", true)
    a:Finish()
end

function MainWindow:DrawPage(key)
    local page = self:GetPage(key)
    if not page then return end
    self.current = page
    self:UpdateStatus()
    if not page.ui then page.ui = Atlas.New(self.content) end
    if self.view and self.view ~= page.ui.root then self.view:Hide() end
    self.view = page.ui.root
    self.view:Show()
    self:RenderContent()
end

function MainWindow:RenderContent()
    local page = self.current
    if not page then return end
    page.ui:Begin(self.w, self.h)
    local ok, err = pcall(page.Render, page, page.ui, ns.Store:Contest())
    page.ui:Finish()
    if not ok then error(err, 0) end
end

function MainWindow:OnUpdate(elapsed)
    if self.resize then
        self.resize = false
        ns.SafeCall("MainWindow:Layout", self.Layout, self)
        if self.current then ns.SafeCall("MainWindow:Resize", self.DrawPage, self, self.current.key) end
    end
    self.sinceTick = (self.sinceTick or 0)+elapsed
    if self.sinceTick < 20 then return end
    self.sinceTick = 0
    if self.current and self.current.tick and ns.Player:IsMember() then
        self:Refresh()
    else
        ns.SafeCall("MainWindow:UpdateStatus", self.UpdateStatus, self)
    end
end

function MainWindow:IsShown()
    return self.frame ~= nil and self.frame:IsShown()
end

function MainWindow:Show(key)
    if not self.frame then self:Build() end
    self.frame:Show()
    key = key or (self.current and self.current.key) or "contest"
    ns.SafeCall("MainWindow:ShowPage", self.DrawPage, self, key)
end

function MainWindow:Hide()
    if self.frame then self.frame:Hide() end
end

function MainWindow:Toggle(key)
    if self:IsShown() and (not key or (self.current and self.current.key == key)) then
        self:Hide()
    else
        self:Show(key)
    end
end

function MainWindow:Refresh(changes)
    if not self:IsShown() then return end
    local page = self.current
    if page and (not changes or not page.ShouldRefresh or page:ShouldRefresh(changes)) then
        ns.SafeCall("MainWindow:ShowPage", self.DrawPage, self, page.key)
    else
        self:UpdateStatus()
    end
end

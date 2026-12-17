-- UI/MainWindow.lua
-- The tracker window: one frame, created on first use and reused (toggled) afterwards, with a tab
-- per registered page. Pages register themselves (UI/Pages/*.lua) with:
--
--   ns.MainWindow:RegisterPage({
--       key = "overview", title = "Teams", order = 10,
--       autoRefresh = true,              -- redraw when contest data changes
--       ShouldRefresh = function(page, changes) ... end, -- optional: only some changes matter
--       Draw = function(page, container) ... end,
--       Status = function(page) return "status bar text" end, -- optional
--   })
local _, ns = ...

local AceGUI = LibStub("AceGUI-3.0")

local MainWindow = ns:NewModule("MainWindow")
ns.MainWindow = MainWindow

local FRAME_NAME = "HardcoreChallengeTrackerWindow"
local REFRESH_DELAY = 1

MainWindow.pages = {}

function MainWindow:RegisterPage(page)
    assert(page.key and page.title and page.Draw, "page needs key, title and Draw")
    page.state = page.state or {} -- survives redraws: filters, scroll positions
    self.pages[#self.pages + 1] = page
    table.sort(self.pages, function(a, b) return (a.order or 100) < (b.order or 100) end)
end

function MainWindow:GetPage(key)
    for _, page in ipairs(self.pages) do
        if page.key == key then return page end
    end
end

function MainWindow:OnEnable()
    self.changes = {}
    self.refresh = ns.Util.Debounce(REFRESH_DELAY, function()
        local changes = self.changes
        self.changes = {}
        ns.SafeCall("MainWindow:Refresh", self.Refresh, self, changes)
    end)
    ns.Events:Subscribe(ns.MSG.DATA_CHANGED, self, function(_, kind, key)
        if not self:IsShown() then return end
        self.changes[#self.changes + 1] = { kind = kind, key = key }
        self.refresh()
    end)
end

function MainWindow:Build()
    local frame = AceGUI:Create("Frame")
    frame:SetTitle("Hardcore Challenge Tracker")
    frame:SetLayout("Fill")
    frame:SetStatusTable(ns.Store.settings.window)
    frame:SetCallback("OnClose", function() self.current = nil end)

    -- Close with Escape like Blizzard windows. The widget is never released, so the name stays valid.
    _G[FRAME_NAME] = frame.frame
    table.insert(UISpecialFrames, FRAME_NAME)

    local tabs = AceGUI:Create("TabGroup")
    tabs:SetLayout("Flow")
    local tabList = {}
    for _, page in ipairs(self.pages) do tabList[#tabList + 1] = { text = page.title, value = page.key } end
    tabs:SetTabs(tabList)
    tabs:SetCallback("OnGroupSelected", function(container, _, key)
        ns.SafeCall("MainWindow:ShowPage", self.DrawPage, self, container, key)
    end)
    frame:AddChild(tabs)

    self.frame, self.tabs = frame, tabs
end

function MainWindow:DrawPage(container, key)
    container:ReleaseChildren()
    local page = self:GetPage(key)
    if not page then return end
    self.current = page
    -- Build the whole page with layout paused, then lay it out once (see W.BeginBatch).
    container:PauseLayout()
    ns.Widgets.BeginBatch()
    local ok, err = pcall(page.Draw, page, container)
    ns.Widgets.EndBatch()
    container:ResumeLayout()
    container:DoLayout()
    if not ok then error(err, 0) end
    self:UpdateStatus()
end

function MainWindow:UpdateStatus()
    if not self.frame then return end
    local page = self.current
    local text = page and page.Status and page:Status() or nil
    self.frame:SetStatusText(text or self:StandingsText())
end

function MainWindow:StandingsText()
    if not ns.Store:Contest() then return "Not in a contest yet." end
    local standings = ns.Scoring.Standings()
    local parts = {}
    for _, team in ipairs(standings.teams) do
        parts[#parts + 1] = ns.Teams:Colored(team.index) .. " " .. team.points
    end
    return table.concat(parts, "   vs   ")
end

function MainWindow:IsShown()
    return self.frame ~= nil and self.frame:IsShown()
end

function MainWindow:Show(key)
    if not self.frame then self:Build() end
    self.frame:Show()
    if not key and not ns.Player:IsMember() then key = "contest" end
    key = key or (self.current and self.current.key) or (self.pages[1] and self.pages[1].key)
    self.tabs:SelectTab(key)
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

-- Redraws the visible page if it shows contest data. `changes` lists the data changes since the
-- last redraw ({ kind, key }); called without it (a filter changed), the page always redraws.
function MainWindow:Refresh(changes)
    if not self:IsShown() then return end
    local page = self.current
    local relevant = page and page.autoRefresh and (not changes or not page.ShouldRefresh or page:ShouldRefresh(changes))
    if relevant then
        self.tabs:SelectTab(page.key)
    else
        self:UpdateStatus()
    end
end

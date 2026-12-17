-- Trackers/ProfessionTracker.lua
-- Profession ranks. Rather than parsing "Your skill in X has increased" messages, every relevant
-- event triggers a (debounced) read of the profession APIs, which also catches skill gained while
-- the addon was not running.
local _, ns = ...

local Tracker = ns:NewModule("ProfessionTracker")

function Tracker:OnEnable()
    self.scan = ns.Util.Debounce(1, function()
        ns.SafeCall("ProfessionTracker:Scan", self.Scan, self)
    end)
    local function Schedule() self.scan() end
    ns.Events:On("SKILL_LINES_CHANGED", self, Schedule)
    ns.Events:On("CHAT_MSG_SKILL", self, Schedule)
    ns.Events:On("TRADE_SKILL_SHOW", self, Schedule)
    ns.Events:Subscribe(ns.MSG.TRACKING_STARTED, self, Schedule)
end

function Tracker:Scan()
    if not ns.Player:IsTracking() then return end
    local ranks = ns.Compat.GetProfessionRanks()
    if ns.Player:SetProfessions(ranks) then
        local parts = {}
        for _, name in ipairs(ns.Util.SortedKeys(ranks)) do parts[#parts + 1] = name .. " " .. ranks[name] end
        ns.Log:Debug("Professions: %s", table.concat(parts, ", "))
    end
end

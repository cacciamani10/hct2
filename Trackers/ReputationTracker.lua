-- Trackers/ReputationTracker.lua
-- Reputation: the number of factions at Exalted (Exalted Hero bounty) and Honored with all four
-- home factions (Honored Hero feat).
local _, ns = ...

local Tracker = ns:NewModule("ReputationTracker")

local HONORED, EXALTED = 6, 8

function Tracker:OnEnable()
    self.scan = ns.Util.Debounce(2, function()
        ns.SafeCall("ReputationTracker:Scan", self.Scan, self)
    end)
    local function Schedule() self.scan() end
    ns.Events:On("UPDATE_FACTION", self, Schedule)
    ns.Events:Subscribe(ns.MSG.TRACKING_STARTED, self, Schedule)
end

function Tracker:Scan()
    if not ns.Player:IsTracking() then return end
    local Defs = ns.Definitions
    local home = Defs.homeFactions[UnitFactionGroup("player")] or {}
    local standings = ns.Compat.FactionStandings(Defs.factionIDs)

    local exalted = 0
    for _, standing in pairs(standings) do
        if standing and standing >= EXALTED then exalted = exalted + 1 end
    end
    ns.Player:SetCounterAtLeast("exaltedFactions", exalted)

    local honored = #home > 0
    for _, factionID in ipairs(home) do
        if (standings[factionID] or 0) < HONORED then honored = false end
    end
    if honored then ns.Player:RecordFlag("honoredHomeFactions") end
end

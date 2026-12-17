-- Trackers/ZoneTracker.lua
-- Records zones and subzones visited (local only), and entering an enemy faction's capital
-- (Dangerous Diplomacy feat).
local _, ns = ...

local Tracker = ns:NewModule("ZoneTracker")

function Tracker:OnEnable()
    local function Record() self:Record() end
    ns.Events:On("ZONE_CHANGED_NEW_AREA", self, Record)
    ns.Events:On("ZONE_CHANGED", self, Record)
    ns.Events:Subscribe(ns.MSG.TRACKING_STARTED, self, Record)
end

function Tracker:Record()
    local zone = ns.Compat.ReadableString(GetZoneText())
    local subzone = ns.Compat.ReadableString(GetSubZoneText())
    ns.Player:RecordZone(zone, subzone)
    for _, capital in ipairs(ns.Definitions.enemyCapitals[UnitFactionGroup("player")] or {}) do
        if zone == capital then ns.Player:RecordFlag("enemyCapital") end
    end
end

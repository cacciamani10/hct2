-- Trackers/ExplorationTracker.lua
-- Fully explored zones (Mr. Worldwide). A zone counts once every piece of its world map has been
-- revealed. The game only reports the revealed pieces (C_MapExplorationInfo); the complete list per
-- zone is the game's own map data, shipped in Config/MapData.lua (tools/map_data.py). The game
-- remembers exploration, so zones explored before the addon was installed count too.
local _, ns = ...

local Tracker = ns:NewModule("ExplorationTracker")
ns.ExplorationTracker = Tracker

local parsed = {} -- [uiMapID] = { "x,y", ... }

local function Pieces(uiMapID)
    local list = parsed[uiMapID]
    if not list then
        list = {}
        local zone = ns.MapData.zones[uiMapID]
        for piece in (zone and zone.pieces or ""):gmatch("[^;]+") do list[#list + 1] = piece end
        parsed[uiMapID] = list
    end
    return list
end

-- revealed, total pieces of a zone for this character.
function Tracker.Progress(uiMapID)
    local pieces = Pieces(uiMapID)
    local explored = ns.Compat.ExploredPieces(uiMapID)
    local revealed = 0
    for _, piece in ipairs(pieces) do
        if explored[piece] then revealed = revealed + 1 end
    end
    return revealed, #pieces
end

function Tracker:OnEnable()
    self.scan = ns.Util.Debounce(2, function()
        ns.SafeCall("ExplorationTracker:Scan", self.Scan, self)
    end)
    local function Schedule() self.scan() end
    ns.Events:On("MAP_EXPLORATION_UPDATED", self, Schedule)
    ns.Events:On("ZONE_CHANGED_NEW_AREA", self, Schedule)
    ns.Events:Subscribe(ns.MSG.TRACKING_STARTED, self, Schedule)
end

function Tracker:Scan()
    if not ns.Player:IsTracking() then return end
    local done = ns.Store:Progress(ns.Player.guid).exploredZones
    local count = 0
    for uiMapID, zone in pairs(ns.MapData.zones) do
        if not done[uiMapID] then
            local revealed, total = Tracker.Progress(uiMapID)
            if total > 0 and revealed == total then
                done[uiMapID] = true
                ns.Print("Zone fully explored: |cffffd100%s|r!", zone.name)
                ns.Log:Info("Fully explored %s (%d pieces).", zone.name, total)
            end
        end
        if done[uiMapID] then count = count + 1 end
    end
    ns.Player:SetCounterAtLeast("zonesExplored", count)
end

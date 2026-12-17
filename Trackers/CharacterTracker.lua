-- Trackers/CharacterTracker.lua
-- Level-ups and deaths of the local player's character, and played time at level 20 (Speedrunner).
local _, ns = ...

local Tracker = ns:NewModule("CharacterTracker")

local SPEEDRUN_LEVEL, SPEEDRUN_SECONDS = 20, 15 * 3600

function Tracker:OnEnable()
    ns.Events:On("PLAYER_LEVEL_UP", self, self.OnLevelUp)
    ns.Events:On("PLAYER_DEAD", self, self.OnDead)
    ns.Events:On("PLAYER_ENTERING_WORLD", self, self.OnEnteringWorld)
    ns.Events:On("TIME_PLAYED_MSG", self, self.OnTimePlayed)
    ns.Events:Subscribe(ns.MSG.TRACKING_STARTED, self, self.CheckSpeedrun)
end

function Tracker:OnLevelUp(_, newLevel)
    ns.Player:SetLevel(newLevel)
    if tonumber(newLevel) == SPEEDRUN_LEVEL then
        ns.Events:After(3, self, self.CheckSpeedrun, "CharacterTracker:speedrun")
    end
end

function Tracker:OnDead()
    ns.Player:MarkDead()
end

-- Catches up on anything that happened while the addon wasn't looking (disabled, crashed, or a
-- level gained during a loading screen).
function Tracker:OnEnteringWorld()
    if not ns.Player:IsTracking() then return end
    ns.Player:SetLevel(UnitLevel("player"))
    if UnitIsDeadOrGhost("player") then ns.Player:MarkDead() end
end

-- While the character is level 20, /played minus time at this level is the time it took to get here.
-- Asking prints the usual /played lines in chat, so it is only asked while it can still matter.
function Tracker:CheckSpeedrun()
    if not ns.Player:IsTracking() or UnitLevel("player") ~= SPEEDRUN_LEVEL then return end
    if ns.Store:Progress(ns.Player.guid).flags.speedrun20 ~= nil then return end
    local char = ns.Player:Character()
    if char.completions[501] then return end
    RequestTimePlayed()
end

function Tracker:OnTimePlayed(_, totalSeconds, levelSeconds)
    totalSeconds, levelSeconds = tonumber(ns.Compat.Readable(totalSeconds)), tonumber(ns.Compat.Readable(levelSeconds))
    if not (totalSeconds and levelSeconds) or not ns.Player:IsTracking() or UnitLevel("player") ~= SPEEDRUN_LEVEL then return end
    local reachedAt = totalSeconds - levelSeconds
    ns.Log:Info("Reached level %d after %.1f hours played.", SPEEDRUN_LEVEL, reachedAt / 3600)
    if reachedAt < SPEEDRUN_SECONDS then ns.Player:RecordFlag("speedrun20") end
end

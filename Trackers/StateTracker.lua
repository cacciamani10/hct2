-- Trackers/StateTracker.lua
-- Things only visible by watching the player's state, polled ten times a second (cheap reads):
--   * falling: a death right after a long fall is a falling death (Acrophilia feat). There is no
--     combat log on WoW Forever to name the cause, so this is a heuristic.
--   * health: dropping to 20% or less in combat and surviving the fight (Death Defier bounty).
--   * target: a mob you had targeted alive, dying with your group's tag: grey ones count for the
--     GrAy-okay bounty, named rares for Rare Hunter (each rare once).
--   * mount: riding at all (First Mount), and at epic mount speed (Epic Mount).
-- If the client hides a value (secret values in combat), that check simply does nothing.
local _, ns = ...

local Tracker = ns:NewModule("StateTracker")

local POLL_INTERVAL = 0.1
local LONG_FALL = 1.5        -- seconds in the air
local FALL_DEATH_WINDOW = 1  -- seconds between landing and dying
local LOW_HEALTH = 0.2
local MAX_REMEMBERED_TARGETS = 200
-- Running is 7 yards/second; a normal mount adds 60% (11.2), an epic mount 100% (14). Speed items
-- add a few percent, so anything above 13 is an epic mount.
local EPIC_MOUNT_SPEED = 13

-- Highest mob level that gives no experience at a player level (classic formula).
function Tracker.GreyLevel(playerLevel)
    if playerLevel <= 5 then return 0 end
    if playerLevel <= 39 then return playerLevel - math.floor(playerLevel / 10) - 5 end
    if playerLevel <= 59 then return playerLevel - math.floor(playerLevel / 5) - 1 end
    return playerLevel - 9
end

function Tracker:OnEnable()
    self.aliveTargets, self.countedTargets, self.elapsed = {}, {}, 0
    self.frame = CreateFrame("Frame")
    self.frame:SetScript("OnUpdate", function(_, dt)
        self.elapsed = self.elapsed + dt
        if self.elapsed < POLL_INTERVAL then return end
        self.elapsed = 0
        if ns.Player:IsTracking() then ns.SafeCall("StateTracker:Poll", self.Poll, self) end
    end)
    ns.Events:On("PLAYER_DEAD", self, self.OnDead)
    ns.Events:On("PLAYER_REGEN_ENABLED", self, self.OnCombatEnded)
end

function Tracker:Poll()
    local now = GetTime()

    local falling = ns.Compat.Readable(IsFalling()) == true
    if falling and not self.fallStart then
        self.fallStart = now
    elseif not falling and self.fallStart then
        self.lastFall = { duration = now - self.fallStart, landedAt = now }
        self.fallStart = nil
    end

    if UnitAffectingCombat("player") then
        local hp, max = ns.Compat.Health("player")
        if hp and hp > 0 and hp / max <= LOW_HEALTH then self.nearDeath = true end
    end

    self:CheckTarget()
    self:CheckMount()
end

function Tracker:CheckMount()
    if self.epicRecorded or ns.Compat.Readable(IsMounted()) ~= true then return end
    if ns.Compat.Readable(UnitOnTaxi("player")) == true then return end
    if not self.mountRecorded then
        self.mountRecorded = true
        ns.Player:RecordFlag("mounted")
    end
    local speed = ns.Compat.Readable(GetUnitSpeed("player"))
    if type(speed) == "number" and speed >= EPIC_MOUNT_SPEED then
        self.epicRecorded = true
        ns.Player:RecordFlag("epicMount")
    end
end

-- The creature ID inside a creature GUID ("Creature-0-<server>-<instance>-<zone>-<id>-<spawn>").
local function CreatureID(guid)
    return tonumber(guid:match("^%a+%-%d+%-%d+%-%d+%-%d+%-(%d+)%-"))
end

function Tracker:CheckTarget()
    local guid = ns.Compat.ReadableString(UnitGUID("target"))
    if not guid or not guid:match("^Creature%-") or self.countedTargets[guid] then return end
    local dead = ns.Compat.Readable(UnitIsDead("target"))
    if dead == false then
        if ns.Util.Count(self.aliveTargets) > MAX_REMEMBERED_TARGETS then self.aliveTargets = {} end
        self.aliveTargets[guid] = true
    elseif dead == true and self.aliveTargets[guid] then
        self.aliveTargets[guid] = nil
        self.countedTargets[guid] = true
        if ns.Util.Count(self.countedTargets) > MAX_REMEMBERED_TARGETS then self.countedTargets = { [guid] = true } end
        if ns.Compat.Readable(UnitIsTapDenied("target")) ~= false then return end -- not our kill
        local level = tonumber(ns.Compat.Readable(UnitLevel("target")))
        if level and level > 0 and level <= Tracker.GreyLevel(UnitLevel("player")) then
            ns.Player:AddToCounter("greyKills", 1)
        end
        local classification = ns.Compat.Readable(UnitClassification("target"))
        if classification == "rare" or classification == "rareelite" then
            local name = ns.Compat.ReadableString(UnitName("target"))
            ns.Player:RecordRareKill(CreatureID(guid) or name, name)
        end
    end
end

function Tracker:OnDead()
    local now, fall = GetTime(), self.lastFall
    local stillFalling = self.fallStart and now - self.fallStart >= LONG_FALL
    local justLanded = fall and fall.duration >= LONG_FALL and now - fall.landedAt <= FALL_DEATH_WINDOW
    if stillFalling or justLanded then
        ns.Log:Info("Death right after a %.1fs fall.", stillFalling and (now - self.fallStart) or fall.duration)
        ns.Player:RecordFlag("fallDeath")
    end
    self.nearDeath = false
end

function Tracker:OnCombatEnded()
    if self.nearDeath and not UnitIsDeadOrGhost("player") then
        ns.Player:AddToCounter("nearDeaths", 1)
        ns.Print("You escaped death!")
    end
    self.nearDeath = false
end

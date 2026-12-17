-- Trackers/DungeonTracker.lua
-- Dungeon clears (the final boss dying) and raid boss kills.
--
-- WoW Forever does not give addons the combat log, so kills are detected from:
--   1. ENCOUNTER_END (success) and BOSS_KILL, which name the encounter, and
--   2. as a fallback, the "<boss> dies, you gain N experience" message inside a dungeon.
-- Player:RecordDungeonClear ignores repeats, so a kill reported by several sources counts once.
-- Every encounter is written to the debug log, which shows the exact names the client uses.
local _, ns = ...

local Tracker = ns:NewModule("DungeonTracker")

local function Normalize(name)
    return name and name:lower():gsub("[%s%p]", "") or nil
end

local bossIndex -- [normalized boss name] = dungeon
local function FindDungeon(bossName)
    if not bossIndex then
        bossIndex = {}
        for name, dungeon in pairs(ns.Definitions.dungeonByBoss) do bossIndex[Normalize(name)] = dungeon end
    end
    bossName = ns.Compat.ReadableString(bossName)
    return bossName and bossIndex[Normalize(bossName)] or nil
end

local raidIndex -- [normalized encounter name] = raid boss definition
local function FindRaidBoss(encounterID, encounterName)
    local byID = ns.Definitions.raidBossByEncounter[tonumber(ns.Compat.Readable(encounterID)) or -1]
    if byID then return byID end
    if not raidIndex then
        raidIndex = {}
        for name, def in pairs(ns.Definitions.raidBossByName) do raidIndex[Normalize(name)] = def end
    end
    encounterName = ns.Compat.ReadableString(encounterName)
    return encounterName and raidIndex[Normalize(encounterName)] or nil
end

-- True when the group is a full party of five, all members of the player's guild.
local function IsFullGuildGroup()
    if not IsInGroup() or IsInRaid() or GetNumGroupMembers() ~= 5 then return false end
    if not IsInGuild() then return false end
    for i = 1, 4 do
        if not UnitIsInMyGuild("party" .. i) then return false end
    end
    return true
end

local WARPTEN_SECONDS = 30 * 60   -- Warpten: final boss within 30 minutes of entering
local NEW_RUN_AFTER = 60 * 60     -- away from a dungeon this long, the next visit is a new run
local SOLO_LEVEL_MARGIN = 5       -- Dungeoneer of Legend: at most 5 levels above the boss

function Tracker:OnEnable()
    ns.Events:On("ENCOUNTER_START", self, self.OnEncounterStart)
    ns.Events:On("ENCOUNTER_END", self, self.OnEncounterEnd)
    ns.Events:On("BOSS_KILL", self, self.OnBossKill)
    ns.Events:On("CHAT_MSG_COMBAT_XP_GAIN", self, self.OnXPGain)
    local function UpdateRun() self:UpdateRun() end
    ns.Events:On("PLAYER_ENTERING_WORLD", self, UpdateRun)
    ns.Events:On("ZONE_CHANGED_NEW_AREA", self, UpdateRun)
    ns.Events:Subscribe(ns.MSG.TRACKING_STARTED, self, UpdateRun)
end

-- Remembers when the player entered the dungeon they are in (kept across /reload).
function Tracker:UpdateRun()
    if not ns.Player:IsTracking() then return end
    local instanceType, mapID = ns.Compat.InstanceInfo()
    if instanceType ~= "party" or not mapID then return end
    local progress = ns.Store:Progress(ns.Player.guid)
    local run, now = progress.dungeonRun, ns.Compat.Now()
    if not run or run.mapID ~= mapID or now - (run.lastSeen or 0) > NEW_RUN_AFTER then
        run = { mapID = mapID, enteredAt = now }
        progress.dungeonRun = run
        ns.Log:Info("Entered dungeon map %d.", mapID)
    end
    run.lastSeen = now
end

-- Level of the boss being fought: its boss frame, or the target if that is the boss.
local function BossLevel(bossName)
    local level = tonumber(ns.Compat.Readable(UnitLevel("boss1")))
    if level and level ~= 0 then return level end
    if bossName and ns.Compat.ReadableString(UnitName("target")) == bossName then
        level = tonumber(ns.Compat.Readable(UnitLevel("target")))
        if level and level ~= 0 then return level end
    end
end

function Tracker:OnEncounterStart(_, _, encounterName)
    self.bossLevel = BossLevel(ns.Compat.ReadableString(encounterName))
end

function Tracker:Record(bossName, source)
    local dungeon = FindDungeon(bossName)
    if not dungeon then return end
    ns.Player:RecordDungeonClear(dungeon, source, IsFullGuildGroup())

    self:UpdateRun()
    local run = ns.Player:IsTracking() and ns.Store:Progress(ns.Player.guid).dungeonRun
    if run and ns.Compat.Now() - run.enteredAt <= WARPTEN_SECONDS then
        ns.Player:RecordFlag("warpten")
    end

    -- -1 is a "??" (skull) boss: far above the player, which certainly counts.
    local bossLevel = self.bossLevel or BossLevel(ns.Compat.ReadableString(bossName))
    if not IsInGroup() and bossLevel and (bossLevel == -1 or UnitLevel("player") - bossLevel <= SOLO_LEVEL_MARGIN) then
        ns.Player:RecordFlag("soloDungeon")
    end
    self.bossLevel = nil
end

function Tracker:OnEncounterEnd(_, encounterID, encounterName, difficultyID, groupSize, success)
    ns.Log:Info("ENCOUNTER_END id=%s name=%s difficulty=%s size=%s success=%s", tostring(encounterID),
        tostring(ns.Compat.Readable(encounterName)), tostring(difficultyID), tostring(groupSize), tostring(success))
    if success == 1 or success == true then self:RecordKill(encounterID, encounterName, "ENCOUNTER_END") end
end

function Tracker:OnBossKill(_, encounterID, encounterName)
    ns.Log:Info("BOSS_KILL id=%s name=%s", tostring(encounterID), tostring(ns.Compat.Readable(encounterName)))
    self:RecordKill(encounterID, encounterName, "BOSS_KILL")
end

-- A raid boss, or else possibly a dungeon's final boss.
function Tracker:RecordKill(encounterID, encounterName, source)
    local raidBoss = FindRaidBoss(encounterID, encounterName)
    if raidBoss then
        ns.Player:RecordRaidKill(raidBoss, source)
    else
        self:Record(encounterName, source)
    end
end

function Tracker:OnXPGain(_, text)
    local _, instanceType = IsInInstance()
    if instanceType ~= "party" then return end
    local mob = ns.ChatParse.KilledMob(text)
    if mob then self:Record(mob, "XP_GAIN") end
end

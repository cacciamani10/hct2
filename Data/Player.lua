-- Data/Player.lua
-- The local player: who they are, whether this character takes part in the contest, and the
-- operations trackers use to change the player's own records. Trackers translate game events into
-- calls on this facade; they never touch the Store directly.
local _, ns = ...

local Player = {
    ready = false,     -- identity resolved
    eligible = false,  -- this character may count in the contest we are in
}
ns.Player = Player

local RETRY_INTERVAL, MAX_ATTEMPTS = 2, 30

---------------------------------------------------------------------------------------------------
-- Identity
---------------------------------------------------------------------------------------------------

-- Why this character can't count in `contest` for `battleTag`, or nil if it can. Scoring applies the
-- same rule to everyone's characters (Teams:Counts).
local function Ineligibility(contest, battleTag)
    local faction = UnitFactionGroup("player")
    if contest.faction and faction ~= contest.faction then
        return string.format("\"%s\" is for %s characters (this one is %s)", contest.name, contest.faction, tostring(faction))
    end
    local member = contest.members[battleTag]
    local required = member and ns.Teams:Faction(member.team, contest)
    if required and faction ~= required then
        return string.format("you play for the %s in \"%s\", so only your %s characters count (this one is %s)",
            required, contest.name, required, tostring(faction))
    end
end

-- Resolves BattleTag and GUID (retrying while Battle.net is still connecting), announces
-- IDENTITY_READY, and starts tracking if this player is in a contest.
function Player:Resolve(attempt)
    attempt = attempt or 1
    local battleTag, guid, name = ns.Compat.BattleTag(), ns.Compat.PlayerGUID(), ns.Compat.UnitFullName("player")
    if not (battleTag and guid and name) then
        if attempt >= MAX_ATTEMPTS then
            ns.Log:Error("Could not determine identity (battleTag=%s guid=%s name=%s); tracking disabled.",
                tostring(battleTag), tostring(guid), tostring(name))
            ns.Print("|cffff4040Could not read your BattleTag; tracking is disabled this session.|r")
            return
        end
        ns.Log:Debug("Identity not ready yet (attempt %d).", attempt)
        C_Timer.After(RETRY_INTERVAL, function() ns.SafeCall("Player:Resolve", Player.Resolve, Player, attempt + 1) end)
        return
    end

    self.battleTag, self.guid, self.name = battleTag, guid, name
    self.ready = true
    ns.Log:Info("Identity: %s %s (%s) server %s", name, guid, battleTag, tostring(ns.Compat.ServerID(guid)))
    ns.Events:Subscribe(ns.MSG.CONTEST_CHANGED, self, self.UpdateTracking)
    ns.Events:Publish(ns.MSG.IDENTITY_READY)
    self:UpdateTracking()
    if not self:IsMember() then
        ns.Print("You're not in a contest yet. Type |cffffd100/hct|r to create one or join a friend's.")
    end
end

function Player:IsMember()
    local contest = ns.Store:Contest()
    return self.ready and contest ~= nil and contest.members[self.battleTag] ~= nil
end

-- Starts (or stops) counting this character as the contest situation changes.
function Player:UpdateTracking()
    local contest = ns.Store:Contest()
    if not self:IsMember() then
        self.eligible, self.trackedContest = false, nil
        return
    end
    local reason = Ineligibility(contest, self.battleTag)
    if reason then
        if self.eligible ~= false or self.trackedContest ~= contest.id then
            ns.Print("This character is not tracked: %s.", reason)
        end
        self.eligible, self.trackedContest = false, contest.id
        return
    end
    -- Eligibility can change within a contest too: switching sides in Alliance vs Horde.
    local wasTracking = self.eligible and self.trackedContest == contest.id
    self.eligible, self.trackedContest = true, contest.id
    if wasTracking then return end
    self:EnsureRecords()
    ns.Events:Publish(ns.MSG.TRACKING_STARTED)
    ns.Events:Publish(ns.MSG.PROGRESS_CHANGED, self.guid)
end

-- Creates or refreshes the user record and this character's record.
function Player:EnsureRecords()
    if not self:IsTracking() then return end
    local tag = self.battleTag
    ns.Store:EnsureUser(tag)

    local _, class = UnitClass("player")
    local _, race = UnitRace("player")
    local char = ns.Store:EnsureCharacter(self.guid, tag, {
        name = self.name, class = class, race = race,
        faction = UnitFactionGroup("player"), level = UnitLevel("player"),
    })
    ns.Store:MutateCharacter(self.guid, function(c)
        local changed = false
        if c.name ~= self.name then c.name, changed = self.name, true end
        if c.owner ~= tag then c.owner, changed = tag, true end
        local level = UnitLevel("player")
        if level and level > (c.level or 0) then c.level, changed = level, true end
        return changed
    end, true)
    if UnitIsDeadOrGhost("player") and not char.isDead then
        self:MarkDead()
    end
end

function Player:IsTracking()
    return self.ready and self.eligible and self:IsMember()
end

function Player:Character()
    return self:IsTracking() and ns.Store:GetCharacter(self.guid) or nil
end

function Player:Team()
    return self.battleTag and ns.Teams:ForBattleTag(self.battleTag) or nil
end

---------------------------------------------------------------------------------------------------
-- Owner operations (called by trackers)
---------------------------------------------------------------------------------------------------

function Player:SetLevel(level)
    if not self:IsTracking() then return end
    level = tonumber(level)
    if not level then return end
    local changed = ns.Store:MutateCharacter(self.guid, function(c)
        if level <= (c.level or 0) then return false end
        c.level = level
        return true
    end, true)
    if changed then ns.Events:Publish(ns.MSG.PROGRESS_CHANGED, self.guid) end
end

function Player:MarkDead()
    if not self:IsTracking() then return end
    local level = UnitLevel("player") or 0
    local changed = ns.Store:MutateCharacter(self.guid, function(c)
        if c.isDead then return false end
        c.isDead, c.diedAt, c.diedLevel = true, ns.Compat.Now(), level
        return true
    end, true)
    if changed then
        ns.Print("|cffff4040You have died at level %d.|r Your level, achievement and bounty points are halved... but we go agane!", level)
        ns.Log:Info("Death recorded at level %d.", level)
    end
end

-- Adds to a bounty counter; prints when a bounty threshold is crossed.
function Player:AddToCounter(counter, amount)
    if not self:IsTracking() or not amount or amount <= 0 then return end
    local before, after
    ns.Store:MutateCharacter(self.guid, function(c)
        before = c.counters[counter] or 0
        after = before + amount
        c.counters[counter] = after
        return true
    end, false)
    for _, def in ipairs(ns.Definitions.list) do
        local crit = def.criteria
        if def.kind == ns.Definitions.KIND.BOUNTY and crit and crit.counter == counter then
            local gained = math.floor(after / crit.every) - math.floor(before / crit.every)
            if gained > 0 then
                ns.Print("Bounty earned: |cff00bfff%s|r (+%d %s)", def.name, gained * def.points,
                    ns.Util.Plural(gained * def.points, "point"))
                -- A threshold is worth telling everyone about promptly.
                ns.Events:Publish(ns.MSG.SELF_CHANGED, "character", self.guid, true)
            end
        end
    end
    ns.Events:Publish(ns.MSG.PROGRESS_CHANGED, self.guid) -- counters also feed feats
end

-- Raises a counter to `value` if it is lower (for counts read from the game, like exalted factions).
function Player:SetCounterAtLeast(counter, value)
    if not self:IsTracking() then return end
    local char = ns.Store:GetCharacter(self.guid)
    local current = char and char.counters[counter] or 0
    if value and value > current then self:AddToCounter(counter, value - current) end
end

-- Records a fact for feats (see Config/Definitions.lua), with the level it first happened at.
-- Returns true the first time.
function Player:RecordFlag(flag)
    if not self:IsTracking() then return false end
    local flags = ns.Store:Progress(self.guid).flags
    if flags[flag] ~= nil then return false end
    flags[flag] = UnitLevel("player") or 0
    ns.Log:Info("Recorded %s at level %d.", flag, flags[flag])
    ns.Events:Publish(ns.MSG.PROGRESS_CHANGED, self.guid)
    return true
end

-- Replaces the profession ranks in local progress; returns true if any rank changed.
function Player:SetProfessions(ranks)
    if not self:IsTracking() then return false end
    local progress = ns.Store:Progress(self.guid)
    local changed = false
    for name, rank in pairs(ranks) do
        if progress.professions[name] ~= rank then
            progress.professions[name] = rank
            changed = true
        end
    end
    if changed then ns.Events:Publish(ns.MSG.PROGRESS_CHANGED, self.guid) end
    return changed
end

local CLEAR_DEDUPE_SECONDS = 600

-- Records a dungeon's final boss kill. Several sources can report the same kill (ENCOUNTER_END,
-- BOSS_KILL, the experience message), so repeats within ten minutes are ignored.
function Player:RecordDungeonClear(dungeon, source, guildGroup)
    if not self:IsTracking() then return end
    local progress = ns.Store:Progress(self.guid)
    local now = ns.Compat.Now()
    local last = progress.lastClear[dungeon.key]
    if last and now - last < CLEAR_DEDUPE_SECONDS then
        ns.Log:Debug("Ignoring repeat clear of %s from %s.", dungeon.key, source)
        return
    end
    progress.lastClear[dungeon.key] = now
    progress.dungeonKills[dungeon.key] = (progress.dungeonKills[dungeon.key] or 0) + 1
    ns.Log:Info("Dungeon cleared: %s (via %s, guild group=%s).", dungeon.name, source, tostring(guildGroup))
    self:AddToCounter("dungeonClears", 1)
    if guildGroup then self:AddToCounter("guildDungeonClears", 1) end
    ns.Events:Publish(ns.MSG.PROGRESS_CHANGED, self.guid)
end

-- Records a raid boss kill (a boss definition from Config/Definitions.lua). Repeat reports of the
-- same kill (ENCOUNTER_END and BOSS_KILL) within ten minutes count once.
function Player:RecordRaidKill(def, source)
    if not self:IsTracking() then return end
    local progress = ns.Store:Progress(self.guid)
    local now = ns.Compat.Now()
    local last = progress.lastRaidKill[def.id]
    if last and now - last < CLEAR_DEDUPE_SECONDS then return end
    progress.lastRaidKill[def.id] = now
    progress.raidKills[def.id] = (progress.raidKills[def.id] or 0) + 1
    ns.Log:Info("Raid boss killed: %s (via %s).", def.name, source)
    ns.Events:Publish(ns.MSG.PROGRESS_CHANGED, self.guid)
end

-- Records a named rare killed; only the first kill of each rare counts toward Rare Hunter.
function Player:RecordRareKill(creatureID, name)
    if not self:IsTracking() or not creatureID then return end
    local rares = ns.Store:Progress(self.guid).rares
    if rares[creatureID] then return end
    rares[creatureID] = true
    ns.Log:Info("Rare killed: %s (%s).", tostring(name), tostring(creatureID))
    self:AddToCounter("rares", 1)
end

function Player:RecordZone(zone, subzone)
    if not self:IsTracking() or not zone then return end
    local zones = ns.Store:Progress(self.guid).zones
    zones[zone] = zones[zone] or {}
    if subzone and subzone ~= "" and not zones[zone][subzone] then
        zones[zone][subzone] = true
        ns.Log:Debug("Visited %s - %s", zone, subzone)
    end
end

-- Data/Store.lua
-- Repository for everything the addon saves. All reads and writes of contest data go through here.
--
-- SavedVariable HardcoreChallengeTrackerDB (AceDB):
--   global  -- contest data, shared by every character on the account
--     schema
--     contest            = { id, name, host, createdAt, format, cap, faction, state,          (synced)
--                            startedAt, teams = { { name, faction }, ... },
--                            members = { [battleTag] = { team, joinedAt } }, rev, updatedAt }
--                          format "teams" (2-4 teams), "factions" (Alliance vs Horde: each team
--                          has a faction) or "solo" (no teams; members have no team). See
--                          Data/Teams.lua.
--                          The contest we are in (nil when none); its host's client owns it.
--     contestId          = contest.id; the records below belong to this contest
--     users[battleTag]   = { battleTag, team, rev, updatedAt }                       (synced)
--     characters[guid]   = { guid, owner, name, class, race, faction, level, isDead,  (synced)
--                            diedAt, diedLevel, createdAt, rev, updatedAt,
--                            completions = { [definitionId] = timestamp },
--                            counters    = { [counterName] = number } }
--     progress[guid]     = { professions = {}, dungeonKills = {}, zones = {} }        (local only)
--   profile -- per-user settings (notifications, debug, window position)
--
-- Records are owned by the player who created them (owner = BattleTag); only the owner changes them,
-- and everyone else keeps copies received over the guild channel. Merging is conflict-free: every
-- synced field is either monotonic (level only rises, death is permanent, completions and counters
-- only grow) or last-writer-wins by `rev`. Applying the same or an older record twice is harmless,
-- so stale peers can never roll anyone back.
local _, ns = ...

local Store = {}
ns.Store = Store

local DEFAULTS = {
    global = {
        schema = 0,
        contest = nil,
        contestId = nil,
        leftContests = {}, -- [contestId] = true: contests we left, never to be rejoined by accident
        users = {},
        characters = {},
        progress = {},
    },
    profile = {
        notifications = true,
        debug = false,
        window = {},
    },
}

-- Fields whose value is taken from the copy with the higher rev.
local CHARACTER_LWW_FIELDS = { "owner", "name", "class", "race", "faction", "createdAt" }
local USER_LWW_FIELDS = { "team" }

-- Keys 1.x kept in the shared profile. That data belonged to the Classic Era contest.
local LEGACY_PROFILE_KEYS = {
    "users", "characters", "completionLedger", "myCompletions", "localAchievementProgressData",
    "teams", "tugOfWarEvents", "realm", "faction", "guildName", "schemaVersion", "showOnScreen",
}

---------------------------------------------------------------------------------------------------
-- Lifecycle
---------------------------------------------------------------------------------------------------

function Store:Init()
    self.db = LibStub("AceDB-3.0"):New("HardcoreChallengeTrackerDB", DEFAULTS, true)
    self.data = self.db.global
    self.settings = self.db.profile
    self:Migrate()
    ns.Log.verbose = self.settings.debug == true
end

function Store:Migrate()
    local profile, data = self.db.profile, self.db.global
    for _, key in ipairs(LEGACY_PROFILE_KEYS) do profile[key] = nil end
    if (tonumber(data.schema) or 0) < ns.SCHEMA then
        ns.Log:Info("Saved data is from an older version; starting fresh.")
        self:ClearRecords()
        data.contest, data.contestId = nil, nil
        data.schema = ns.SCHEMA
    end
end

function Store:ClearRecords()
    local data = self.db.global
    data.users, data.characters, data.progress = {}, {}, {}
end

-- Clears the stored records but stays in the contest (/hct reset); they sync back from others.
function Store:Reset()
    self:ClearRecords()
    ns.Events:Publish(ns.MSG.DATA_CHANGED, "all")
end

---------------------------------------------------------------------------------------------------
-- The contest
---------------------------------------------------------------------------------------------------

function Store:Contest() return self.data.contest end

-- Enters a contest. Records from any other contest are dropped: a contest starts fresh.
function Store:AdoptContest(record)
    local data = self.data
    if data.contestId ~= record.id then self:ClearRecords() end
    data.contest, data.contestId = record, record.id
    if data.leftContests then data.leftContests[record.id] = nil end
    self:ContestChanged()
end

function Store:LeaveContest()
    self:ClearRecords()
    self.data.contest, self.data.contestId = nil, nil
    self:ContestChanged()
end

function Store:MarkLeft(contestId)
    self.data.leftContests = self.data.leftContests or {}
    self.data.leftContests[contestId] = true
end

function Store:HasLeft(contestId)
    return self.data.leftContests ~= nil and self.data.leftContests[contestId] == true
end

function Store:ContestChanged()
    ns.Events:Publish(ns.MSG.CONTEST_CHANGED)
    ns.Events:Publish(ns.MSG.DATA_CHANGED, "all")
end

-- A newer copy of our contest from the network (the host's revision wins).
function Store:ApplyContest(record)
    local current = self.data.contest
    if not current or current.id ~= record.id or (record.rev or 0) <= (current.rev or 0) then return false end
    self.data.contest = record
    self:ContestChanged()
    return true
end

-- Changes our contest; only its host does this. Broadcast like our other records.
function Store:MutateContest(fn)
    local contest = self.data.contest
    if not contest or not fn(contest) then return false end
    contest.rev = (tonumber(contest.rev) or 0) + 1
    contest.updatedAt = ns.Compat.Now()
    self:ContestChanged()
    ns.Events:Publish(ns.MSG.SELF_CHANGED, "contest", contest.id, true)
    return true
end

---------------------------------------------------------------------------------------------------
-- Reads
---------------------------------------------------------------------------------------------------

function Store:GetUser(battleTag) return self.data.users[battleTag] end
function Store:GetCharacter(guid) return self.data.characters[guid] end
function Store:Users() return self.data.users end
function Store:Characters() return self.data.characters end

function Store:CharactersOf(battleTag)
    local list = {}
    for _, char in pairs(self.data.characters) do
        if char.owner == battleTag then list[#list + 1] = char end
    end
    table.sort(list, function(a, b) return (a.createdAt or 0) < (b.createdAt or 0) end)
    return list
end

-- Local-only tracker state for one of our own characters.
function Store:Progress(guid)
    local p = self.data.progress[guid]
    if not p then
        p = {}
        self.data.progress[guid] = p
    end
    p.professions = p.professions or {}
    p.dungeonKills = p.dungeonKills or {}
    p.lastClear = p.lastClear or {}
    p.zones = p.zones or {}
    p.flags = p.flags or {}        -- [fact] = level it was first seen at (feats)
    p.quests = p.quests or {}      -- [questID] = true
    p.questZones = p.questZones or {} -- [zone] = true, quests turned in before level 20
    p.raidKills = p.raidKills or {}   -- [boss definition ID] = kills
    p.lastRaidKill = p.lastRaidKill or {}
    p.rares = p.rares or {}           -- [creature ID] = true, unique rares killed
    p.exploredZones = p.exploredZones or {} -- [uiMapID] = true, every map piece revealed
    return p
end

-- When any record we hold last changed (its owner's clock), or nil when we hold none.
function Store:LastUpdated()
    local latest = self.data.contest and tonumber(self.data.contest.updatedAt) or nil
    for _, records in ipairs({ self.data.users, self.data.characters }) do
        for _, record in pairs(records) do
            local at = tonumber(record.updatedAt)
            if at and (not latest or at > latest) then latest = at end
        end
    end
    return latest
end

-- { contest = rev, users = { [tag] = rev }, characters = { [guid] = rev } }: what we have.
function Store:Digest()
    local digest = { users = {}, characters = {}, contest = self.data.contest and self.data.contest.rev or 0 }
    for tag, user in pairs(self.data.users) do digest.users[tag] = user.rev or 0 end
    for guid, char in pairs(self.data.characters) do digest.characters[guid] = char.rev or 0 end
    return digest
end

---------------------------------------------------------------------------------------------------
-- Writes by the owner
---------------------------------------------------------------------------------------------------

local function Touch(record)
    record.rev = (tonumber(record.rev) or 0) + 1
    record.updatedAt = ns.Compat.Now()
end

-- Creates or returns one of our own records. Not broadcast until the caller changes something.
function Store:EnsureUser(battleTag)
    local user = self.data.users[battleTag]
    if not user then
        user = { battleTag = battleTag, rev = 0 }
        Touch(user)
        self.data.users[battleTag] = user
        ns.Events:Publish(ns.MSG.DATA_CHANGED, "user", battleTag)
        ns.Events:Publish(ns.MSG.SELF_CHANGED, "user", battleTag, true)
    end
    return user
end

function Store:EnsureCharacter(guid, owner, fields)
    local char = self.data.characters[guid]
    if not char then
        char = {
            guid = guid, owner = owner, level = 1, isDead = false, createdAt = ns.Compat.Now(),
            completions = {}, counters = {}, rev = 0,
        }
        for k, v in pairs(fields or {}) do char[k] = v end
        Touch(char)
        self.data.characters[guid] = char
        ns.Log:Info("Tracking new character %s (%s).", tostring(char.name), guid)
        ns.Events:Publish(ns.MSG.DATA_CHANGED, "character", guid)
        ns.Events:Publish(ns.MSG.SELF_CHANGED, "character", guid, true)
    end
    char.completions = char.completions or {}
    char.counters = char.counters or {}
    return char
end

-- Applies fn(record) to one of our own records. fn returns true if it changed anything; only then is
-- the revision bumped and the change published. `urgent` changes (level, death, achievements) are
-- broadcast within seconds; others (counters) ride along with the next periodic broadcast.
function Store:MutateCharacter(guid, fn, urgent)
    local char = self.data.characters[guid]
    if not char or not fn(char) then return false end
    Touch(char)
    ns.Events:Publish(ns.MSG.DATA_CHANGED, "character", guid)
    ns.Events:Publish(ns.MSG.SELF_CHANGED, "character", guid, urgent == true)
    return true
end

function Store:MutateUser(battleTag, fn, urgent)
    local user = self.data.users[battleTag]
    if not user or not fn(user) then return false end
    Touch(user)
    ns.Events:Publish(ns.MSG.DATA_CHANGED, "user", battleTag)
    ns.Events:Publish(ns.MSG.SELF_CHANGED, "user", battleTag, urgent == true)
    return true
end

---------------------------------------------------------------------------------------------------
-- Merging records received from other players (pure functions, unit tested)
---------------------------------------------------------------------------------------------------

-- Merges `incoming` into `existing` in place. Returns changed, events where events lists state
-- transitions worth announcing: { kind = "death" } and { kind = "completion", id = n }.
function Store.MergeCharacter(existing, incoming)
    local changed, events = false, {}
    local inRev, exRev = tonumber(incoming.rev) or 0, tonumber(existing.rev) or 0

    if inRev > exRev then
        for _, field in ipairs(CHARACTER_LWW_FIELDS) do
            if incoming[field] ~= nil and existing[field] ~= incoming[field] then
                existing[field] = incoming[field]
                changed = true
            end
        end
        existing.rev = inRev
        existing.updatedAt = incoming.updatedAt
        changed = true
    end

    if (incoming.level or 0) > (existing.level or 0) then
        existing.level = incoming.level
        changed = true
    end

    if incoming.isDead and not existing.isDead then
        existing.isDead = true
        existing.diedAt = incoming.diedAt
        existing.diedLevel = incoming.diedLevel
        events[#events + 1] = { kind = "death" }
        changed = true
    end

    existing.completions = existing.completions or {}
    for id, ts in pairs(incoming.completions or {}) do
        local current = existing.completions[id]
        if current == nil then
            existing.completions[id] = ts
            events[#events + 1] = { kind = "completion", id = id, timestamp = ts }
            changed = true
        elseif ts < current then
            existing.completions[id] = ts
            changed = true
        end
    end

    existing.counters = existing.counters or {}
    for name, value in pairs(incoming.counters or {}) do
        if value > (existing.counters[name] or 0) then
            existing.counters[name] = value
            changed = true
        end
    end

    return changed, events
end

function Store.MergeUser(existing, incoming)
    local inRev, exRev = tonumber(incoming.rev) or 0, tonumber(existing.rev) or 0
    if inRev <= exRev then return false end
    for _, field in ipairs(USER_LWW_FIELDS) do existing[field] = incoming[field] end
    existing.rev = inRev
    existing.updatedAt = incoming.updatedAt
    return true
end

-- Applies a sanitized record from the network. Returns changed, events (see MergeCharacter).
function Store:ApplyCharacter(record)
    local existing = self.data.characters[record.guid]
    if not existing then
        record.completions = record.completions or {}
        record.counters = record.counters or {}
        self.data.characters[record.guid] = record
        local events = {}
        if record.isDead then events[1] = { kind = "death" } end
        for id, ts in pairs(record.completions) do
            events[#events + 1] = { kind = "completion", id = id, timestamp = ts }
        end
        return true, events
    end
    return Store.MergeCharacter(existing, record)
end

function Store:ApplyUser(record)
    local existing = self.data.users[record.battleTag]
    if not existing then
        self.data.users[record.battleTag] = record
        return true
    end
    return Store.MergeUser(existing, record)
end

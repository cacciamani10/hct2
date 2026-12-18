-- Sync/Protocol.lua
-- Wire format of addon messages, and validation of everything that arrives.
--
-- Every message is an AceSerializer'd envelope, sent on the guild channel or over Battle.net:
--   { v = PROTOCOL, av = addon version, t = type, g = sender GUID, b = sender BattleTag,
--     c = sender's contest ID, to = recipient BattleTag (directed messages only), d = data }
-- Contest data (only read by members of the same contest):
--   UPD   d = { users = { record, ... }, characters = { record, ... } }    records to merge
--   REQ   d = { contest = rev, users = { [tag] = rev }, characters = { [guid] = rev } }
--   CON   d = { contest = record }                                        the contest itself
-- Lobby (between anyone):
--   HI    d = { contest = record or nil, reply = bool }                  presence: who has the addon
--   INV   d = { contest = record }                                        an invitation
--   JOIN  d = { contest = id, team = n }    to the host                   join or switch teams
--                                           (no team when every player is on their own)
--   DENY  d = { contest = id, reason = text }  from the host
--   LEAVE d = { contest = id }              to the host
--
-- Anyone in the guild can send anything, so incoming data is never trusted: Sanitize* copy only
-- known fields of the right types and reject the rest. A malformed message is dropped, never raised.
local _, ns = ...

local Protocol = {
    UPDATE = "UPD",
    REQUEST = "REQ",
    CONTEST = "CON",
    HELLO = "HI",
    INVITE = "INV",
    JOIN = "JOIN",
    DENY = "DENY",
    LEAVE = "LEAVE",
}
ns.Protocol = Protocol

local MAX_STRING = 64

local function Str(value, maxLen)
    if type(value) ~= "string" or value == "" or #value > (maxLen or MAX_STRING) then return nil end
    return value
end

local function Num(value, min, max)
    if type(value) ~= "number" or value ~= value then return nil end -- value ~= value catches NaN
    if (min and value < min) or (max and value > max) then return nil end
    return value
end

local function Bool(value)
    if type(value) == "boolean" then return value end
    return nil
end

local function IsGUID(value)
    return Str(value) and value:match("^Player%-%d+%-%x+$") ~= nil
end

local function IsBattleTag(value)
    return Str(value) and value:match("^%S+#%d+$") ~= nil
end

function Protocol.SanitizeUser(rec)
    if type(rec) ~= "table" or not IsBattleTag(rec.battleTag) then return nil end
    return {
        battleTag = rec.battleTag,
        team = Num(rec.team, 1, 16),
        rev = Num(rec.rev, 0) or 0,
        updatedAt = Num(rec.updatedAt, 0),
    }
end

function Protocol.SanitizeCharacter(rec)
    if type(rec) ~= "table" or not IsGUID(rec.guid) or not IsBattleTag(rec.owner) then return nil end
    local clean = {
        guid = rec.guid,
        owner = rec.owner,
        name = Str(rec.name) or "Unknown",
        class = Str(rec.class),
        race = Str(rec.race),
        faction = Str(rec.faction),
        level = Num(rec.level, 1, 200) or 1,
        isDead = Bool(rec.isDead) or false,
        diedAt = Num(rec.diedAt, 0),
        diedLevel = Num(rec.diedLevel, 0, 200),
        createdAt = Num(rec.createdAt, 0),
        rev = Num(rec.rev, 0) or 0,
        updatedAt = Num(rec.updatedAt, 0),
        completions = {},
        counters = {},
    }
    if type(rec.completions) == "table" then
        for id, ts in pairs(rec.completions) do
            if ns.Definitions.byId[id] and Num(ts, 0) then clean.completions[id] = ts end
        end
    end
    if type(rec.counters) == "table" then
        for name, value in pairs(rec.counters) do
            if ns.Definitions.counters[name] and Num(value, 0) then clean.counters[name] = value end
        end
    end
    return clean
end

local FACTIONS = { Alliance = true, Horde = true }
local STATES = { lobby = true, started = true }
local FORMATS = { teams = true, factions = true, solo = true }

-- The teams of a contest, rebuilt from what its format allows rather than taken as sent:
-- "teams" has 2 to #defaultTeams named teams, "factions" exactly Alliance and Horde, "solo" none.
local function SanitizeTeams(format, teams)
    local clean = {}
    if format == "factions" then
        for i, side in ipairs(ns.Rules.factionTeams) do clean[i] = { name = side.name, faction = side.faction } end
    elseif format == "teams" then
        local defaults, count = ns.Rules.defaultTeams, 0
        if type(teams) == "table" then
            while count < #defaults and type(teams[count + 1]) == "table" do count = count + 1 end
        end
        for i = 1, math.max(count, 2) do
            local team = type(teams) == "table" and teams[i]
            clean[i] = { name = (type(team) == "table" and Str(team.name, 32)) or defaults[i].name }
        end
    end
    return clean
end

function Protocol.SanitizeContest(rec)
    if type(rec) ~= "table" or not Str(rec.id) or not IsBattleTag(rec.host) or not STATES[rec.state] then return nil end
    local maxCap = ns.Rules.maxCap
    local format = FORMATS[rec.format] and rec.format or "teams"
    local clean = {
        id = rec.id,
        name = Str(rec.name, 48) or "Contest",
        host = rec.host,
        createdAt = Num(rec.createdAt, 0),
        format = format,
        cap = Num(rec.cap, 1, maxCap) or ns.Rules.defaultCap,
        -- Alliance vs Horde limits each side to its own faction instead.
        faction = format ~= "factions" and FACTIONS[rec.faction] and rec.faction or nil,
        state = rec.state,
        startedAt = Num(rec.startedAt, 0),
        rev = Num(rec.rev, 0) or 0,
        updatedAt = Num(rec.updatedAt, 0),
        teams = SanitizeTeams(format, rec.teams),
        members = {},
    }
    local solo, count = format == "solo", 0
    local maxMembers = maxCap * math.max(#clean.teams, 1)
    for tag, member in pairs(type(rec.members) == "table" and rec.members or {}) do
        -- Every member has a team, except when every player is on their own.
        local team = type(member) == "table" and not solo and Num(member.team, 1, #clean.teams)
        if IsBattleTag(tag) and type(member) == "table" and (solo or team) and count < maxMembers then
            clean.members[tag] = { team = team or nil, joinedAt = Num(member.joinedAt, 0) }
            count = count + 1
        end
    end
    return clean
end

-- Returns { contest = rev, users = { [tag] = rev }, characters = { [guid] = rev } } or nil.
function Protocol.SanitizeDigest(d)
    if type(d) ~= "table" then return nil end
    local clean = { users = {}, characters = {}, contest = Num(d.contest, 0) or 0 }
    for tag, rev in pairs(type(d.users) == "table" and d.users or {}) do
        if IsBattleTag(tag) and Num(rev, 0) then clean.users[tag] = rev end
    end
    for guid, rev in pairs(type(d.characters) == "table" and d.characters or {}) do
        if IsGUID(guid) and Num(rev, 0) then clean.characters[guid] = rev end
    end
    return clean
end

-- Serializes a message from the local player; `to` addresses it to one BattleTag.
function Protocol.Encode(msgType, data, to)
    local contest = ns.Store:Contest()
    return ns.addon:Serialize({
        v = ns.PROTOCOL,
        av = ns.version,
        t = msgType,
        g = ns.Player.guid,
        b = ns.Player.battleTag,
        c = contest and contest.id or nil,
        to = to,
        d = data,
    })
end

-- Returns the envelope table, or nil and a reason.
function Protocol.Decode(text)
    if type(text) ~= "string" then return nil, "not a string" end
    local ok, envelope = ns.addon:Deserialize(text)
    if not ok then return nil, "undecodable" end
    if type(envelope) ~= "table" or type(envelope.t) ~= "string" then return nil, "no envelope" end
    if type(envelope.v) ~= "number" then return nil, "no protocol version" end
    return envelope
end

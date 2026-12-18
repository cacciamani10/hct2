-- Data/Teams.lua
-- The format and teams of the contest we are in. A contest is one of (Config/Rules.lua formats):
--   teams     2 to 4 named teams
--   factions  Alliance vs Horde: two teams, each counting only characters of its faction
--   solo      every player for themselves: no teams, members have no team
-- Players pick a team in the lobby (Data/Lobby.lua); the contest's host records it, so every
-- client agrees on who is on which team.
local _, ns = ...

local Teams = {}
ns.Teams = Teams

local function Contest(contest)
    return contest or ns.Store:Contest()
end

-- The format of `contest` (default: ours). Contests from before formats existed are "teams".
function Teams:Format(contest)
    contest = Contest(contest)
    return contest and contest.format or "teams"
end

function Teams:IsSolo(contest)
    return self:Format(contest) == "solo"
end

function Teams:FormatName(format)
    for _, f in ipairs(ns.Rules.formats) do
        if f.id == format then return f.name end
    end
    return format
end

-- Number of teams in our contest (0 when every player is on their own or there is no contest).
function Teams:Count()
    local contest = Contest()
    return contest and #contest.teams or 0
end

function Teams:Name(index, contest)
    contest = Contest(contest)
    local team = contest and index and contest.teams[index]
    local default = index and ns.Rules.defaultTeams[index]
    return (team and team.name) or (default and default.name) or "No team"
end

-- The Alliance vs Horde side of the current character's faction.
function Teams:OwnFactionSide()
    local faction = UnitFactionGroup("player")
    for index, side in ipairs(ns.Rules.factionTeams) do
        if side.faction == faction then return index end
    end
    return 1
end

-- The faction a team is limited to (Alliance vs Horde contests), or nil.
function Teams:Faction(index, contest)
    contest = Contest(contest)
    local team = contest and index and contest.teams[index]
    return team and team.faction or nil
end

-- A team's color ({ r, g, b }): its faction's in Alliance vs Horde, otherwise its team number's.
-- nil for no team.
function Teams:Color(index, contest)
    local faction = self:Faction(index, contest)
    for _, side in ipairs(ns.Rules.factionTeams) do
        if faction and side.faction == faction then return side.color end
    end
    local default = index and ns.Rules.defaultTeams[index]
    return default and default.color or nil
end

function Teams:ColorHex(index, contest)
    local color = self:Color(index, contest)
    if not color then return "aaaaaa" end
    return ns.Util.Hex(color.r, color.g, color.b)
end

function Teams:Colored(index, text, contest)
    return ns.Util.Colorize(self:ColorHex(index, contest), text or self:Name(index, contest))
end

-- The team a BattleTag is on, or nil (not a member, or every player is on their own).
function Teams:ForBattleTag(battleTag)
    local contest = Contest()
    local member = contest and battleTag and contest.members[battleTag]
    return member and member.team or nil
end

-- BattleTags on a team, sorted.
function Teams:Members(index)
    local members = {}
    local contest = Contest()
    for tag, member in pairs(contest and contest.members or {}) do
        if member.team == index then members[#members + 1] = tag end
    end
    table.sort(members, function(a, b) return a:lower() < b:lower() end)
    return members
end

-- Players on a team, or in the whole contest when every player is on their own.
function Teams:Size(contest, index)
    local solo, count = self:IsSolo(contest), 0
    for _, member in pairs(contest.members) do
        if solo or member.team == index then count = count + 1 end
    end
    return count
end

-- Whether a team (or a contest without teams) has room, not counting `battleTag`: a player
-- switching teams keeps no seat.
function Teams:HasRoom(contest, index, battleTag)
    local solo, count = self:IsSolo(contest), 0
    for tag, member in pairs(contest.members) do
        if (solo or member.team == index) and tag ~= battleTag then count = count + 1 end
    end
    return count < (contest.cap or ns.Rules.defaultCap)
end

-- Whether a character counts for its owner in our contest: the contest's faction rule and, in
-- Alliance vs Horde, the faction of the owner's side. Characters of unknown faction count.
function Teams:Counts(char, contest)
    contest = Contest(contest)
    if not contest or not char.faction then return true end
    if contest.faction and char.faction ~= contest.faction then return false end
    local member = char.owner and contest.members[char.owner]
    local faction = member and self:Faction(member.team, contest)
    return not faction or char.faction == faction
end

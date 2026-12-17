-- Data/Teams.lua
-- The two sides of the contest we are in. Players pick a side in the lobby (Data/Lobby.lua); the
-- contest's host records it, so every client agrees on who is on which side.
local _, ns = ...

local Teams = {}
ns.Teams = Teams

local function Contest()
    return ns.Store:Contest()
end

function Teams:Count()
    local contest = Contest()
    return contest and #contest.teams or #ns.Rules.defaultTeams
end

function Teams:Name(index)
    local contest = Contest()
    local team = contest and contest.teams[index]
    local default = ns.Rules.defaultTeams[index]
    return (team and team.name) or (default and default.name) or "No side"
end

function Teams:ColorHex(index)
    local default = ns.Rules.defaultTeams[index]
    if not default then return "aaaaaa" end
    return ns.Util.Hex(default.color.r, default.color.g, default.color.b)
end

function Teams:Colored(index, text)
    return ns.Util.Colorize(self:ColorHex(index), text or self:Name(index))
end

-- The side a BattleTag is on, or nil.
function Teams:ForBattleTag(battleTag)
    local contest = Contest()
    local member = contest and battleTag and contest.members[battleTag]
    return member and member.team or nil
end

-- BattleTags on a side, sorted.
function Teams:Members(index)
    local members = {}
    local contest = Contest()
    for tag, member in pairs(contest and contest.members or {}) do
        if member.team == index then members[#members + 1] = tag end
    end
    table.sort(members, function(a, b) return a:lower() < b:lower() end)
    return members
end

-- Whether a side has room, not counting `battleTag` (a player switching sides keeps no seat).
function Teams:HasRoom(contest, index, battleTag)
    local count = 0
    for tag, member in pairs(contest.members) do
        if member.team == index and tag ~= battleTag then count = count + 1 end
    end
    return count < (contest.cap or ns.Rules.defaultCap)
end

function Teams:Size(contest, index)
    local count = 0
    for _, member in pairs(contest.members) do
        if member.team == index then count = count + 1 end
    end
    return count
end

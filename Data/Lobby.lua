-- Data/Lobby.lua
-- Contests are made in game: someone creates one, friends join a team, the creator starts it.
--
--   * The creator ("host") owns the contest record. Joining or switching teams is a request to the
--     host's client, which checks the team's cap and records the seat, so two players can never take
--     the last seat at once. The host must be online while people join; after that it doesn't matter.
--   * Players choose their team. Switching is allowed until the host starts the contest. In an
--     every-player-for-themselves contest there are no teams, only seats (Data/Teams.lua).
--   * Presence: clients greet their online Battle.net friends and guildmates (HELLO), so the Contest
--     tab can show who has the addon and which contests friends are in, ready to join.
-- Messages arrive through Sync/Sync.lua; contest state lives in Data/Store.lua.
local _, ns = ...

local Lobby = ns:NewModule("Lobby")
ns.Lobby = Lobby

local JOIN_TIMEOUT = 30        -- seconds to wait for the host (messages are throttled hard right after login)
local HELLO_REPLY_COOLDOWN = 60
local KNOWN_EXPIRY = 30 * 60   -- forget contests not heard of for this long

function Lobby:OnInitialize()
    self.known = {}    -- [contestId] = { contest, from, seen }: contests we heard about
    self.invites = {}  -- [contestId] = { contest, from, seen }
    self.presence = {} -- [battleTag] = { contestId, seen, via }: players we know have the addon
    self.replied = {}  -- [battleTag] = time of our last HELLO reply
    self.invited = {}  -- [battleTag] = time we invited them
end

local function Me() return ns.Player.battleTag end

local function Changed()
    ns.Events:Publish(ns.MSG.DATA_CHANGED, "presence")
end

---------------------------------------------------------------------------------------------------
-- Queries
---------------------------------------------------------------------------------------------------

function Lobby:Contest() return ns.Store:Contest() end

function Lobby:IsHost()
    local contest = self:Contest()
    return contest ~= nil and contest.host == Me()
end

function Lobby:HasAddon(battleTag)
    return self.presence[battleTag] ~= nil
end

function Lobby:PendingJoin()
    return self.pendingJoin
end

-- Clients greet every few minutes (Sync's HELLO_INTERVAL, 300 seconds); a player heard from within
-- a little over two greetings is taken to be online.
local ONLINE_WINDOW = 660

-- Other members of our contest who are online as far as we can tell: a Battle.net friend in this
-- game right now, or a player whose greeting arrived recently. Sorted BattleTags.
function Lobby:OnlineMembers()
    local contest, list = self:Contest(), {}
    if not contest then return list end
    local online, now = {}, GetTime()
    for _, friend in ipairs(ns.Friends:Online()) do
        if contest.members[friend.battleTag] then online[friend.battleTag] = true end
    end
    for tag, seen in pairs(self.presence) do
        if contest.members[tag] and now - seen.seen <= ONLINE_WINDOW then online[tag] = true end
    end
    online[Me() or ""] = nil
    for tag in pairs(online) do list[#list + 1] = tag end
    table.sort(list, function(a, b) return a:lower() < b:lower() end)
    return list
end

-- Contests we could join: invitations first, then others friends and guildmates are in.
function Lobby:Joinable()
    local mine, now = self:Contest(), GetTime()
    local list, seen = {}, {}
    local function Add(entry, invitedBy)
        local c = entry.contest
        if seen[c.id] or (mine and mine.id == c.id) or now - entry.seen > KNOWN_EXPIRY then return end
        seen[c.id] = true
        list[#list + 1] = { contest = c, invitedBy = invitedBy }
    end
    for _, entry in pairs(self.invites) do Add(entry, entry.from) end
    for _, entry in pairs(self.known) do Add(entry) end
    table.sort(list, function(a, b)
        if (a.invitedBy ~= nil) ~= (b.invitedBy ~= nil) then return a.invitedBy ~= nil end
        return a.contest.name:lower() < b.contest.name:lower()
    end)
    return list
end

-- Players we could invite: online friends and guildmates with the addon who aren't in our contest.
-- Friends without the addon are listed too (hasAddon = false), so the player knows to tell them.
function Lobby:Invitable()
    local contest = self:Contest()
    local members = contest and contest.members or {}
    local list, seen = {}, {}
    for _, friend in ipairs(ns.Friends:Online()) do
        if not members[friend.battleTag] then
            seen[friend.battleTag] = true
            list[#list + 1] = { battleTag = friend.battleTag, character = friend.character,
                hasAddon = self:HasAddon(friend.battleTag), invited = self.invited[friend.battleTag] ~= nil }
        end
    end
    for tag in pairs(self.presence) do
        if not seen[tag] and not members[tag] and tag ~= Me() then
            list[#list + 1] = { battleTag = tag, hasAddon = true, invited = self.invited[tag] ~= nil }
        end
    end
    table.sort(list, function(a, b)
        if a.hasAddon ~= b.hasAddon then return a.hasAddon end
        return a.battleTag:lower() < b.battleTag:lower()
    end)
    return list
end

---------------------------------------------------------------------------------------------------
-- Actions
---------------------------------------------------------------------------------------------------

-- opts = { name, format ("teams" default, "factions", "solo"), cap (per team, or in all for solo),
--          faction (nil = either; not for "factions"), teams = { name, ... } (2 to 4; "teams" only),
--          team = the creator's team (default 1, or their character's faction's side) }
function Lobby:Create(opts)
    if not ns.Player.ready then return false, "your identity is not known yet" end
    local current = self:Contest()
    if current and current.host == Me() and ns.Util.Count(current.members) > 1 then
        return false, "you already run a contest with other players in it"
    end
    if current and current.host ~= Me() then self:Leave() end
    local now, me = ns.Compat.Now(), Me()
    local format = (opts.format == "factions" or opts.format == "solo") and opts.format or "teams"
    local teams, team = {}, nil
    if format == "teams" then
        local names, defaults = opts.teams or {}, ns.Rules.defaultTeams
        for i = 1, math.min(math.max(#names, 2), #defaults) do
            teams[i] = { name = (names[i] and names[i] ~= "" and names[i]) or defaults[i].name }
        end
        team = (opts.team and teams[opts.team]) and opts.team or 1
    elseif format == "factions" then
        team = (opts.team and ns.Rules.factionTeams[opts.team]) and opts.team or ns.Teams:OwnFactionSide()
    end
    local record = ns.Protocol.SanitizeContest({
        id = me .. "-" .. now, name = opts.name, host = me, createdAt = now, format = format, cap = opts.cap,
        faction = opts.faction, state = "lobby", rev = 1, updatedAt = now, teams = teams,
        members = { [me] = { team = team, joinedAt = now } },
    })
    if not record or not record.members[me] then return false, "the contest's settings are not valid" end
    ns.Store:AdoptContest(record)
    ns.Print("Contest \"%s\" created. Invite friends from the %s tab (/hct).", record.name,
        format == "solo" and "Players" or "Teams")
    ns.Sync:SendHello(false)
    return true
end

-- Asks to join `contest` on team `team` (nil when every player is on their own), or to switch to it
-- if we're already in. Players choose their own team; the host's client checks there is room.
function Lobby:RequestJoin(contest, team)
    local me = Me()
    if contest.host == me then return self:Seat(me, team) end
    local current = self:Contest()
    if current and current.id ~= contest.id and current.host == me and ns.Util.Count(current.members) > 1 then
        return false, "you run another contest with other players in it"
    end
    local ok, reason = ns.Sync:SendTo(contest.host, ns.Protocol.JOIN, { contest = contest.id, team = team })
    if not ok then return false, string.format("can't reach %s (%s)", contest.host, reason) end
    local pending = { id = contest.id, team = team, host = contest.host, at = GetTime() }
    self.pendingJoin = pending
    Changed()
    ns.Events:After(JOIN_TIMEOUT, self, function()
        if self.pendingJoin == pending then
            self.pendingJoin = nil
            ns.Print("No answer from %s. The contest's creator has to be online for players to join.", contest.host)
            Changed()
        end
    end, "Lobby:joinTimeout")
    return true
end

function Lobby:Leave()
    local contest = self:Contest()
    if not contest then return false, "you are not in a contest" end
    if contest.host == Me() and ns.Util.Count(contest.members) > 1 then
        return false, "you created this contest, so you can't leave while others are in it"
    end
    if contest.host ~= Me() then
        ns.Sync:SendTo(contest.host, ns.Protocol.LEAVE, { contest = contest.id })
    end
    ns.Store:MarkLeft(contest.id)
    ns.Store:LeaveContest()
    ns.Print("You left \"%s\".", contest.name)
    return true
end

function Lobby:Start()
    local contest = self:Contest()
    if not self:IsHost() or contest.state ~= "lobby" then return false, "only the contest's creator can start it" end
    ns.Store:MutateContest(function(c)
        c.state, c.startedAt = "started", ns.Compat.Now()
        return true
    end)
    ns.Print("|cff40ff40\"%s\" has started!|r %sGood luck!", contest.name, Lobby.LockedNote(contest))
    return true
end

function Lobby:Invite(battleTag)
    local contest = self:Contest()
    if not contest then return false, "you are not in a contest" end
    local ok, reason = ns.Sync:SendTo(battleTag, ns.Protocol.INVITE, { contest = contest })
    if not ok then return false, reason end
    self.invited[battleTag] = GetTime()
    ns.Print("Invited %s to \"%s\".", battleTag, contest.name)
    Changed()
    return true
end

---------------------------------------------------------------------------------------------------
-- Host side
---------------------------------------------------------------------------------------------------

-- Seats a player on a team of our contest (any team: nil, when every player is on their own) if
-- the rules allow. Returns ok, reason.
function Lobby:Seat(battleTag, team)
    local contest = self:Contest()
    if not contest or contest.host ~= Me() then return false, "only the contest's creator can seat players" end
    local member = contest.members[battleTag]
    if ns.Teams:IsSolo(contest) then
        if member then return true end
        if not ns.Teams:HasRoom(contest, nil, battleTag) then return false, "the contest is full" end
        team = nil
    else
        team = tonumber(team)
        if not team or not contest.teams[team] then return false, "there is no such team" end
        if member and member.team == team then return true end
        if member and contest.state == "started" then return false, "teams are locked now that the contest has started" end
        if not ns.Teams:HasRoom(contest, team, battleTag) then
            return false, string.format("%s is full", contest.teams[team].name)
        end
    end
    ns.Store:MutateContest(function(c)
        c.members[battleTag] = { team = team, joinedAt = member and member.joinedAt or ns.Compat.Now() }
        return true
    end)
    if battleTag ~= Me() then
        if not team then
            ns.Print("%s joined.", battleTag)
        else
            ns.Print("%s %s %s.", battleTag, member and "switched to" or "joined", ns.Teams:Colored(team))
        end
    end
    return true
end

-- "Teams are locked. " for a started contest with teams; "" without teams.
function Lobby.LockedNote(contest)
    return ns.Teams:IsSolo(contest) and "" or "Teams are locked. "
end

function Lobby:OnJoinRequest(from, data)
    local contest = self:Contest()
    if type(data) ~= "table" or not contest or data.contest ~= contest.id or contest.host ~= Me() then return end
    local ok, reason = self:Seat(from, data.team)
    if ok then
        -- They aren't a member on their side yet, so send them the contest directly too.
        ns.Sync:SendTo(from, ns.Protocol.CONTEST, { contest = self:Contest() })
    else
        ns.Sync:SendTo(from, ns.Protocol.DENY, { contest = contest.id, reason = reason })
    end
end

function Lobby:OnLeaveRequest(from, data)
    local contest = self:Contest()
    if type(data) ~= "table" or not contest or data.contest ~= contest.id or contest.host ~= Me() then return end
    if not contest.members[from] then return end
    ns.Store:MutateContest(function(c)
        c.members[from] = nil
        return true
    end)
    ns.Print("%s left the contest.", from)
end

---------------------------------------------------------------------------------------------------
-- Everyone
---------------------------------------------------------------------------------------------------

function Lobby:Remember(record, from)
    local entry = self.known[record.id]
    if not entry or (record.rev or 0) >= (entry.contest.rev or 0) then
        self.known[record.id] = { contest = record, from = from, seen = GetTime() }
    else
        entry.seen = GetTime()
    end
end

-- A copy of a contest record. Returns true if it changed the contest we are in.
function Lobby:OnContest(from, record)
    local mine, me = self:Contest(), Me()
    if mine and mine.id == record.id then
        local wasStarted = mine.state == "started"
        if not ns.Store:ApplyContest(record) then return false end
        if not record.members[me] then
            ns.Store:LeaveContest()
            ns.Print("You are no longer in \"%s\".", record.name)
        elseif record.state == "started" and not wasStarted then
            ns.Print("|cff40ff40\"%s\" has started!|r %sGood luck!", record.name, Lobby.LockedNote(record))
        end
        return true
    end

    if record.members[me] and ns.Store:HasLeft(record.id) then
        -- We left while the host was away; tell them again.
        ns.Sync:SendTo(record.host, ns.Protocol.LEAVE, { contest = record.id }, "BULK")
    elseif record.members[me] and ((self.pendingJoin and self.pendingJoin.id == record.id) or not mine) then
        self.pendingJoin = nil
        self.invites[record.id] = nil
        ns.Store:AdoptContest(record)
        local team = record.members[me].team
        if team then
            ns.Print("You joined %s in \"%s\". Good luck!", ns.Teams:Colored(team, nil, record), record.name)
        else
            ns.Print("You joined \"%s\". Good luck!", record.name)
        end
        Changed()
        return true
    end
    self:Remember(record, from)
    Changed()
    return false
end

function Lobby:OnDeny(_, data)
    local pending = self.pendingJoin
    if type(data) ~= "table" or not pending or data.contest ~= pending.id then return end
    self.pendingJoin = nil
    ns.Print("Couldn't join: %s.", ns.Compat.ReadableString(data.reason) or "no reason given")
    Changed()
end

function Lobby:OnInvite(from, data)
    local record = type(data) == "table" and ns.Protocol.SanitizeContest(data.contest)
    if not record then return end
    local mine = self:Contest()
    if mine and mine.id == record.id then return end
    self.invites[record.id] = { contest = record, from = from, seen = GetTime() }
    self:Remember(record, from)
    StaticPopup_Show("HCT_INVITE", from, record.name)
    Changed()
end

function Lobby:OnHello(from, data)
    if type(data) ~= "table" then return end
    local record = data.contest and ns.Protocol.SanitizeContest(data.contest)
    self.presence[from] = { contestId = record and record.id or nil, seen = GetTime() }
    if record then self:OnContest(from, record) end
    if data.reply and (not self.replied[from] or GetTime() - self.replied[from] > HELLO_REPLY_COOLDOWN) then
        self.replied[from] = GetTime()
        ns.Sync:SendHello(false, from)
    end
    Changed()
end

StaticPopupDialogs.HCT_INVITE = {
    text = "%s invited you to the contest \"%s\".\n\nOpen the Contest tab to join?",
    button1 = "Open",
    button2 = "Not now",
    OnAccept = function() ns.MainWindow:Show("contest") end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

-- Sync/Sync.lua
-- Keeps every member's copy of the contest data in step. Messages travel over the guild channel and
-- over Battle.net to online friends who are in the same contest (Sync/Transport.lua).
--
--   * Owner updates: when one of our records changes we send it, within seconds for urgent changes
--     (level, death, achievements) and at most every few minutes for counters.
--   * Forwarding: records that changed our copy are passed on to member friends who weren't the
--     sender, so two members who aren't friends still hear about each other through a mutual friend.
--     Merging is idempotent (Data/Store.lua), so forwarding stops by itself once everyone has a record.
--   * Catch-up: on login we send our own records and a digest of what we have (REQ). Others answer
--     with what we lack. Owners answer at once; relays wait a random few seconds and skip anything
--     someone else already sent.
--   * Safety net: our own records are re-sent every 15 minutes, because the client drops messages
--     during encounter lockdown.
-- Lobby messages (presence, invitations, joining) are handed to Data/Lobby.lua.
local _, ns = ...

local Sync = ns:NewModule("Sync")
ns.Sync = Sync

local URGENT_DELAY = 3        -- seconds to coalesce urgent changes
local FORWARD_DELAY = 3       -- seconds to coalesce records to pass on
local ROUTINE_INTERVAL = 300  -- seconds between sends of non-urgent changes
local FULL_INTERVAL = 900     -- seconds between full re-sends of our own records
local HELLO_INTERVAL = 300    -- seconds between presence messages
local RELAY_DELAY_MIN, RELAY_DELAY_MAX = 2, 8
local LOCKDOWN_RETRY = 10
local RECORDS_PER_MESSAGE = 15
local ANNOUNCE_WINDOW = 600   -- only announce deaths/achievements that happened this recently

local function EmptyRecords() return { users = {}, characters = {} } end

function Sync:OnInitialize()
    self.dirty = EmptyRecords()   -- own records changed since the last send
    self.pending = EmptyRecords() -- relay answers waiting for their random delay
    self.forward = self:EmptyForward()
    self.lastRoutineSend = 0
    self.warned = {}
end

function Sync:OnEnable()
    ns.Transport:SetHandler(function(text, meta) self:OnMessage(text, meta) end)
    ns.Events:Subscribe(ns.MSG.IDENTITY_READY, self, self.OnIdentityReady)
    ns.Events:Subscribe(ns.MSG.TRACKING_STARTED, self, self.OnTrackingStarted)
    ns.Events:Subscribe(ns.MSG.SELF_CHANGED, self, self.OnSelfChanged)
end

---------------------------------------------------------------------------------------------------
-- Sending
---------------------------------------------------------------------------------------------------

function Sync:CanSend()
    if not ns.Player.ready then return false, "your identity is not known yet" end
    if ns.Compat.InChatLockdown() then return false, "chat lockdown" end
    return true
end

-- Online Battle.net friends who are in our contest.
function Sync:MemberFriends()
    local contest = ns.Store:Contest()
    local list = {}
    if not contest then return list end
    for _, friend in ipairs(ns.Friends:Online()) do
        if contest.members[friend.battleTag] then list[#list + 1] = friend end
    end
    return list
end

-- Sends one message. targets = { guild = bool, friends = { friend entry, ... } }; nil means our
-- contest (the guild and every member friend). During lockdown the send is retried later.
function Sync:Send(msgType, data, priority, targets, attempt)
    local ok, reason = self:CanSend()
    if not ok then
        if reason == "chat lockdown" and (attempt or 1) < 30 then
            ns.Events:After(LOCKDOWN_RETRY, self, function()
                self:Send(msgType, data, priority, targets, (attempt or 1) + 1)
            end, "Sync:retry")
        else
            ns.Log:Debug("Not sending %s: %s", msgType, reason)
        end
        return false
    end
    targets = targets or { guild = true, friends = self:MemberFriends() }
    local text = ns.Protocol.Encode(msgType, data)
    local sent = 0
    if targets.guild and ns.Transport:SendGuild(text, priority) then sent = sent + 1 end
    for _, friend in ipairs(targets.friends or {}) do
        if ns.Transport:SendBattleNet(friend.gameAccountID, text, priority) then sent = sent + 1 end
    end
    ns.Log:Debug("Sent %s (%d bytes) on %d %s", msgType, #text, sent, ns.Util.Plural(sent, "channel"))
    return sent > 0
end

-- Sends a message to one player: over Battle.net if they are an online friend, otherwise on the
-- guild channel addressed to them. Returns false when there is no way to reach them.
function Sync:SendTo(battleTag, msgType, data, priority)
    local ok, reason = self:CanSend()
    if not ok then return false, reason end
    local text = ns.Protocol.Encode(msgType, data, battleTag)
    local friend = ns.Friends:Get(battleTag)
    if friend then
        ns.Transport:SendBattleNet(friend.gameAccountID, text, priority or "ALERT")
        return true
    end
    if ns.Transport:SendGuild(text, priority or "ALERT") then return true end
    return false, "they are not an online Battle.net friend or in your guild"
end

-- Tells friends and guildmates that we have the addon, and which contest we are in.
function Sync:SendHello(reply, to)
    local data = { contest = ns.Store:Contest(), reply = reply }
    if to then return self:SendTo(to, ns.Protocol.HELLO, data, "BULK") end
    return self:Send(ns.Protocol.HELLO, data, "BULK", { guild = true, friends = ns.Friends:Online() })
end

-- Sends user and character records in batches, so one large sync can't monopolize the channel.
function Sync:SendRecords(users, characters, priority, targets)
    local batch, count = EmptyRecords(), 0
    local function Flush()
        if count > 0 then self:Send(ns.Protocol.UPDATE, batch, priority, targets) end
        batch, count = EmptyRecords(), 0
    end
    for _, user in ipairs(users) do
        batch.users[#batch.users + 1] = user
        count = count + 1
        if count >= RECORDS_PER_MESSAGE then Flush() end
    end
    for _, char in ipairs(characters) do
        batch.characters[#batch.characters + 1] = char
        count = count + 1
        if count >= RECORDS_PER_MESSAGE then Flush() end
    end
    Flush()
end

local function OwnRecords()
    local tag = ns.Player.battleTag
    local users = {}
    local user = tag and ns.Store:GetUser(tag)
    if user then users[1] = user end
    return users, tag and ns.Store:CharactersOf(tag) or {}
end

function Sync:InContest()
    return ns.Store:Contest() ~= nil and ns.Player:IsMember()
end

function Sync:BroadcastOwn(priority)
    if not self:InContest() then return end
    local users, characters = OwnRecords()
    self.dirty = EmptyRecords()
    self.lastRoutineSend = GetTime()
    self:SendRecords(users, characters, priority or "BULK")
    if ns.Lobby:IsHost() then self:Send(ns.Protocol.CONTEST, { contest = ns.Store:Contest() }, priority or "BULK") end
end

function Sync:FlushDirty()
    if not self:InContest() then return end
    local users, characters = {}, {}
    for tag in pairs(self.dirty.users) do
        local user = ns.Store:GetUser(tag)
        if user then users[#users + 1] = user end
    end
    for guid in pairs(self.dirty.characters) do
        local char = ns.Store:GetCharacter(guid)
        if char then characters[#characters + 1] = char end
    end
    self.dirty = EmptyRecords()
    self.lastRoutineSend = GetTime()
    if #users + #characters > 0 then self:SendRecords(users, characters, "NORMAL") end
end

function Sync:RequestCatchUp()
    if not self:InContest() then return end
    self:Send(ns.Protocol.REQUEST, ns.Store:Digest(), "BULK")
end

-- Full resync, from /hct sync.
function Sync:ForceSync()
    self:SendHello(true)
    self:BroadcastOwn("NORMAL")
    self:RequestCatchUp()
end

---------------------------------------------------------------------------------------------------
-- Local events
---------------------------------------------------------------------------------------------------

function Sync:OnIdentityReady()
    -- Let the login traffic of other addons settle before adding ours.
    ns.Events:After(5 + math.random() * 5, self, function()
        self:SendHello(true)
        self.loginSent = true
        self:BroadcastOwn("BULK")
        self:RequestCatchUp()
    end, "Sync:login")
    if not self.ticker then
        self.ticker = ns.Events:Every(60, self, self.OnTick, "Sync:tick")
    end
end

-- Joined a contest during the session (at login, OnIdentityReady covers it).
function Sync:OnTrackingStarted()
    if not self.loginSent then return end
    ns.Events:After(2, self, function()
        self:BroadcastOwn("NORMAL")
        self:RequestCatchUp()
    end, "Sync:joined")
end

function Sync:OnSelfChanged(kind, key, urgent)
    if kind == "contest" then
        -- Membership and the start are worth sending right away, to members and to anyone waiting.
        self:Send(ns.Protocol.CONTEST, { contest = ns.Store:Contest() }, "ALERT")
        return
    end
    local bucket = kind == "user" and self.dirty.users or self.dirty.characters
    bucket[key] = true
    -- Changes made while logging in go out with the login broadcast.
    if urgent and self.loginSent then
        if self.urgentTimer then self.urgentTimer:Cancel() end
        self.urgentTimer = ns.Events:After(URGENT_DELAY, self, function()
            self.urgentTimer = nil
            self:FlushDirty()
        end, "Sync:urgent")
    end
end

function Sync:OnTick()
    local now = GetTime()
    self.sinceFull = (self.sinceFull or 0) + 60
    self.sinceHello = (self.sinceHello or 0) + 60
    if self.sinceHello >= HELLO_INTERVAL then
        self.sinceHello = 0
        self:SendHello(false)
    end
    if self.sinceFull >= FULL_INTERVAL then
        self.sinceFull = 0
        self:BroadcastOwn("BULK")
        self:RequestCatchUp()
    elseif (next(self.dirty.users) or next(self.dirty.characters)) and now - self.lastRoutineSend >= ROUTINE_INTERVAL then
        self:FlushDirty()
    end
end

---------------------------------------------------------------------------------------------------
-- Receiving
---------------------------------------------------------------------------------------------------

local LOBBY_HANDLERS = {
    [ns.Protocol.HELLO] = "OnHello",
    [ns.Protocol.INVITE] = "OnInvite",
    [ns.Protocol.JOIN] = "OnJoinRequest",
    [ns.Protocol.DENY] = "OnDeny",
    [ns.Protocol.LEAVE] = "OnLeaveRequest",
}

function Sync:OnMessage(text, meta)
    local envelope, err = ns.Protocol.Decode(text)
    if not envelope then
        ns.Log:Debug("Dropped message via %s: %s", meta.via, err)
        return
    end
    if envelope.g and envelope.g == ns.Player.guid then return end -- our own echo
    if envelope.v ~= ns.PROTOCOL then
        if envelope.v > ns.PROTOCOL and not self.warned.newer then
            self.warned.newer = true
            ns.Print("%s runs a newer version (%s). Please update the addon.",
                tostring(meta.battleTag or meta.sender), tostring(envelope.av))
        end
        return
    end
    if envelope.to and envelope.to ~= ns.Player.battleTag then return end -- addressed to someone else
    -- Over Battle.net the sender is vouched for by the friends list; on the guild channel we take
    -- the envelope's word for it.
    local from = meta.battleTag or (type(envelope.b) == "string" and envelope.b) or nil
    if not from then return end
    meta.from = from

    local handler = LOBBY_HANDLERS[envelope.t]
    if handler then
        ns.Lobby[handler](ns.Lobby, from, envelope.d, meta)
        return
    end

    -- The contest record is read by anyone: it is also how a player learns they were seated.
    if envelope.t == ns.Protocol.CONTEST then
        local record = type(envelope.d) == "table" and ns.Protocol.SanitizeContest(envelope.d.contest)
        if record and ns.Lobby:OnContest(from, record) then self:QueueForward("contest", record.id, meta) end
        return
    end

    local contest = ns.Store:Contest()
    if not contest or envelope.c ~= contest.id then return end -- another contest's data
    if envelope.t == ns.Protocol.UPDATE then
        self:OnUpdate(envelope.d, meta)
    elseif envelope.t == ns.Protocol.REQUEST then
        self:OnRequest(envelope.d, meta)
    else
        ns.Log:Debug("Unknown message type %s from %s", tostring(envelope.t), from)
    end
end

function Sync:OnUpdate(data, meta)
    if type(data) ~= "table" then return end
    local anyChange, announcements = false, {}

    for _, raw in ipairs(type(data.users) == "table" and data.users or {}) do
        local user = ns.Protocol.SanitizeUser(raw)
        if user then
            if meta.via == "guild" then self:NoteSeen(self.pending.users, user.battleTag, user.rev) end
            if ns.Store:ApplyUser(user) then
                anyChange = true
                self:QueueForward("users", user.battleTag, meta)
            end
        end
    end
    for _, raw in ipairs(type(data.characters) == "table" and data.characters or {}) do
        local char = ns.Protocol.SanitizeCharacter(raw)
        if char then
            if meta.via == "guild" then self:NoteSeen(self.pending.characters, char.guid, char.rev) end
            local changed, events = ns.Store:ApplyCharacter(char)
            if changed then
                anyChange = true
                self:QueueForward("characters", char.guid, meta)
                for _, e in ipairs(events) do
                    e.guid = char.guid
                    announcements[#announcements + 1] = e
                end
            end
        end
    end

    if anyChange then
        ns.Log:Debug("Merged update from %s via %s", meta.from, meta.via)
        ns.Events:Publish(ns.MSG.DATA_CHANGED, "all")
        self:Announce(announcements)
    end
end

-- Another client just sent this record to the whole guild; if it is at least as new as the one we
-- were going to relay, our copy is redundant. (Only for the guild channel: everyone there hears every
-- message, while a Battle.net message reached us alone.)
function Sync:NoteSeen(pending, key, rev)
    if pending[key] and rev >= pending[key] then pending[key] = nil end
end

function Sync:OnRequest(data, meta)
    local digest = ns.Protocol.SanitizeDigest(data)
    if not digest then return end
    local myTag = ns.Player.battleTag
    local ownUsers, ownChars = {}, {}
    local relay = false

    local contest = ns.Store:Contest()
    if (contest.rev or 0) > digest.contest then
        self:Send(ns.Protocol.CONTEST, { contest = contest }, "NORMAL")
    end
    for tag, user in pairs(ns.Store:Users()) do
        local rev = user.rev or 0
        if rev > (digest.users[tag] or -1) then
            if tag == myTag then ownUsers[#ownUsers + 1] = user
            else self.pending.users[tag] = math.max(self.pending.users[tag] or 0, rev); relay = true end
        end
    end
    for guid, char in pairs(ns.Store:Characters()) do
        local rev = char.rev or 0
        if rev > (digest.characters[guid] or -1) then
            if char.owner == myTag then ownChars[#ownChars + 1] = char
            else self.pending.characters[guid] = math.max(self.pending.characters[guid] or 0, rev); relay = true end
        end
    end

    ns.Log:Debug("Request from %s: %d own and %s relayed records to send", meta.from,
        #ownUsers + #ownChars, relay and "some" or "no")
    if #ownUsers + #ownChars > 0 then self:SendRecords(ownUsers, ownChars, "NORMAL") end
    if relay and not self.relayTimer then
        local delay = RELAY_DELAY_MIN + math.random() * (RELAY_DELAY_MAX - RELAY_DELAY_MIN)
        self.relayTimer = ns.Events:After(delay, self, self.FlushRelay, "Sync:relay")
    end
end

function Sync:FlushRelay()
    self.relayTimer = nil
    local users, characters = {}, {}
    for tag in pairs(self.pending.users) do
        local user = ns.Store:GetUser(tag)
        if user then users[#users + 1] = user end
    end
    for guid in pairs(self.pending.characters) do
        local char = ns.Store:GetCharacter(guid)
        if char then characters[#characters + 1] = char end
    end
    self.pending = EmptyRecords()
    if #users + #characters > 0 then
        ns.Log:Debug("Relaying %d records", #users + #characters)
        self:SendRecords(users, characters, "BULK")
    end
end

---------------------------------------------------------------------------------------------------
-- Forwarding through mutual friends
---------------------------------------------------------------------------------------------------

function Sync:EmptyForward()
    -- [key] = { from = sender's BattleTag, bnet = arrived over Battle.net }
    return { users = {}, characters = {}, contest = nil }
end

-- Remembers a record that changed our copy, to pass on to member friends other than the player we
-- got it from. Records that arrived over Battle.net also go to the guild, which hasn't heard them.
function Sync:QueueForward(kind, key, meta)
    local entry = { from = meta.from, bnet = meta.via == "bnet" }
    if kind == "contest" then self.forward.contest = entry else self.forward[kind][key] = entry end
    if not self.forwardTimer then
        self.forwardTimer = ns.Events:After(FORWARD_DELAY, self, self.FlushForward, "Sync:forward")
    end
end

function Sync:FlushForward()
    self.forwardTimer = nil
    local f = self.forward
    self.forward = self:EmptyForward()
    local contest = ns.Store:Contest()
    if not contest then return end

    -- Each destination gets the records it didn't send us: every member friend over Battle.net,
    -- and the guild for records that came over Battle.net.
    local destinations = {}
    for _, friend in ipairs(self:MemberFriends()) do
        destinations[#destinations + 1] = { targets = { friends = { friend } }, wants = function(entry) return entry.from ~= friend.battleTag end }
    end
    destinations[#destinations + 1] = { targets = { guild = true }, wants = function(entry) return entry.bnet end }

    local count = 0
    for _, dest in ipairs(destinations) do
        if f.contest and dest.wants(f.contest) then
            self:Send(ns.Protocol.CONTEST, { contest = contest }, "BULK", dest.targets)
        end
        local users, characters = {}, {}
        for tag, entry in pairs(f.users) do
            if dest.wants(entry) then users[#users + 1] = ns.Store:GetUser(tag) end
        end
        for guid, entry in pairs(f.characters) do
            if dest.wants(entry) then characters[#characters + 1] = ns.Store:GetCharacter(guid) end
        end
        if #users + #characters > 0 then
            count = count + #users + #characters
            self:SendRecords(users, characters, "BULK", dest.targets)
        end
    end
    if count > 0 then ns.Log:Debug("Forwarded %d records", count) end
end

---------------------------------------------------------------------------------------------------
-- Announcements
---------------------------------------------------------------------------------------------------

function Sync:Announce(events)
    if not ns.Store.settings.notifications then return end
    local now = ns.Compat.Now()
    for _, e in ipairs(events) do
        local char = ns.Store:GetCharacter(e.guid)
        if char then
            local who = ns.Util.ClassColored(char.class, char.name or "?")
            if e.kind == "death" and char.diedAt and now - char.diedAt <= ANNOUNCE_WINDOW then
                ns.Print("|cffff4040%s|r has died at level %s.", who, tostring(char.diedLevel or char.level))
            elseif e.kind == "completion" and e.timestamp and now - e.timestamp <= ANNOUNCE_WINDOW then
                local def = ns.Definitions.byId[e.id]
                if def then ns.Print("%s earned |cffffd100%s|r.", who, def.name) end
            end
        end
    end
end

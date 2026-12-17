-- Sync/Transport.lua
-- Moves serialized messages between players over two channels:
--   guild     the guild addon channel (AceComm), heard by every guild member with the addon
--   bnet      Battle.net game data to one online friend, across guilds and realms
-- Battle.net messages are limited to 255 bytes and may arrive out of order, so longer ones are sent
-- as numbered parts ("id~part~count~payload") and put back together by part number.
-- Received messages go to the handler set with Transport:SetHandler(fn(text, meta)), where meta is
-- { via = "guild", sender = name } or { via = "bnet", battleTag = sender's tag, gameAccountID }.
local _, ns = ...

local Transport = ns:NewModule("Transport")
ns.Transport = Transport

local BN_PART_SIZE = 230     -- payload bytes per Battle.net part, leaving room for the header
local PARTIAL_TIMEOUT = 60   -- seconds to wait for the rest of a split message

local CTL -- ChatThrottleLib, shipped with AceComm; queues and paces sends

function Transport:OnInitialize()
    self.partials = {}
    self.nextId = math.random(1, 1000)
end

function Transport:OnEnable()
    CTL = _G.ChatThrottleLib
    ns.addon:RegisterComm(ns.PREFIX, function(prefix, text, distribution, sender)
        if prefix == ns.PREFIX and distribution == "GUILD" then
            self:Deliver(text, { via = "guild", sender = sender })
        end
    end)
    ns.Events:On("BN_CHAT_MSG_ADDON", self, self.OnBattleNet)
end

function Transport:SetHandler(fn)
    self.handler = fn
end

function Transport:Deliver(text, meta)
    if self.handler then ns.SafeCall("Transport:receive", self.handler, text, meta) end
end

---------------------------------------------------------------------------------------------------
-- Sending
---------------------------------------------------------------------------------------------------

-- Every guild message uses one priority on purpose. AceComm reassembles a split message by sender,
-- prefix and channel, and ChatThrottleLib keeps a queue per priority, so two long messages sent at
-- different priorities could interleave their parts and corrupt each other.
local GUILD_PRIORITY = "NORMAL"

function Transport:SendGuild(text)
    if not IsInGuild() then return false end
    ns.addon:SendCommMessage(ns.PREFIX, text, "GUILD", nil, GUILD_PRIORITY)
    return true
end

local function MessageId(self)
    self.nextId = (self.nextId % 99999) + 1
    return string.format("%x", self.nextId)
end

function Transport:SendBattleNet(gameAccountID, text, priority)
    if not CTL or not CTL.BNSendGameData then return false end
    local id = MessageId(self)
    local count = math.max(1, math.ceil(#text / BN_PART_SIZE))
    for part = 1, count do
        local payload = text:sub((part - 1) * BN_PART_SIZE + 1, part * BN_PART_SIZE)
        CTL:BNSendGameData(priority or "NORMAL", ns.PREFIX, string.format("%s~%d~%d~%s", id, part, count, payload),
            "WHISPER", gameAccountID)
    end
    return true
end

---------------------------------------------------------------------------------------------------
-- Receiving Battle.net parts
---------------------------------------------------------------------------------------------------

function Transport:OnBattleNet(_, prefix, text, _, senderID)
    if prefix ~= ns.PREFIX or type(text) ~= "string" then return end
    local id, part, count, payload = text:match("^(%x+)~(%d+)~(%d+)~(.*)$")
    part, count = tonumber(part), tonumber(count)
    if not id or not part or not count or part < 1 or part > count or count > 500 then return end

    local now = GetTime()
    for key, partial in pairs(self.partials) do
        if now - partial.started > PARTIAL_TIMEOUT then self.partials[key] = nil end
    end

    local key = tostring(senderID) .. ":" .. id
    local partial = self.partials[key]
    if not partial then
        partial = { started = now, count = count, parts = {}, received = 0 }
        self.partials[key] = partial
    end
    if partial.count ~= count or partial.parts[part] then return end
    partial.parts[part] = payload
    partial.received = partial.received + 1
    if partial.received < count then return end

    self.partials[key] = nil
    local battleTag = ns.Friends:BattleTagFor(senderID)
    if not battleTag then
        ns.Log:Debug("Ignored Battle.net data from an account that is not a friend (%s).", tostring(senderID))
        return
    end
    self:Deliver(table.concat(partial.parts), { via = "bnet", battleTag = battleTag, gameAccountID = senderID })
end

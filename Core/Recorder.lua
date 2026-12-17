-- Core/Recorder.lua
-- /hct record: writes the game events that fire, and what they carry, to the debug log. For finding
-- out how this client reports something (a duel, training a pet ability, falling damage) before
-- writing a tracker for it: start recording, do the thing, stop, /reload, read the log.
local _, ns = ...

local Recorder = {}
ns.Recorder = Recorder

local MAX_SECONDS = 600
local MAX_PER_EVENT = 12   -- lines per event name; later ones are only counted
local MAX_ARGS = 8
local MAX_TEXT = 120

-- Events that fire constantly and say little; counted, never written out.
local NOISY = {
    COMBAT_LOG_EVENT_UNFILTERED = true, CHAT_MSG_ADDON = true, CHAT_MSG_ADDON_LOGGED = true,
    BN_CHAT_MSG_ADDON = true, UNIT_AURA = true, UNIT_POWER_FREQUENT = true, UNIT_POWER_UPDATE = true,
    UNIT_HEALTH = true, UNIT_MAXHEALTH = true, UNIT_ABSORB_AMOUNT_CHANGED = true, UNIT_THREAT_LIST_UPDATE = true,
    UNIT_THREAT_SITUATION_UPDATE = true, NAME_PLATE_UNIT_ADDED = true, NAME_PLATE_UNIT_REMOVED = true,
    UPDATE_MOUSEOVER_UNIT = true, CURSOR_CHANGED = true, MODIFIER_STATE_CHANGED = true,
    ACTIONBAR_UPDATE_COOLDOWN = true, ACTIONBAR_UPDATE_USABLE = true, ACTIONBAR_UPDATE_STATE = true,
    SPELL_UPDATE_COOLDOWN = true, SPELL_UPDATE_USABLE = true, BAG_UPDATE_COOLDOWN = true,
    PLAYER_STARTED_MOVING = true, PLAYER_STOPPED_MOVING = true, WORLD_CURSOR_TOOLTIP_UPDATE = true,
    UNIT_PORTRAIT_UPDATE = true, UNIT_MODEL_CHANGED = true, COMPANION_UPDATE = true, GUILD_ROSTER_UPDATE = true,
}

-- Unit events about other players and mobs (party, raid, nameplates) are counted, not written.
local function AboutSomeoneElse(first)
    return type(first) == "string" and not ns.Compat.IsSecret(first)
        and (first:match("^nameplate") or first:match("^raid") or first:match("^party") or first:match("^arena"))
end

local function Preview(value)
    if ns.Compat.IsSecret(value) then return "<secret>" end
    local kind = type(value)
    if kind == "string" then
        if #value > MAX_TEXT then value = value:sub(1, MAX_TEXT) .. "..." end
        return string.format("%q", value)
    elseif kind == "table" then
        return "<table>"
    end
    return tostring(value)
end

function Recorder:IsRecording()
    return self.frame ~= nil
end

function Recorder:Start(seconds)
    if self.frame then return end
    seconds = math.min(tonumber(seconds) or MAX_SECONDS, MAX_SECONDS)
    self.counts, self.started = {}, GetTime()
    local frame = CreateFrame("Frame")
    frame:SetScript("OnEvent", function(_, event, ...) self:OnEvent(event, ...) end)
    if not pcall(frame.RegisterAllEvents, frame) then
        ns.Print("This client does not let addons listen to every event.")
        return
    end
    self.frame = frame
    self.timer = C_Timer.NewTimer(seconds, function() ns.SafeCall("Recorder:Stop", self.Stop, self) end)
    ns.Log:Info("[rec] recording started")
    ns.Print("Recording game events for up to %d minutes. Do the thing you want to test, then |cffffd100/hct record|r again to stop.",
        math.floor(seconds / 60))
end

function Recorder:OnEvent(event, ...)
    local count = (self.counts[event] or 0) + 1
    self.counts[event] = count
    if NOISY[event] or count > MAX_PER_EVENT or AboutSomeoneElse((...)) then return end
    local args = {}
    for i = 1, math.min(select("#", ...), MAX_ARGS) do args[i] = Preview((select(i, ...))) end
    ns.Log:Info("[rec] %+.1fs %s %s", GetTime() - self.started, event, table.concat(args, ", "))
end

function Recorder:Stop()
    if not self.frame then return end
    self.frame:UnregisterAllEvents()
    self.frame:SetScript("OnEvent", nil)
    self.frame = nil
    if self.timer then self.timer:Cancel() end
    local names = ns.Util.SortedKeys(self.counts, function(a, b) return self.counts[a] > self.counts[b] end)
    local parts = {}
    for i = 1, math.min(#names, 40) do parts[i] = names[i] .. " x" .. self.counts[names[i]] end
    ns.Log:Info("[rec] stopped after %.0fs; %d kinds of event: %s", GetTime() - self.started, #names, table.concat(parts, ", "))
    ns.Print("Recording stopped (%d kinds of event). |cffffd100/reload|r to save it, then share the log.", #names)
end

function Recorder:Toggle(seconds)
    if self:IsRecording() then self:Stop() else self:Start(seconds) end
end

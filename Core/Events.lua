-- Core/Events.lua
-- One dispatcher for WoW events and for the addon's internal messages (observer pattern).
--
--   ns.Events:On("PLAYER_LEVEL_UP", self, self.OnLevelUp)  -- handler(self, event, ...)
--   ns.Events:Subscribe(ns.MSG.DATA_CHANGED, self, self.Refresh)
--   ns.Events:Publish(ns.MSG.DATA_CHANGED, "character", guid)
--
-- Every handler runs through ns.SafeCall, so one failing handler is logged and the rest still run.
-- Events the running client doesn't know (or forbids, like COMBAT_LOG_EVENT_UNFILTERED on Forever)
-- are logged and skipped instead of raising.
local _, ns = ...

local Events = {}
ns.Events = Events

local eventHandlers = {}   -- [event] = { { owner, fn }, ... }
local messageHandlers = {} -- [message] = { { owner, fn }, ... }

local frame = CreateFrame("Frame")

local function Dispatch(list, label, ...)
    if not list then return end
    -- Copy first: a handler may subscribe or unsubscribe while we iterate.
    local snapshot = {}
    for i = 1, #list do snapshot[i] = list[i] end
    for _, h in ipairs(snapshot) do
        ns.SafeCall(label, h.fn, h.owner, ...)
    end
end

frame:SetScript("OnEvent", function(_, event, ...)
    Dispatch(eventHandlers[event], event, event, ...)
end)

local function Remove(list, owner)
    if not list then return end
    for i = #list, 1, -1 do
        if list[i].owner == owner then table.remove(list, i) end
    end
end

-- Registers fn(owner, event, ...) for a WoW event. Returns false if the client can't deliver it.
function Events:On(event, owner, fn)
    assert(type(fn) == "function", "Events:On needs a handler function")
    if not eventHandlers[event] then
        if not ns.Compat.IsEventValid(event) then
            ns.Log:Warn("Event %s does not exist on this client; skipped.", event)
            return false
        end
        local ok, err = pcall(frame.RegisterEvent, frame, event)
        if not ok then
            ns.Log:Warn("Could not register %s: %s", event, tostring(err))
            return false
        end
        eventHandlers[event] = {}
    end
    table.insert(eventHandlers[event], { owner = owner, fn = fn })
    return true
end

function Events:Off(event, owner)
    local list = eventHandlers[event]
    Remove(list, owner)
    if list and #list == 0 then
        eventHandlers[event] = nil
        frame:UnregisterEvent(event)
    end
end

-- Registers fn(owner, ...) for an internal message.
function Events:Subscribe(message, owner, fn)
    assert(type(fn) == "function", "Events:Subscribe needs a handler function")
    messageHandlers[message] = messageHandlers[message] or {}
    table.insert(messageHandlers[message], { owner = owner, fn = fn })
end

function Events:Unsubscribe(message, owner)
    Remove(messageHandlers[message], owner)
end

function Events:Publish(message, ...)
    Dispatch(messageHandlers[message], message, ...)
end

-- Runs fn(owner) after `delay` seconds, with error isolation. Returns the cancellable timer.
function Events:After(delay, owner, fn, label)
    return C_Timer.NewTimer(delay, function()
        ns.SafeCall(label or "timer", fn, owner)
    end)
end

function Events:Every(interval, owner, fn, label)
    return C_Timer.NewTicker(interval, function()
        ns.SafeCall(label or "ticker", fn, owner)
    end)
end

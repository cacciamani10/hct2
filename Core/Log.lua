-- Core/Log.lua
-- Debug log and error capture.
--
-- Entries go to an in-memory ring buffer that is persisted in the HardcoreChallengeTrackerLog
-- SavedVariable. WoW writes SavedVariables to disk on /reload and logout, so a developer can read
-- what happened in-game from WTF\Account\<account>\SavedVariables\HardcoreChallengeTracker.lua
-- (`python tools/dev.py log` does exactly that).
--
-- ns.SafeCall wraps every event handler and timer callback: an error in one tracker is logged with
-- its stack and reported once in chat, instead of breaking the handlers that run after it.
local _, ns = ...

local Log = {
    verbose = false,  -- echo debug/info lines to chat (toggled with /hct debug)
    maxEntries = 4000,
    maxErrors = 50,
}
ns.Log = Log

local LEVELS = { DEBUG = 1, INFO = 2, WARN = 3, ERROR = 4 }
local LEVEL_COLORS = { DEBUG = "808080", INFO = "ffffff", WARN = "ffd100", ERROR = "ff4040" }

-- Until SavedVariables are available (ADDON_LOADED) entries collect here.
local store = { entries = {}, errors = {} }
local reportedErrors = {}

local function Timestamp()
    return date("%Y-%m-%d %H:%M:%S")
end

local function Format(fmt, ...)
    if select("#", ...) == 0 then return tostring(fmt) end
    local ok, msg = pcall(string.format, fmt, ...)
    if ok then return msg end
    -- A bad format string must never take the caller down with it.
    local parts = { tostring(fmt) }
    for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
    return table.concat(parts, " ")
end

local function Append(level, msg)
    local entries = store.entries
    entries[#entries + 1] = Timestamp() .. " [" .. level .. "] " .. msg
    local overflow = #entries - Log.maxEntries
    if overflow > 0 then
        -- Trim in one pass rather than calling table.remove(entries, 1) per line.
        local trimmed = {}
        for i = overflow + 1, #entries do trimmed[#trimmed + 1] = entries[i] end
        store.entries = trimmed
    end
    if Log.verbose or LEVELS[level] >= LEVELS.WARN then
        DEFAULT_CHAT_FRAME:AddMessage("|cffff7f3f[HCT]|r |cff" .. LEVEL_COLORS[level] .. msg .. "|r")
    end
end

-- Binds the log to its SavedVariable. Called from OnInitialize, when SavedVariables are loaded.
function Log:Attach()
    local saved = _G.HardcoreChallengeTrackerLog
    if type(saved) ~= "table" then saved = {} end
    saved.entries = type(saved.entries) == "table" and saved.entries or {}
    saved.errors = type(saved.errors) == "table" and saved.errors or {}
    for _, line in ipairs(store.entries) do saved.entries[#saved.entries + 1] = line end
    for _, err in ipairs(store.errors) do saved.errors[#saved.errors + 1] = err end
    saved.session = (tonumber(saved.session) or 0) + 1
    store = saved
    _G.HardcoreChallengeTrackerLog = saved
    Append("INFO", "---- session " .. saved.session .. " ----")
end

function Log:Debug(fmt, ...) Append("DEBUG", Format(fmt, ...)) end
function Log:Info(fmt, ...) Append("INFO", Format(fmt, ...)) end
function Log:Warn(fmt, ...) Append("WARN", Format(fmt, ...)) end
function Log:Error(fmt, ...) Append("ERROR", Format(fmt, ...)) end

-- Records a caught Lua error with its stack. Chat gets one line per distinct error per session.
function Log:Exception(label, err, stack)
    local msg = tostring(label) .. ": " .. tostring(err)
    local errors = store.errors
    local last = errors[#errors]
    if last and last.message == msg then
        last.count = (last.count or 1) + 1
        last.time = Timestamp()
    else
        errors[#errors + 1] = { time = Timestamp(), message = msg, stack = stack, count = 1 }
        while #errors > Log.maxErrors do table.remove(errors, 1) end
    end
    store.entries[#store.entries + 1] = Timestamp() .. " [ERROR] " .. msg
    if not reportedErrors[msg] then
        reportedErrors[msg] = true
        ns.Print("|cffff4040Error|r in %s (details: /hct log). %s", tostring(label), tostring(err))
    end
end

-- Last n lines of the log, oldest first.
function Log:Tail(n)
    local entries, out = store.entries, {}
    for i = math.max(1, #entries - n + 1), #entries do out[#out + 1] = entries[i] end
    return out
end

function Log:Clear()
    store.entries = {}
    store.errors = {}
    reportedErrors = {}
end

local Traceback = debugstack or function() return debug.traceback("", 3) end

-- Calls fn(...) and returns true plus its results, or false if it raised (the error is logged).
function ns.SafeCall(label, fn, ...)
    local n, args = select("#", ...), { ... }
    return xpcall(function() return fn(unpack(args, 1, n)) end, function(err)
        Log:Exception(label, err, Traceback(2))
        return err
    end)
end

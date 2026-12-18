-- Core/Util.lua
-- Small, dependency-free helpers shared by every module.
local _, ns = ...

local Util = {}
ns.Util = Util

local CHAT_PREFIX = "|cffff7f3f[HCT]|r "

-- Prints to the default chat frame with the addon prefix. Accepts printf-style arguments.
function ns.Print(fmt, ...)
    local msg = select("#", ...) > 0 and string.format(fmt, ...) or tostring(fmt)
    DEFAULT_CHAT_FRAME:AddMessage(CHAT_PREFIX .. msg)
end

---------------------------------------------------------------------------------------------------
-- Tables
---------------------------------------------------------------------------------------------------

function Util.Count(t)
    local n = 0
    for _ in pairs(t or {}) do n = n + 1 end
    return n
end

-- Sorted list of a table's keys (keys must be mutually comparable).
function Util.SortedKeys(t, cmp)
    local keys = {}
    for k in pairs(t or {}) do keys[#keys + 1] = k end
    table.sort(keys, cmp)
    return keys
end

---------------------------------------------------------------------------------------------------
-- Strings and colors
---------------------------------------------------------------------------------------------------

-- Turns a Blizzard format string such as "%s dies, you gain %d experience." into a Lua pattern with
-- captures, so chat text can be parsed with the client's own (localized) GlobalStrings.
function Util.FormatToPattern(fmt)
    if type(fmt) ~= "string" then return nil end
    -- Escape magic characters; "%s" becomes "%%s" and a positional "%1$s" becomes "%%1%$s".
    local pattern = fmt:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
    pattern = pattern:gsub("%%%%%d?%%?%$?s", "(.-)")   -- %s / %1$s -> lazy capture
    pattern = pattern:gsub("%%%%%d?%%?%$?d", "(%%d+)") -- %d / %1$d -> number
    return "^" .. pattern .. "$"
end

function Util.Hex(r, g, b)
    if r <= 1 and g <= 1 and b <= 1 then
        r, g, b = r * 255, g * 255, b * 255
    end
    return string.format("%02x%02x%02x", math.floor(r + 0.5), math.floor(g + 0.5), math.floor(b + 0.5))
end

function Util.Colorize(hex, text)
    return "|cff" .. hex .. tostring(text) .. "|r"
end

function Util.ClassColorHex(classFile)
    local colors = CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS
    local c = classFile and colors and colors[classFile]
    if c then return Util.Hex(c.r, c.g, c.b) end
    return "ffffff"
end

function Util.ClassColored(classFile, text)
    return Util.Colorize(Util.ClassColorHex(classFile), text)
end

function Util.FormatDate(timestamp)
    if type(timestamp) ~= "number" then return "?" end
    return date("%Y-%m-%d %H:%M", timestamp)
end

-- "Jan 17, 2025"
function Util.FormatDay(timestamp)
    if type(timestamp) ~= "number" then return "?" end
    return (date("%b %d, %Y", timestamp):gsub(" 0(%d),", " %1,"))
end

-- 18460 -> "18,460"; -1175 -> "-1,175"
function Util.FormatNumber(n)
    n = math.floor((tonumber(n) or 0) + 0.5)
    local sign, digits = n < 0 and "-" or "", tostring(math.abs(n))
    local grouped = digits:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    return sign .. grouped
end

-- How long ago, in a few characters: "just now", "5m ago", "3h ago", "2d ago".
function Util.TimeAgo(seconds)
    seconds = math.max(0, math.floor(tonumber(seconds) or 0))
    if seconds < 60 then return "just now" end
    if seconds < 3600 then return math.floor(seconds / 60) .. "m ago" end
    if seconds < 86400 then return math.floor(seconds / 3600) .. "h ago" end
    return math.floor(seconds / 86400) .. "d ago"
end

function Util.Plural(n, singular, plural)
    return n == 1 and singular or (plural or singular .. "s")
end

-- 1st, 2nd, 3rd, 4th, ... 11th, 12th, 13th, ... 21st
function Util.Ordinal(n)
    local tens, ones = n % 100, n % 10
    local suffix = (tens < 11 or tens > 13) and ({ "st", "nd", "rd" })[ones] or "th"
    return n .. suffix
end

---------------------------------------------------------------------------------------------------
-- Timing
---------------------------------------------------------------------------------------------------

-- Returns a function that runs fn once, `delay` seconds after the last call. Coalesces bursts of
-- events (SKILL_LINES_CHANGED fires several times per skill-up, for example).
function Util.Debounce(delay, fn)
    local timer
    return function(...)
        local args, n = { ... }, select("#", ...)
        if timer then timer:Cancel() end
        timer = C_Timer.NewTimer(delay, function()
            timer = nil
            fn(unpack(args, 1, n))
        end)
    end
end

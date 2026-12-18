-- tests/mock/world.lua
-- A simulated WoW client environment, enough to load Ace3 and this addon outside the game.
--
-- World holds what clients share: a clock, timers and the guild addon channel. World:NewClient()
-- builds an isolated global environment (its own _G) with mocked WoW APIs bound to that client's
-- state, so several "players" can run side by side in one Lua runtime and talk to each other.
--
-- Addon code that reads an unknown global, or writes one, is recorded in client.lint; the test
-- runner fails on either (see ALLOWED_* below for the intentional ones).
local World = {}
World.__index = World

local BASE_TIME = 1765000000 -- a fixed epoch so dates in tests are stable

-- Globals addon code may read even though the mock doesn't define them (optional APIs it probes).
local ALLOWED_MISSING_READS = {
    CUSTOM_CLASS_COLORS = true, GetNumSkillLines = true, GetSkillLineInfo = true,
    InterfaceOptionsFrame_OpenToCategory = true, debugstack = false,
    COMBATLOG_XPGAIN_FIRSTPERSON_RAID = true,
    COMBATLOG_XPGAIN_EXHAUSTION1 = true, COMBATLOG_XPGAIN_EXHAUSTION1_GROUP = true, COMBATLOG_XPGAIN_EXHAUSTION1_RAID = true,
    COMBATLOG_XPGAIN_EXHAUSTION2 = true, COMBATLOG_XPGAIN_EXHAUSTION2_GROUP = true, COMBATLOG_XPGAIN_EXHAUSTION2_RAID = true,
    COMBATLOG_XPGAIN_EXHAUSTION4 = true, COMBATLOG_XPGAIN_EXHAUSTION4_GROUP = true, COMBATLOG_XPGAIN_EXHAUSTION4_RAID = true,
    COMBATLOG_XPGAIN_EXHAUSTION5 = true, COMBATLOG_XPGAIN_EXHAUSTION5_GROUP = true, COMBATLOG_XPGAIN_EXHAUSTION5_RAID = true,
    WOW_PROJECT_CLASSIC = true, GetAddOnMetadata = true, WOW_PROJECT_CAMELOT = true,
    HardcoreChallengeTrackerLog = true, -- the SavedVariable, absent until the first save
}
-- Globals addon code is allowed to create.
local ALLOWED_WRITES = {
    HardcoreChallengeTrackerLog = true, HardcoreChallengeTrackerWindow = true,
}

function World.New()
    local self = setmetatable({}, World)
    self.epoch = BASE_TIME
    self.gameTime = 1000
    self.timers = {}
    self.clients = {}
    self.inflight = {}
    self.bnInflight = {}
    self.nextTimerId = 0
    return self
end

-- Makes two clients Battle.net friends (both ways).
function World:Befriend(a, b)
    a.state.bnetFriends[b.state.battleTag] = true
    b.state.bnetFriends[a.state.battleTag] = true
    a:Fire("BN_FRIEND_LIST_SIZE_CHANGED")
    b:Fire("BN_FRIEND_LIST_SIZE_CHANGED")
end

function World:ClientByTag(tag)
    for _, c in ipairs(self.clients) do
        if c.state.battleTag == tag then return c end
    end
end

function World:ClientByGameAccount(id)
    for _, c in ipairs(self.clients) do
        if c.state.gameAccountID == id then return c end
    end
end

function World:SendBattleNet(from, gameAccountID, prefix, text)
    self.bnInflight[#self.bnInflight + 1] = { from = from, to = gameAccountID, prefix = prefix, text = text }
end

function World:Now() return math.floor(self.epoch) end

---------------------------------------------------------------------------------------------------
-- Timers and time
---------------------------------------------------------------------------------------------------

function World:Schedule(delay, fn, client)
    self.nextTimerId = self.nextTimerId + 1
    local timer = { id = self.nextTimerId, due = self.gameTime + math.max(delay, 0), fn = fn, client = client }
    self.timers[#self.timers + 1] = timer
    return timer
end

-- Advances time in small steps, running due timers, OnUpdate scripts and network delivery.
function World:Advance(seconds, step)
    step = step or 0.1
    local target = self.gameTime + seconds
    repeat
        local dt = math.min(step, target - self.gameTime)
        self.gameTime = self.gameTime + dt
        self.epoch = self.epoch + dt
        self:RunTimers()
        self:Deliver()
        for _, client in ipairs(self.clients) do client:RunOnUpdate(dt) end
    until self.gameTime >= target - 1e-9
end

function World:RunTimers()
    local guard = 0
    while true do
        guard = guard + 1
        assert(guard < 10000, "timer storm")
        local due
        for i, t in ipairs(self.timers) do
            if not t.cancelled and t.due <= self.gameTime and (not due or t.due < self.timers[due].due) then due = i end
        end
        if not due then break end
        local t = table.remove(self.timers, due)
        if not t.client or t.client.online then t.fn() end
    end
    for i = #self.timers, 1, -1 do
        if self.timers[i].cancelled then table.remove(self.timers, i) end
    end
end

---------------------------------------------------------------------------------------------------
-- Guild addon channel
---------------------------------------------------------------------------------------------------

function World:Send(from, prefix, text, channel, target)
    self.inflight[#self.inflight + 1] = { from = from, prefix = prefix, text = text, channel = channel, target = target }
end

function World:Deliver()
    -- Battle.net game data, delivered in a shuffled order: the real service does not keep order.
    local bn = self.bnInflight
    self.bnInflight = {}
    for i = #bn, 2, -1 do
        local j = math.random(i)
        bn[i], bn[j] = bn[j], bn[i]
    end
    for _, m in ipairs(bn) do
        local to = self:ClientByGameAccount(m.to)
        if to and to.online and m.from.online and to.prefixes[m.prefix] and to.state.bnetFriends[m.from.state.battleTag] then
            to:Fire("BN_CHAT_MSG_ADDON", m.prefix, m.text, "WHISPER", m.from.state.gameAccountID)
        end
    end

    local queue = self.inflight
    self.inflight = {}
    for _, m in ipairs(queue) do
        for _, client in ipairs(self.clients) do
            local reaches = client.online and m.channel == "GUILD" and client.state.guild ~= nil
                and client.state.guild == m.from.state.guild
            if reaches and client.prefixes[m.prefix] then
                client:Fire("CHAT_MSG_ADDON", m.prefix, m.text, m.channel, m.from.state.fullName, client.state.fullName, 0, 0, "", 0)
            end
        end
    end
end

---------------------------------------------------------------------------------------------------
-- Frames and other UI objects
---------------------------------------------------------------------------------------------------

local function Noop() end

local NUMERIC_GETTERS = {
    GetWidth = 100, GetHeight = 20, GetTop = 500, GetBottom = 480, GetLeft = 100, GetRight = 200,
    GetScale = 1, GetEffectiveScale = 1, GetNumPoints = 1, GetFrameLevel = 1, GetAlpha = 1,
    GetStringWidth = 50, GetStringHeight = 12, GetLineHeight = 12, GetVerticalScroll = 0,
    GetVerticalScrollRange = 0, GetHorizontalScroll = 0, GetValue = 0, GetNumLetters = 0,
    GetMaxLetters = 255, GetCursorPosition = 0, GetID = 0, GetUnboundedStringWidth = 50,
}

local RegionMethods = {}

local function NewRegion(client, kind, name, parent)
    local region = setmetatable({
        __client = client, __kind = kind, __name = name, __parent = parent, __shown = true,
        __scripts = {}, __events = {}, __text = "",
    }, RegionMethods.meta)
    if client then client.frames[#client.frames + 1] = region end
    if name and client then
        client.env[name] = region
        client.namedFrames[name] = region
    end
    return region
end

-- Unknown CamelCase keys behave both as methods (calling returns nil) and as template children such
-- as frame.Text or tab.Left (a child region, created on first use). Lowercase keys are data fields
-- (AceGUI's frame.obj, frame.width, ...) and stay nil until set, as on real frames.
RegionMethods.meta = {
    __index = function(self, key)
        local method = RegionMethods[key]
        if method then return method end
        local number = NUMERIC_GETTERS[key]
        if number then return function() return number end end
        if type(key) ~= "string" or not key:match("^%u") then return nil end
        if key:match("^Create") then
            return function(owner, name) return NewRegion(owner.__client, key, name, owner) end
        end
        local child = NewRegion(rawget(self, "__client"), "Child", nil, self)
        rawset(self, key, child)
        return child
    end,
    __call = function() return nil end,
}

function RegionMethods:RegisterEvent(event)
    local client = self.__client
    if not client.validEvents[event] then error("Attempt to register unknown event \"" .. event .. "\"", 2) end
    self.__events[event] = true
end
function RegionMethods:UnregisterEvent(event) self.__events[event] = nil end
function RegionMethods:UnregisterAllEvents() self.__events = {} self.__allEvents = nil end
function RegionMethods:RegisterAllEvents() self.__allEvents = true end
function RegionMethods:IsEventRegistered(event) return self.__events[event] == true end
-- Anchors, checked like the game does: a region can't be anchored to itself or to a region that is
-- (through its own anchors) anchored to it. The game raises an error; so does the mock.
local function DependsOn(region, target, seen)
    if region == target then return true end
    if seen[region] then return false end
    seen[region] = true
    for _, relative in pairs(rawget(region, "__anchors") or {}) do
        if DependsOn(relative, target, seen) then return true end
    end
    return false
end

local POINTS = { TOPLEFT = true, TOP = true, TOPRIGHT = true, LEFT = true, CENTER = true, RIGHT = true,
    BOTTOMLEFT = true, BOTTOM = true, BOTTOMRIGHT = true, ALL = true }
local LAYERS = { BACKGROUND = true, BORDER = true, ARTWORK = true, OVERLAY = true, HIGHLIGHT = true }

local function Anchor(region, point, relative)
    if not POINTS[point] then error("Invalid anchor point " .. tostring(point), 3) end
    if type(relative) == "string" then relative = region.__client and region.__client.namedFrames[relative] end
    if type(relative) ~= "table" then relative = rawget(region, "__parent") end
    if not relative then return end
    if DependsOn(relative, region, {}) then
        error("Cannot anchor to a region dependent on it (" .. tostring(point) .. ")", 3)
    end
    local anchors = rawget(region, "__anchors") or {}
    anchors[point] = relative
    rawset(region, "__anchors", anchors)
end

function RegionMethods:SetPoint(point, relative) Anchor(self, point, relative) end
-- Draw layers and sublevels, as the game checks them.
local function CheckLayer(layer, sublevel)
    if layer ~= nil and not LAYERS[layer] then error("Invalid draw layer " .. tostring(layer), 3) end
    if sublevel ~= nil and (type(sublevel) ~= "number" or sublevel < -8 or sublevel > 7) then
        error("Invalid sublevel " .. tostring(sublevel), 3)
    end
end
function RegionMethods:CreateTexture(name, layer, _, sublevel)
    CheckLayer(layer, sublevel)
    return NewRegion(self.__client, "Texture", name, self)
end
function RegionMethods:CreateFontString(name, layer)
    CheckLayer(layer)
    return NewRegion(self.__client, "FontString", name, self)
end
function RegionMethods:SetJustifyH(justify)
    if justify ~= "LEFT" and justify ~= "CENTER" and justify ~= "RIGHT" then error("Invalid justify " .. tostring(justify), 2) end
end
function RegionMethods:SetAllPoints(relative)
    rawset(self, "__anchors", nil)
    Anchor(self, "ALL", relative)
end
function RegionMethods:ClearAllPoints() rawset(self, "__anchors", nil) end
function RegionMethods:SetScript(name, fn) self.__scripts[name] = fn end
function RegionMethods:GetScript(name) return self.__scripts[name] end
function RegionMethods:HookScript(name, fn)
    local old = self.__scripts[name]
    self.__scripts[name] = function(...) if old then old(...) end fn(...) end
end
function RegionMethods:HasScript() return true end
function RegionMethods:Show()
    local was = self.__shown
    self.__shown = true
    if not was and self.__scripts.OnShow then self.__scripts.OnShow(self) end
end
function RegionMethods:Hide()
    local was = self.__shown
    self.__shown = false
    if was and self.__scripts.OnHide then self.__scripts.OnHide(self) end
end
function RegionMethods:SetShown(shown) if shown then self:Show() else self:Hide() end end
function RegionMethods:IsShown() return self.__shown end
function RegionMethods:IsVisible() return self.__shown end
function RegionMethods:GetName() return self.__name end
function RegionMethods:GetParent() return self.__parent end
function RegionMethods:SetParent(parent) self.__parent = parent end
function RegionMethods:SetText(text) self.__text = text end
function RegionMethods:GetText() return self.__text end
function RegionMethods:GetFont() return "Fonts\\FRIZQT__.TTF", 12, "" end
function RegionMethods:GetCenter() return 150, 490 end
function RegionMethods:GetRect() return 100, 480, 100, 20 end
function RegionMethods:GetPoint() return "TOPLEFT", nil, "TOPLEFT", 0, 0 end
function RegionMethods:GetMinMaxValues() return 0, 100 end
function RegionMethods:GetTextInsets() return 0, 0, 0, 0 end
function RegionMethods:GetTexCoord() return 0, 0, 0, 1, 1, 0, 1, 1 end
function RegionMethods:GetObjectType() return self.__kind end
function RegionMethods:IsObjectType(t) return self.__kind == t end
function RegionMethods:GetFontString() return self.__fontString or NewRegion(self.__client, "FontString", nil, self) end
function RegionMethods:GetNormalTexture() return NewRegion(self.__client, "Texture", nil, self) end
function RegionMethods:GetHighlightTexture() return NewRegion(self.__client, "Texture", nil, self) end
function RegionMethods:GetPushedTexture() return NewRegion(self.__client, "Texture", nil, self) end
function RegionMethods:GetDisabledTexture() return NewRegion(self.__client, "Texture", nil, self) end
function RegionMethods:GetCheckedTexture() return NewRegion(self.__client, "Texture", nil, self) end
function RegionMethods:GetRegions() return end
function RegionMethods:GetChildren() return end
function RegionMethods:GetScrollChild() return self.__scrollChild end
function RegionMethods:SetScrollChild(child) self.__scrollChild = child end
function RegionMethods:IsMouseOver() return false end
function RegionMethods:IsEnabled() return true end
function RegionMethods:IsForbidden() return false end
function RegionMethods:HasFocus() return false end
function RegionMethods:GetFontObject() return NewRegion(self.__client, "Font") end
function RegionMethods:GetTextColor() return 1, 1, 1, 1 end
function RegionMethods:GetVertexColor() return 1, 1, 1, 1 end
function RegionMethods:GetBackdropColor() return 0, 0, 0, 1 end
function RegionMethods:GetBackdropBorderColor() return 1, 1, 1, 1 end
function RegionMethods:GetResizeBounds() return 0, 0, 1000, 1000 end
function RegionMethods:GetChecked() return self.__checked end
function RegionMethods:SetChecked(v) self.__checked = v end

---------------------------------------------------------------------------------------------------
-- Clients
---------------------------------------------------------------------------------------------------

local Client = {}
Client.__index = Client

local VALID_EVENTS = {
    "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_LOGOUT", "PLAYER_LEVEL_UP", "PLAYER_DEAD",
    "SKILL_LINES_CHANGED", "CHAT_MSG_SKILL", "TRADE_SKILL_SHOW", "ENCOUNTER_END", "BOSS_KILL",
    "CHAT_MSG_COMBAT_XP_GAIN", "CHAT_MSG_LOOT", "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED", "CHAT_MSG_ADDON",
    "CHAT_MSG_ADDON_LOGGED", "GUILD_ROSTER_UPDATE", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED",
    "SPELLS_CHANGED", "UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED", "GLOBAL_MOUSE_DOWN", "GLOBAL_MOUSE_UP",
    "BN_CONNECTED", "BN_DISCONNECTED", "CHAT_MSG_BN_WHISPER", "GROUP_ROSTER_UPDATE",
    "QUEST_TURNED_IN", "UPDATE_FACTION", "BAG_UPDATE_DELAYED", "PLAYER_EQUIPMENT_CHANGED", "TIME_PLAYED_MSG",
    "ENCOUNTER_START", "UNIT_SPELLCAST_SENT", "UNIT_SPELLCAST_SUCCEEDED", "PLAYER_TARGET_CHANGED",
    "PLAYER_MONEY", "MAIL_SHOW", "MAIL_CLOSED", "TRADE_SHOW", "TRADE_CLOSED",
    "PLAYER_INTERACTION_MANAGER_FRAME_SHOW", "PLAYER_INTERACTION_MANAGER_FRAME_HIDE",
    "BN_CHAT_MSG_ADDON", "BN_FRIEND_INFO_CHANGED", "BN_FRIEND_ACCOUNT_ONLINE", "BN_FRIEND_ACCOUNT_OFFLINE",
    "BN_FRIEND_LIST_SIZE_CHANGED", "MAP_EXPLORATION_UPDATED",
}

-- opts: name, surname, battleTag, guid, level, class, race, faction, guild, forever (default true)
function World:NewClient(opts)
    local client = setmetatable({ world = self, online = false, frames = {}, namedFrames = {}, prefixes = {},
        chat = {}, errors = {}, lint = {}, sent = {}, slash = {} }, Client)
    local forever = opts.forever ~= false
    if opts.state then -- a relog: same character, friends and world state
        client.state = opts.state
        client.validEvents = {}
        for _, e in ipairs(VALID_EVENTS) do client.validEvents[e] = true end
        if not forever then client.validEvents.COMBAT_LOG_EVENT_UNFILTERED = true end
        client.env = client:BuildEnv()
        self.clients[#self.clients + 1] = client
        return client
    end
    client.state = {
        name = opts.name or "Tester", surname = opts.surname or (forever and "Testerson" or nil),
        battleTag = opts.battleTag, guid = opts.guid or ("Player-6941-" .. string.format("%08X", #self.clients + 1)),
        level = opts.level or 1, class = opts.class or "WARRIOR", race = opts.race or "Human",
        faction = opts.faction or "Alliance", guild = opts.guild, dead = false,
        professions = opts.professions or {}, -- { { name = "Alchemy", rank = 1, max = 75, skillLine = 8167 } }
        group = opts.group, -- { size = 5, guildMates = 4 }
        instanceType = "none", zone = "Elwynn Forest", subzone = "Northshire Valley",
        forever = forever, realm = forever and "" or (opts.realm or "Doomhowl"), lockdown = false,
        falling = false, inCombat = false, health = 100, maxHealth = 100,
        target = nil,        -- { guid, name, level, classification, dead, tapDenied }
        bossLevel = 0,       -- UnitLevel("boss1"); 0 = no boss frame
        reputation = {},     -- [factionID] = standing (1-8)
        spells = {},         -- [spellID] = true
        bags = {},           -- { { id = itemID, name = "Item" }, ... }
        itemQuality = {},    -- [itemID] = quality
        played = { total = 360000, level = 3600 }, -- 100 hours; tests that want a speedrun lower it
        instanceMapID = nil,
        money = opts.money or 0, -- copper
        keyring = {},        -- { { id, name }, ... }
        bnetFriends = {},    -- [battleTag] = true (see World:Befriend)
        gameAccountID = 5000 + #self.clients + 1,
        completedQuests = {}, -- [questID] = true (the game's record)
        explored = {},       -- [uiMapID] = { "x,y", ... } map pieces revealed
        mapID = 1429,        -- C_Map.GetBestMapForUnit("player")
        questTitles = {},    -- [questID] = title the client knows
        mounted = false, onTaxi = false, speed = 0,
    }
    client.state.fullName = forever and (client.state.name .. " " .. client.state.surname) or client.state.name
    client.validEvents = {}
    for _, e in ipairs(VALID_EVENTS) do client.validEvents[e] = true end
    if not forever then client.validEvents.COMBAT_LOG_EVENT_UNFILTERED = true end
    client.env = client:BuildEnv()
    self.clients[#self.clients + 1] = client
    return client
end

function Client:Print(msg) self.chat[#self.chat + 1] = tostring(msg) end

-- Calls OnEvent of every frame registered for the event.
function Client:Fire(event, ...)
    for _, frame in ipairs(self.frames) do
        if (frame.__events[event] or frame.__allEvents) and frame.__scripts.OnEvent then
            frame.__scripts.OnEvent(frame, event, ...)
        end
    end
end

function Client:RunOnUpdate(dt)
    if not self.online then return end
    local snapshot = {}
    for i, f in ipairs(self.frames) do snapshot[i] = f end
    for _, frame in ipairs(snapshot) do
        local onUpdate = frame.__scripts.OnUpdate
        if onUpdate and frame.__shown then onUpdate(frame, dt) end
    end
end

-- Loads the addon's files (ordered list of { path, source }) into this client's environment.
function Client:LoadAddon(addonName, files)
    self.ns = {}
    for _, file in ipairs(files) do
        local chunk, err = loadstring(file.source, "@" .. file.path)
        if not chunk then error("syntax error: " .. tostring(err)) end
        setfenv(chunk, self.env)
        chunk(addonName, self.ns)
    end
    self.addonName = addonName
end

-- Fires the login sequence and runs the first seconds of the session.
local function TellFriends(self, event)
    for _, other in ipairs(self.world.clients) do
        if other ~= self and other.state.bnetFriends[self.state.battleTag] then other:Fire(event) end
    end
end

function Client:Login(seconds)
    self.online = true
    TellFriends(self, "BN_FRIEND_ACCOUNT_ONLINE")
    self:Fire("ADDON_LOADED", self.addonName)
    self.env.IsLoggedIn = function() return true end
    self:Fire("PLAYER_LOGIN")
    self:Fire("PLAYER_ENTERING_WORLD", true, false)
    self.world:Advance(seconds or 1)
end

function Client:Logout()
    self:Fire("PLAYER_LOGOUT")
    self.online = false
    TellFriends(self, "BN_FRIEND_ACCOUNT_OFFLINE")
end

function Client:Slash(command, input)
    local handler
    for key, fn in pairs(self.env.SlashCmdList) do
        local i = 1
        while self.env["SLASH_" .. key .. i] do
            if self.env["SLASH_" .. key .. i] == command then handler = fn end
            i = i + 1
        end
    end
    assert(handler, "no slash command " .. command)
    handler(input or "")
end

function Client:ChatContains(text)
    for _, line in ipairs(self.chat) do
        if line:find(text, 1, true) then return true end
    end
    return false
end

---------------------------------------------------------------------------------------------------
-- The mocked API
---------------------------------------------------------------------------------------------------

local LUA_GLOBALS = {
    "assert", "collectgarbage", "error", "getfenv", "getmetatable", "ipairs", "loadstring", "next", "pairs",
    "pcall", "rawequal", "rawget", "rawset", "select", "setfenv", "setmetatable", "tonumber", "tostring",
    "type", "unpack", "xpcall", "string", "table", "math", "coroutine", "debug", "bit",
}

function Client:BuildEnv()
    local client, world, state = self, self.world, self.state
    local env = {}
    client.env = env -- named frames created below register themselves here
    for _, name in ipairs(LUA_GLOBALS) do env[name] = _G[name] end
    env._G = env
    -- WoW extends the table and string libraries.
    local wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
    env.table = setmetatable({ wipe = wipe }, { __index = table })
    env.string = setmetatable({
        trim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end,
        join = function(sep, ...) return table.concat({ ... }, sep) end,
    }, { __index = string })
    -- WoW's xpcall passes extra arguments on to the function (stock Lua 5.1's does not).
    env.xpcall = function(f, handler, ...)
        local args, n = { ... }, select("#", ...)
        return xpcall(function() return f(unpack(args, 1, n)) end, handler)
    end

    -- WoW's Lua aliases
    env.strsplit = function(delimiters, str, limit)
        local out, pos = {}, 1
        local class = "[" .. delimiters:gsub("%p", "%%%0") .. "]"
        while true do
            if limit and #out == limit - 1 then out[#out + 1] = str:sub(pos) break end
            local s, e = str:find(class, pos)
            if not s then out[#out + 1] = str:sub(pos) break end
            out[#out + 1] = str:sub(pos, s - 1)
            pos = e + 1
        end
        return unpack(out)
    end
    env.strjoin = function(sep, ...) return table.concat({ ... }, sep) end
    env.strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
    env.strmatch, env.strfind, env.strsub, env.strlen = string.match, string.find, string.sub, string.len
    env.strlenutf8 = function(str) local _, n = str:gsub("[^\128-\191]", "") return n end
    env.strlower, env.strupper, env.strrep, env.strbyte, env.strchar = string.lower, string.upper, string.rep, string.byte, string.char
    env.format, env.gsub, env.gmatch = string.format, string.gsub, string.gmatch
    env.tinsert, env.tremove, env.tconcat, env.sort = table.insert, table.remove, table.concat, table.sort
    env.floor, env.ceil, env.abs, env.max, env.min, env.mod = math.floor, math.ceil, math.abs, math.max, math.min, math.fmod
    env.random = math.random
    env.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
    env.tContains = function(t, v) for _, x in pairs(t) do if x == v then return true end end return false end
    env.CopyTable = function(t)
        local function copy(v) if type(v) ~= "table" then return v end local c = {} for k, x in pairs(v) do c[k] = copy(x) end return c end
        return copy(t)
    end
    env.Mixin = function(obj, ...) for i = 1, select("#", ...) do for k, v in pairs((select(i, ...))) do obj[k] = v end end return obj end
    env.CreateFromMixins = function(...) return env.Mixin({}, ...) end
    env.time = function() return world:Now() end
    env.date = function(fmt, t) return os.date(fmt, t or world:Now()) end
    env.GetTime = function() return world.gameTime end
    env.GetServerTime = env.time
    env.debugprofilestop = function() return world.gameTime * 1000 end
    env.debugstack = function() return debug.traceback("", 2) end
    local errorHandler = function(err) client.errors[#client.errors + 1] = tostring(err) end
    env.geterrorhandler = function() return errorHandler end
    env.seterrorhandler = function(fn) errorHandler = fn end
    env.securecallfunction = function(fn, ...) return env.xpcall(fn, function(e) return errorHandler(e) end, ...) end
    env.securecall = function(fn, ...) if type(fn) == "string" then fn = env[fn] end return fn(...) end
    env.issecure = function() return false end
    env.hooksecurefunc = function(tbl, name, hook)
        if type(tbl) == "string" then tbl, name, hook = env, tbl, name end
        local old = tbl[name] or Noop
        tbl[name] = function(...) local r = { old(...) } hook(...) return unpack(r) end
    end
    env.issecretvalue = function(v) return type(v) == "table" and rawget(v, "__secret") == true end
    env.InCombatLockdown = function() return false end
    env.IsLoggedIn = function() return false end
    env.GetLocale = function() return "enUS" end
    env.GetCurrentRegion = function() return 1 end
    env.GetCurrentRegionName = function() return "US" end
    env.GetFramerate = function() return 60 end
    env.GetBuildInfo = function()
        if state.forever then return "1.60.1", "71427", "Dec 14 2026", 16001 end
        return "1.15.8", "60000", "Oct 1 2026", 11508
    end
    env.WOW_PROJECT_MAINLINE, env.WOW_PROJECT_CLASSIC = 1, 2
    if state.forever then
        env.WOW_PROJECT_CAMELOT = 18
        env.WOW_PROJECT_ID = 18
    else
        env.WOW_PROJECT_ID = 2
    end
    env.C_AddOns = { GetAddOnMetadata = function(_, field) return field == "Version" and "2.0.0-test" or nil end,
        IsAddOnLoaded = function() return false end }

    -- Identity
    local function UnitIs(unit) return unit == "player" end
    local function Target(unit) return unit == "target" and state.target or nil end
    env.UnitName = function(unit)
        if UnitIs(unit) then return state.name, state.surname end
        if Target(unit) then return state.target.name end
        local mate = state.group and state.group.members and state.group.members[unit]
        if mate then return mate end
        return nil
    end
    env.UnitNameUnmodified = env.UnitName
    env.UnitGUID = function(unit)
        if UnitIs(unit) then return state.guid end
        return Target(unit) and state.target.guid or nil
    end
    env.UnitLevel = function(unit)
        if UnitIs(unit) then return state.level end
        if Target(unit) then return state.target.level end
        if unit == "boss1" then return state.bossLevel end
        return 0
    end
    env.UnitExists = function(unit) return UnitIs(unit) or Target(unit) ~= nil end
    env.UnitIsDead = function(unit)
        if UnitIs(unit) then return state.dead end
        return Target(unit) and state.target.dead or false
    end
    env.UnitClassification = function(unit) return Target(unit) and state.target.classification or "normal" end
    env.UnitIsTapDenied = function(unit) return Target(unit) and state.target.tapDenied or false end
    env.UnitHealth = function(unit) return UnitIs(unit) and state.health or 0 end
    env.UnitHealthMax = function(unit) return UnitIs(unit) and state.maxHealth or 0 end
    env.UnitAffectingCombat = function(unit) return UnitIs(unit) and state.inCombat end
    env.IsFalling = function() return state.falling end
    env.IsMounted = function() return state.mounted end
    env.UnitOnTaxi = function(unit) return UnitIs(unit) and state.onTaxi end
    env.GetUnitSpeed = function(unit) return UnitIs(unit) and state.speed or 0 end
    env.GetMoney = function() return state.money end
    env.UnitClass = function(unit) return state.class:lower(), state.class, 1 end
    env.UnitRace = function(unit) return state.race, state.race, 1 end
    env.UnitSex = function() return state.sex or 2 end
    env.GetPlayerInfoByGUID = function() return nil end
    env.UnitFactionGroup = function(unit) return state.faction, state.faction end
    env.UnitIsDeadOrGhost = function(unit) return UnitIs(unit) and state.dead end
    env.UnitIsGhost = env.UnitIsDeadOrGhost
    env.UnitIsInMyGuild = function(unit)
        local g = state.group
        if not g then return false end
        local index = tonumber(unit:match("^party(%d)$"))
        return index ~= nil and index <= (g.guildMates or 0)
    end
    env.UNKNOWNOBJECT = "Unknown"
    env.Ambiguate = function(name, context)
        if context == "none" or context == "short" then return (name:gsub("%-.*$", "")) end
        return name
    end
    env.Constants = { CharacterNameSeparatorConsts = { CHARACTERNAME_SURNAME_SEPARATOR = " " } }
    env.GetRealmName = function() return state.realm end
    env.GetNormalizedRealmName = function() return state.realm end
    env.GetRealmID = function() return state.forever and 0 or 5000 end
    env.RegionalUniqueNamesEnabled = function() return state.forever end
    env.C_GameRules = { IsGameRuleActive = function() return false end }
    env.BNGetInfo = function()
        if state.battleTagDelay and state.battleTagDelay > 0 then
            state.battleTagDelay = state.battleTagDelay - 1
            return 1, nil
        end
        return 1, state.battleTag, 2, "", false, false, true
    end
    env.IsInGuild = function() return state.guild ~= nil end
    env.GetGuildInfo = function(unit) if unit == "player" and state.guild then return state.guild, "Member", 3 end end
    env.IsInGroup = function() return state.group ~= nil end
    env.IsInRaid = function() return false end
    env.GetNumGroupMembers = function() return state.group and state.group.size or 0 end
    env.IsInInstance = function() return state.instanceType ~= "none", state.instanceType end
    env.GetZoneText = function() return state.zone end
    env.GetSubZoneText = function() return state.subzone end

    -- Professions (retail-shaped API, like Forever)
    env.GetProfessions = function()
        local p = state.professions
        return p[1] and 1 or nil, p[2] and 2 or nil, nil, p[3] and 3 or nil, p[4] and 4 or nil
    end
    env.GetProfessionInfo = function(index)
        local p = state.professions[index]
        if p then return p.name, 136240, p.rank, p.max or 300, 0, 0, p.skillLine or 8100 + index, 0 end
    end
    env.C_SkillInfo = { GetNumSkillLines = function() return 0 end, GetSkillLineInfo = function() return nil end }

    -- Reputation (retail API), spells, items, played time, instances
    env.C_Reputation = {
        GetFactionDataByID = function(id)
            return { factionID = id, name = "Faction " .. id, reaction = state.reputation[id] or 4 }
        end,
        GetNumFactions = function() return 0 end,
        GetFactionDataByIndex = function() return nil end,
    }
    env.IsPlayerSpell = function(id) return state.spells[id] == true end
    env.IsSpellKnown = env.IsPlayerSpell
    env.NUM_BAG_SLOTS = 4
    env.KEYRING_CONTAINER = -2
    local function Bag(bag) return (bag == 0 and state.bags) or (bag == -2 and state.keyring) or {} end
    env.C_Container = {
        GetContainerNumSlots = function(bag) return #Bag(bag) end,
        GetContainerItemInfo = function(bag, slot)
            local item = Bag(bag)[slot]
            if not item then return nil end
            return { itemID = item.id, hyperlink = "|cffffffff|Hitem:" .. item.id .. "::::::::|h[" .. item.name .. "]|h|r" }
        end,
    }
    env.GetInventoryItemLink = function() return nil end
    env.GetInventoryItemID = function() return nil end
    env.C_Item = { GetItemQualityByID = function(id) return state.itemQuality[id] end }
    env.C_Map = {
        GetBestMapForUnit = function(unit) return UnitIs(unit) and state.mapID or nil end,
        GetMapInfo = function(id) return { mapID = id, name = "Map " .. id, parentMapID = 0, mapType = 3 } end,
    }
    env.C_MapExplorationInfo = {
        GetExploredMapTextures = function(uiMapID)
            local list = {}
            for _, piece in ipairs(state.explored[uiMapID] or {}) do
                local x, y = piece:match("^(%-?%d+),(%-?%d+)$")
                list[#list + 1] = { offsetX = tonumber(x), offsetY = tonumber(y), textureWidth = 256, textureHeight = 256, fileDataIDs = { 1 } }
            end
            return list
        end,
    }
    env.C_QuestLog = {
        IsQuestFlaggedCompleted = function(id) return state.completedQuests[id] == true end,
        GetTitleForQuestID = function(id) return state.questTitles[id] end,
    }
    env.RequestTimePlayed = function()
        world:Schedule(0.5, function() client:Fire("TIME_PLAYED_MSG", state.played.total, state.played.level) end, client)
    end
    env.GetInstanceInfo = function()
        return "Instance", state.instanceType, 1, "Normal", 5, 0, false, state.instanceMapID
    end

    -- Timers
    local function MakeTimer(delay, fn, iterations)
        local handle = { cancelled = false }
        local remaining = iterations
        local function Arm()
            handle.timer = world:Schedule(delay, function()
                if handle.cancelled then return end
                local ok, err = pcall(fn, handle)
                if not ok then errorHandler(err) end
                if remaining then remaining = remaining - 1 end
                if not handle.cancelled and remaining ~= 0 and handle.repeating then Arm() end
            end, client)
        end
        function handle:Cancel()
            self.cancelled = true
            if self.timer then self.timer.cancelled = true end
        end
        function handle:IsCancelled() return self.cancelled end
        return handle, Arm
    end
    env.C_Timer = {
        After = function(delay, fn) local _, arm = MakeTimer(delay, fn, 1) arm() end,
        NewTimer = function(delay, fn) local h, arm = MakeTimer(delay, fn, 1) arm() return h end,
        NewTicker = function(delay, fn, n) local h, arm = MakeTimer(delay, fn, n) h.repeating = true arm() return h end,
    }

    -- Chat and addon messages
    env.Enum = {
        SendAddonMessageResult = { Success = 0, InvalidPrefix = 1, InvalidMessage = 2, AddonMessageThrottle = 3,
            InvalidChatType = 4, NotInGroup = 5, TargetRequired = 6, InvalidChannel = 7, ChannelThrottle = 8,
            GeneralError = 9, NotInGuild = 10, AddonMessageLockdown = 11 },
        GameRule = { HardcoreRuleset = 1, RPRuleset = 2, PvPRuleset = 3 },
        PlayerInteractionType = { TradePartner = 1, MailInfo = 17, GuildBanker = 10, Merchant = 5 },
    }
    env.C_ChatInfo = {
        RegisterAddonMessagePrefix = function(prefix) client.prefixes[prefix] = true return true end,
        IsAddonMessagePrefixRegistered = function(prefix) return client.prefixes[prefix] == true end,
        SendAddonMessage = function(prefix, text, channel, target)
            assert(#text <= 255, "addon message over 255 bytes")
            if state.lockdown then return env.Enum.SendAddonMessageResult.AddonMessageLockdown end
            if channel == "GUILD" and not state.guild then return env.Enum.SendAddonMessageResult.NotInGuild end
            client.sent[#client.sent + 1] = { prefix = prefix, text = text, channel = channel }
            world:Send(client, prefix, text, channel, target)
            return env.Enum.SendAddonMessageResult.Success
        end,
        InChatMessagingLockdown = function() return state.lockdown end,
    }
    env.C_ChatInfo.SendAddonMessageLogged = env.C_ChatInfo.SendAddonMessage
    -- Battle.net friends (see World:Befriend), as the retail C_BattleNet API reports them.
    env.BNET_CLIENT_WOW = "WoW"
    local function FriendTags()
        local tags = {}
        for tag in pairs(state.bnetFriends) do tags[#tags + 1] = tag end
        table.sort(tags)
        return tags
    end
    local function GameInfo(other)
        return { gameAccountID = other.state.gameAccountID, isOnline = other.online, clientProgram = "WoW",
            wowProjectID = other.state.forever and 18 or 2, isInCurrentRegion = true,
            characterName = other.state.fullName, playerGuid = other.state.guid }
    end
    local function SendGameData(gameAccountID, prefix, text)
        assert(#text <= 4078, "Battle.net game data over 4078 bytes")
        world:SendBattleNet(client, gameAccountID, prefix, text)
    end
    env.BNGetNumFriends = function()
        local total, online = 0, 0
        for _, tag in ipairs(FriendTags()) do
            total = total + 1
            local other = world:ClientByTag(tag)
            if other and other.online then online = online + 1 end
        end
        return total, online
    end
    env.C_BattleNet = {
        GetFriendAccountInfo = function(i)
            local tag = FriendTags()[i]
            if not tag then return nil end
            local other = world:ClientByTag(tag)
            return { bnetAccountID = i, battleTag = tag, accountName = tag:match("^[^#]+"), isFriend = true,
                gameAccountInfo = other and GameInfo(other) or { isOnline = false } }
        end,
        GetFriendNumGameAccounts = function(i)
            local tag = FriendTags()[i]
            return tag and world:ClientByTag(tag) and 1 or 0
        end,
        GetFriendGameAccountInfo = function(i)
            local other = world:ClientByTag(FriendTags()[i] or "")
            return other and GameInfo(other) or nil
        end,
        GetGameAccountInfoByID = function(id)
            local other = world:ClientByGameAccount(id)
            return other and GameInfo(other) or nil
        end,
        SendGameData = SendGameData,
    }
    env.BNSendGameData = SendGameData
    env.C_EventUtils = { IsEventValid = function(event) return client.validEvents[event] == true end }
    env.C_CVar = { SetCVar = function(name, value) client.cvars = client.cvars or {} client.cvars[name] = value end }
    env.DEFAULT_CHAT_FRAME = { AddMessage = function(_, msg) client:Print(msg) end }
    env.ChatFrame1 = env.DEFAULT_CHAT_FRAME
    env.SELECTED_CHAT_FRAME = env.DEFAULT_CHAT_FRAME
    env.print = function(...) local t = {} for i = 1, select("#", ...) do t[i] = tostring((select(i, ...))) end client:Print(table.concat(t, " ")) end
    env.SlashCmdList = {}
    env.hash_SlashCmdList = {}
    env.StaticPopupDialogs = {}
    env.StaticPopup_Show = function(which) client.popup = which end
    env.UISpecialFrames = {}
    env.YES, env.NO, env.OKAY, env.CANCEL, env.CLOSE = "Yes", "No", "Okay", "Cancel", "Close"
    env.ChatEdit_InsertLink = function() return false end
    env.ChatEdit_GetActiveWindow = function() return nil end
    env.GetCursorPosition = function() return 0, 0 end
    env.PlaySound = Noop
    env.PanelTemplates_TabResize, env.PanelTemplates_SelectTab = Noop, Noop
    env.PanelTemplates_DeselectTab, env.PanelTemplates_SetDisabledTabState = Noop, Noop
    env.IsShiftKeyDown, env.IsControlKeyDown, env.IsAltKeyDown = Noop, Noop, Noop
    env.GetCursorInfo, env.ClearCursor = Noop, Noop
    env.SOUNDKIT = setmetatable({}, { __index = function() return 0 end })
    env.GameTooltip = NewRegion(client, "GameTooltip")
    env.Settings = {
        RegisterCanvasLayoutCategory = function(frame, name) return { ID = name, GetID = function(c) return c.ID end } end,
        RegisterCanvasLayoutSubcategory = function(cat, frame, name) return { ID = name, GetID = function(c) return c.ID end } end,
        RegisterAddOnCategory = Noop,
        GetCategory = function(id) return { ID = id, GetID = function(c) return c.ID end } end,
        OpenToCategory = function(id) client.openedSettings = id end,
    }
    env.RAID_CLASS_COLORS = setmetatable({}, { __index = function() return { r = 1, g = 1, b = 1, colorStr = "ffffffff" } end })
    env.CLASS_ICON_TCOORDS = { WARRIOR = { 0, 0.25, 0, 0.25 }, MAGE = { 0.25, 0.5, 0, 0.25 } }
    env.CreateColor = function(r, g, b, a) return { r = r, g = g, b = b, a = a } end
    env.BackdropTemplateMixin = {}

    -- GlobalStrings used by the addon
    env.LOOT_ITEM_SELF = "You receive loot: %s."
    env.LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %sx%d."
    env.COMBATLOG_XPGAIN_FIRSTPERSON = "%s dies, you gain %d experience."
    env.COMBATLOG_XPGAIN_FIRSTPERSON_GROUP = "%s dies, you gain %d experience. (+%d group bonus)"
    env.LOOT_ITEM_CREATED_SELF = "You create: %s."
    env.LOOT_ITEM_CREATED_SELF_MULTIPLE = "You create: %sx%d."
    env.LOOT_ROLL_ROLLED_NEED = "Need Roll - %d for %s by %s"
    env.LOOT_ROLL_ROLLED_NEED_ROLE_BONUS = "Need Roll - %d for %s by %s + Role Bonus"
    env.LOOT_ROLL_YOU_WON = "You won: %s"
    env.LOOT_ROLL_WON = "%s won: %s"
    env.YOU = "You"

    -- Frames
    env.CreateFrame = function(kind, name, parent) return NewRegion(client, kind, name, parent) end
    env.UIParent = NewRegion(client, "Frame", "UIParent")
    env.WorldFrame = NewRegion(client, "Frame", "WorldFrame")
    for _, font in ipairs({ "GameFontNormal", "GameFontNormalSmall", "GameFontNormalLarge", "GameFontHighlight",
        "GameFontHighlightSmall", "GameFontHighlightLarge", "GameFontDisable", "GameFontDisableSmall",
        "ChatFontNormal", "GameFontNormalHuge", "GameFontHighlightMedium", "GameFontRedSmall", "GameFontWhite",
        "GameFontDisableLarge", "GameFontHighlightSmallLeft", "GameTooltipText" }) do
        env[font] = NewRegion(client, "Font", font)
    end

    -- Lint: report unknown global reads and any global writes made by addon (non-library) code.
    local function Caller(level)
        local info = debug.getinfo(level, "Sl")
        return info and info.source or "?", info and info.currentline or 0
    end
    local function IsAddonCode(source)
        return source:sub(1, 1) == "@" and not source:find("Libs[/\\]") and not source:find("tests[/\\]")
    end
    setmetatable(env, {
        __index = function(_, key)
            -- Children that XML templates create as globals, e.g. "<frameName>Middle".
            if type(key) == "string" then
                for name, frame in pairs(client.namedFrames) do
                    if #key > #name and key:sub(1, #name) == name and key:sub(#name + 1):match("^%u") then
                        local child = NewRegion(client, "Child", key, frame)
                        return child
                    end
                end
            end
            local source, line = Caller(3)
            if IsAddonCode(source) and not ALLOWED_MISSING_READS[key] then
                client.lint[#client.lint + 1] = string.format("read of undefined global %s at %s:%d", tostring(key), source:sub(2), line)
            end
            return nil
        end,
        __newindex = function(t, key, value)
            local source, line = Caller(3)
            if IsAddonCode(source) and not ALLOWED_WRITES[key] and not tostring(key):match("^SLASH_") then
                client.lint[#client.lint + 1] = string.format("write of global %s at %s:%d", tostring(key), source:sub(2), line)
            end
            rawset(t, key, value)
        end,
    })
    return env
end

-- A value issecretvalue() reports as secret, for testing the restricted-value paths.
World.SECRET = setmetatable({ __secret = true }, {
    __eq = function() error("attempt to compare a secret value") end,
    __concat = function() error("attempt to concatenate a secret value") end,
})

return World

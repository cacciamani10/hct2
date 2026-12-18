-- tests/run.lua
-- Minimal test runner. Run through `python tools/dev.py test`, which passes in:
--   ADDON_NAME, ADDON_FILES (ordered { path, source } from the .toc), SPEC_FILES ({ path, source }),
--   MOCK_SOURCE (tests/mock/world.lua), FILTER (optional substring of test names).
-- After every test it checks each simulated client for Lua errors, errors the addon caught and
-- logged, and lint findings (unknown global reads / global writes), and fails the test on any.
math.randomseed(SEED or 1)

local World = assert(loadstring(MOCK_SOURCE, "@tests/mock/world.lua"))()

-- Compile each addon file once; Client:LoadAddon sets its environment per client.
local compiled = {}
for i, file in ipairs(ADDON_FILES) do
    local chunk, err = loadstring(file.source, "@" .. file.path)
    if not chunk then error("syntax error: " .. tostring(err), 0) end
    compiled[i] = { path = file.path, chunk = chunk }
end

local T = { results = {}, clients = {} }

-- Creates a client, loads the addon into it and (unless opts.login == false) logs it in.
function T.Client(world, opts)
    local client = world:NewClient(opts)
    client.ns = {}
    for _, file in ipairs(compiled) do
        setfenv(file.chunk, client.env)
        file.chunk(ADDON_NAME, client.ns)
    end
    client.addonName = ADDON_NAME
    T.clients[#T.clients + 1] = client
    if opts.login ~= false then client:Login(opts.loginSeconds or 1) end
    return client
end

T.World = World

-- A contest hosted by `host` that each { client, team } in `members` joins through the lobby (no
-- team when every player is on their own). Members must be able to reach the host: a shared guild
-- or Battle.net friendship. opts: name, cap, faction, side (the host's team), format, teams (names).
function T.Contest(world, host, members, opts)
    opts = opts or {}
    local ok, err = host.ns.Lobby:Create({ name = opts.name or "Test Contest", cap = opts.cap or 10,
        faction = opts.faction, team = opts.side or 1, format = opts.format, teams = opts.teams })
    assert(ok, err)
    world:Advance(1)
    for _, member in ipairs(members or {}) do
        ok, err = member[1].ns.Lobby:RequestJoin(host.ns.Store:Contest(), member[2])
        assert(ok, err)
        T.WaitFor(world, function() return member[1].ns.Player:IsMember() end, 30, member[1].state.name .. " did not get a seat")
    end
    world:Advance(opts.settle or 2)
    return host.ns.Store:Contest()
end

-- Logs a player out and back in the way the game does: a fresh client that reads the saved
-- variables the old session wrote. Returns the new client.
function T.Relog(world, old, offlineSeconds)
    if old.online then old:Logout() end
    world:Advance(offlineSeconds or 1)
    for i, c in ipairs(world.clients) do
        if c == old then table.remove(world.clients, i) break end
    end
    local client = world:NewClient({ state = old.state, forever = old.state.forever })
    for _, name in ipairs({ "HardcoreChallengeTrackerDB", "HardcoreChallengeTrackerLog" }) do
        rawset(client.env, name, rawget(old.env, name))
    end
    client.ns = {}
    for _, file in ipairs(compiled) do
        setfenv(file.chunk, client.env)
        file.chunk(ADDON_NAME, client.ns)
    end
    client.addonName = ADDON_NAME
    T.clients[#T.clients + 1] = client
    client:Login(1)
    return client
end

-- Advances time until condition() holds, failing after `timeout` seconds.
function T.WaitFor(world, condition, timeout, message)
    local waited = 0
    while not condition() do
        assert(waited < timeout, message or "condition not met in time")
        world:Advance(0.5)
        waited = waited + 0.5
    end
    return waited
end

-- A one-player contest, for tests of a single character's tracking.
function T.Solo(world, client, opts)
    return T.Contest(world, client, nil, opts)
end

local function Fail(msg, level)
    error(msg, (level or 1) + 1)
end

function T.eq(actual, expected, label)
    if actual ~= expected then
        Fail(string.format("%sexpected %s, got %s", label and (label .. ": ") or "", tostring(expected), tostring(actual)), 2)
    end
end
function T.truthy(value, label) if not value then Fail((label or "value") .. " should be truthy", 2) end end
function T.falsy(value, label) if value then Fail((label or "value") .. " should be falsy, got " .. tostring(value), 2) end end
function T.chat(client, text)
    if not client:ChatContains(text) then
        Fail(string.format("chat should contain %q; got:\n    %s", text, table.concat(client.chat, "\n    ")), 2)
    end
end
function T.noChat(client, text)
    if client:ChatContains(text) then Fail(string.format("chat should not contain %q", text), 2) end
end

local specs = {}
function T.describe(name, tests)
    specs[#specs + 1] = { name = name, tests = tests }
end

-- Expect a caught (logged) addon error in this test instead of failing on it.
function T.allowLoggedErrors() T.allowErrors = true end

local function Audit()
    local problems = {}
    for _, client in ipairs(T.clients) do
        local who = type(client.state.name) == "string" and client.state.name or client.state.guid
        for _, e in ipairs(client.errors) do problems[#problems + 1] = who .. ": Lua error: " .. e end
        for _, l in ipairs(client.lint) do problems[#problems + 1] = who .. ": lint: " .. l end
        local log = rawget(client.env, "HardcoreChallengeTrackerLog")
        if log and not T.allowErrors then
            for _, e in ipairs(log.errors or {}) do
                problems[#problems + 1] = who .. ": logged error: " .. e.message .. "\n" .. tostring(e.stack)
            end
        end
    end
    return problems
end

for _, file in ipairs(SPEC_FILES) do
    local chunk = assert(loadstring(file.source, "@" .. file.path))
    setfenv(chunk, setmetatable({ T = T }, { __index = _G }))
    chunk()
end

local passed, failed, failures = 0, 0, {}
for _, spec in ipairs(specs) do
    for _, test in ipairs(spec.tests) do
        local name = spec.name .. " > " .. test[1]
        if not FILTER or FILTER == "" or name:lower():find(FILTER:lower(), 1, true) then
            T.clients, T.allowErrors = {}, false
            local ok, err = xpcall(test[2], function(e) return debug.traceback(tostring(e), 2) end)
            if ok then
                local problems = Audit()
                if #problems > 0 then ok, err = false, table.concat(problems, "\n") end
            end
            if ok then
                passed = passed + 1
            else
                failed = failed + 1
                failures[#failures + 1] = { name = name, err = err }
            end
        end
    end
end

return { passed = passed, failed = failed, failures = failures }

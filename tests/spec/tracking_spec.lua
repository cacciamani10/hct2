-- One player: game events turn into progress, achievements and points.
local LINEN = "You receive loot: |cffffffff|Hitem:2589::::::::10:::::::|h[Linen Cloth]|h|rx%d."
local WOOL = "You receive loot: |cffffffff|Hitem:2592::::::::10:::::::|h[Wool Cloth]|h|rx%d."

local function Player(opts)
    local world = T.World.New()
    opts = opts or {}
    opts.name = opts.name or "Pat"
    opts.battleTag = opts.battleTag or "PeterPiper#1450"
    opts.guild = opts.guild or "WELL MET"
    local client = T.Client(world, opts)
    world:Advance(1)
    if opts.contest ~= false then T.Solo(world, client, { faction = opts.contestFaction }) end
    world:Advance(2)
    local char = client.ns.Store:GetCharacter(client.state.guid)
    return client, world, client.ns, char
end

T.describe("tracking", {
    { "level ups update the record and complete level checkpoints", function()
        local client, world, ns, char = Player({ level = 9 })
        client.state.level = 10
        client:Fire("PLAYER_LEVEL_UP", 10)
        world:Advance(1)
        T.eq(char.level, 10)
        T.truthy(char.completions[1], "Level 10 Reached")
        T.chat(client, "Achievement earned: |cffffd100Level 10 Reached")
        T.eq(ns.Scoring.Standings().characters[char.guid].total, 10 + 5)
    end },

    { "levels gained while the addon was off are caught on login", function()
        local client, world, ns, char = Player({ level = 23 })
        T.eq(char.level, 23)
        T.truthy(char.completions[1] and char.completions[2], "levels 10 and 20")
        T.falsy(char.completions[3], "not level 30")
    end },

    { "death is recorded once and halves points", function()
        local client, world, ns, char = Player({ level = 20 })
        client.state.dead = true
        client:Fire("PLAYER_DEAD")
        client:Fire("PLAYER_DEAD")
        world:Advance(1)
        T.eq(char.isDead, true)
        T.eq(char.diedLevel, 20)
        local s = ns.Scoring.Standings().characters[char.guid]
        T.eq(s.total, math.floor(20 / 2) + math.floor(15 / 2))
        local deaths = 0
        for _, line in ipairs(client.chat) do if line:find("You have died", 1, true) then deaths = deaths + 1 end end
        T.eq(deaths, 1, "one death message")
    end },

    { "a ghost logging in is marked dead", function()
        local client, world, ns, char = Player({ level = 12 })
        local world2 = T.World.New()
        local ghost = T.Client(world2, { name = "Gus", battleTag = "Gad#1528", guild = "WELL MET", level = 12, login = false })
        ghost.state.dead = true
        ghost:Login(2)
        T.Solo(world2, ghost)
        T.eq(ghost.ns.Store:GetCharacter(ghost.state.guid).isDead, true)
    end },

    { "profession ranks complete mastery achievements, including Tailoring", function()
        local client, world, ns, char = Player()
        client.state.professions = { { name = "Tailoring", rank = 150 }, { name = "Alchemy", rank = 74 } }
        client:Fire("SKILL_LINES_CHANGED")
        client:Fire("SKILL_LINES_CHANGED")
        world:Advance(2)
        T.truthy(char.completions[23], "Apprentice Tailor")
        T.truthy(char.completions[24], "Journeyman Tailor")
        T.falsy(char.completions[25], "Expert Tailor")
        T.falsy(char.completions[7], "Alchemy 74 < 75")
        client.state.professions[2].rank = 75
        client:Fire("CHAT_MSG_SKILL", "Your skill in Alchemy has increased to 75.")
        world:Advance(2)
        T.truthy(char.completions[7], "Apprentice Alchemist")
    end },

    { "dungeon clears from ENCOUNTER_END, with duplicate reports counted once", function()
        local client, world, ns, char = Player({ level = 18 })
        client.state.instanceType = "party"
        client:Fire("ENCOUNTER_END", 2746, "Edwin VanCleef", 1, 5, 1)
        client:Fire("BOSS_KILL", 2746, "Edwin VanCleef")
        client:Fire("CHAT_MSG_COMBAT_XP_GAIN", "Edwin VanCleef dies, you gain 450 experience.")
        world:Advance(2)
        T.truthy(char.completions[53], "The Deadmines")
        T.eq(char.counters.dungeonClears, 1)
        T.eq(char.counters.kills, 1, "the kill still counts for Headhunter")
        T.eq(char.counters.guildDungeonClears, nil, "not a guild group")
    end },

    { "failed encounters do not count", function()
        local client, world, ns, char = Player()
        client.state.instanceType = "party"
        client:Fire("ENCOUNTER_END", 2746, "Edwin VanCleef", 1, 5, 0)
        world:Advance(1)
        T.falsy(char.completions[53])
    end },

    { "experience messages are a fallback, only inside dungeons", function()
        local client, world, ns, char = Player()
        client:Fire("CHAT_MSG_COMBAT_XP_GAIN", "Archaedas dies, you gain 2000 experience.")
        world:Advance(1)
        T.falsy(char.completions[64], "outside a dungeon")
        client.state.instanceType = "party"
        client:Fire("CHAT_MSG_COMBAT_XP_GAIN", "Archaedas dies, you gain 2000 experience. (+200 group bonus)")
        world:Advance(1)
        T.truthy(char.completions[64], "Uldaman, from the corrected boss name")
    end },

    { "a full guild group earns the teamwork bounty", function()
        local client, world, ns, char = Player()
        client.state.instanceType = "party"
        client.state.group = { size = 5, guildMates = 4 }
        client:Fire("ENCOUNTER_END", 1, "Mutanus the Devourer", 1, 5, 1)
        world:Advance(1)
        T.eq(char.counters.guildDungeonClears, 1)
        T.chat(client, "Bounty earned: |cff00bfffTeam-work makes the dream-work")
    end },

    { "cloth counts only at a suitable level, and pays every 100", function()
        local client, world, ns, char = Player({ level = 10 })
        client:Fire("CHAT_MSG_LOOT", WOOL:format(20))
        T.eq(char.counters.cloth, nil, "wool at level 10")
        client:Fire("CHAT_MSG_LOOT", LINEN:format(60))
        client:Fire("CHAT_MSG_LOOT", LINEN:format(45))
        T.eq(char.counters.cloth, 105)
        T.chat(client, "Bounty earned: |cff00bfffCloth Collector")
        client:Fire("CHAT_MSG_LOOT", T.World.SECRET)
        client:Fire("CHAT_MSG_LOOT", "Bob receives loot: [Linen Cloth].")
        T.eq(char.counters.cloth, 105)
    end },

    { "zones are recorded locally", function()
        local client, world, ns, char = Player()
        client.state.zone, client.state.subzone = "Westfall", "Sentinel Hill"
        client:Fire("ZONE_CHANGED_NEW_AREA")
        T.truthy(ns.Store:Progress(char.guid).zones.Westfall["Sentinel Hill"])
    end },

    { "characters of the wrong faction are not tracked", function()
        local client, world, ns = Player({ faction = "Horde", battleTag = "Gad#1528", contestFaction = "Alliance" })
        T.eq(ns.Player.eligible, false)
        T.eq(ns.Player:IsMember(), true, "still in the contest")
        T.eq(ns.Store:GetCharacter(client.state.guid), nil)
        T.chat(client, "is for Alliance characters (this one is Horde)")
        local _, _, either = Player({ faction = "Horde", battleTag = "Laobod#1570" })
        T.truthy(either.Store:GetCharacter(either.Player.guid), "either faction counts by default")
    end },

    { "identity waits for Battle.net", function()
        local world = T.World.New()
        local client = T.Client(world, { name = "Late", battleTag = "Laobod#1570", guild = "WELL MET", login = false })
        client.state.battleTagDelay = 3
        client:Login(1)
        T.eq(client.ns.Player.ready, false)
        world:Advance(10)
        T.eq(client.ns.Player.ready, true)
        T.Solo(world, client)
        T.truthy(client.ns.Store:GetCharacter(client.state.guid))
    end },

    { "events the client lacks are skipped, not fatal", function()
        local client, world, ns = Player()
        T.eq(ns.Events:On("COMBAT_LOG_EVENT_UNFILTERED", {}, function() end), false)
        T.chat(client, "does not exist on this client")
    end },

    { "an error in one handler is contained and logged", function()
        T.allowLoggedErrors()
        local client, world, ns, char = Player({ level = 9 })
        ns.Events:On("PLAYER_LEVEL_UP", {}, function() error("boom") end)
        client.state.level = 10
        client:Fire("PLAYER_LEVEL_UP", 10)
        world:Advance(1)
        T.eq(char.level, 10, "other handlers still ran")
        T.chat(client, "boom")
        T.eq(#client.env.HardcoreChallengeTrackerLog.errors, 1)
    end },
})

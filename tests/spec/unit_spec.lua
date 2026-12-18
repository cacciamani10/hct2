-- Pure logic: parsing, scoring, merging, validation.
local function Setup()
    local world = T.World.New()
    local client = T.Client(world, { name = "Unit", battleTag = "Unit#1000", guild = "WELL MET" })
    T.Solo(world, client)
    return client.ns, client, world
end

T.describe("unit", {
    { "FormatToPattern handles %s, %d and positional arguments", function()
        local ns = Setup()
        local p = ns.Util.FormatToPattern("%s dies, you gain %d experience.")
        T.eq(("Hogger dies, you gain 120 experience."):match(p), "Hogger")
        T.falsy(("Hogger dies, you gain 120 experience. (+10 group bonus)"):match(p), "anchored at end")
        local positional = ns.Util.FormatToPattern("%2$s gives %1$d gold.")
        local a, b = ("Bob gives 5 gold."):match(positional)
        T.eq(a, "Bob")
        T.eq(b, "5")
    end },

    { "ChatParse reads kills and loot, and ignores secret text", function()
        local ns = Setup()
        T.eq(ns.ChatParse.KilledMob("Edwin VanCleef dies, you gain 450 experience."), "Edwin VanCleef")
        T.eq(ns.ChatParse.KilledMob("Edwin VanCleef dies, you gain 450 experience. (+45 group bonus)"), "Edwin VanCleef")
        local id, qty = ns.ChatParse.SelfLoot("You receive loot: |cffffffff|Hitem:2589::::::::10:::::::|h[Linen Cloth]|h|rx3.")
        T.eq(id, 2589)
        T.eq(qty, 3)
        id, qty = ns.ChatParse.SelfLoot("You receive loot: |cffffffff|Hitem:2592::::::::10:::::::|h[Wool Cloth]|h|r.")
        T.eq(id, 2592)
        T.eq(qty, 1)
        T.eq(ns.ChatParse.SelfLoot(T.World.SECRET), nil, "secret text")
        T.eq(ns.ChatParse.KilledMob(T.World.SECRET), nil, "secret text")
    end },

    { "numbers, days and times ago read well", function()
        local ns = Setup()
        T.eq(ns.Util.FormatNumber(0), "0")
        T.eq(ns.Util.FormatNumber(999), "999")
        T.eq(ns.Util.FormatNumber(18460), "18,460")
        T.eq(ns.Util.FormatNumber(1234567), "1,234,567")
        T.eq(ns.Util.FormatNumber(-1175), "-1,175")
        T.eq(ns.Util.TimeAgo(5), "just now")
        T.eq(ns.Util.TimeAgo(125), "2m ago")
        T.eq(ns.Util.TimeAgo(3 * 3600 + 5), "3h ago")
        T.eq(ns.Util.TimeAgo(2 * 86400 + 1), "2d ago")
        T.eq(ns.Util.TimeAgo(-30), "just now", "a clock slightly ahead")
        T.eq(ns.Util.FormatDay(os.time({ year = 2025, month = 1, day = 7, hour = 12 })), "Jan 7, 2025")
    end },

    { "recent activity: newest first, feats only for their winner, deaths with what they cost", function()
        local ns, _, world = Setup()
        world:Advance(30) -- so the own character joined before the events below
        local now = world:Now()
        local function Alt(guid, name, fields)
            local record = { guid = guid, owner = "Unit#1000", name = name, class = "MAGE", level = 30, rev = 1,
                createdAt = now - 1000, completions = {}, counters = {} }
            for k, v in pairs(fields) do record[k] = v end
            ns.Store:ApplyCharacter(record)
        end
        Alt("Player-1-X", "Ash", { isDead = true, diedAt = now - 10, diedLevel = 30,
            completions = { [1] = now - 300, [500] = now - 200 } })
        Alt("Player-1-Y", "Birch", { completions = { [500] = now - 100 } })
        ns.Scoring.Invalidate()

        local events = ns.Activity.Recent(20)
        T.eq(events[1].kind, "death", "the newest event")
        T.eq(events[1].guid, "Player-1-X")
        T.eq(events[1].points, ns.Scoring.Standings().characters["Player-1-X"].lost, "what the death cost")
        local feats, checkpoint = {}, nil
        for _, e in ipairs(events) do
            if e.def and e.def.id == 500 then feats[#feats + 1] = e.guid end
            if e.def and e.def.id == 1 and e.guid == "Player-1-X" then checkpoint = e end
        end
        T.eq(#feats, 1, "a feat is listed once")
        T.eq(feats[1], "Player-1-X", "for the first to complete it")
        T.truthy(checkpoint and checkpoint.points == ns.Definitions.byId[1].points, "the level checkpoint, with its points")
        for i = 2, #events do
            T.truthy(events[i - 1].time >= events[i].time, "newest first")
        end
        T.eq(#ns.Activity.Recent(2), 2, "limited")
        local text = ns.Dashboard.DescribeEvent(events[1])
        T.truthy(text:find("died at level 30", 1, true), text)
    end },

    { "level points follow the brackets", function()
        local ns = Setup()
        T.eq(ns.Scoring.LevelPoints(1), 1)
        T.eq(ns.Scoring.LevelPoints(20), 20)
        T.eq(ns.Scoring.LevelPoints(30), 50)
        T.eq(ns.Scoring.LevelPoints(40), 80)
        T.eq(ns.Scoring.LevelPoints(41), 85)
        T.eq(ns.Scoring.LevelPoints(60), 180)
        T.eq(ns.Scoring.LevelPoints(70), 180, "capped at 60")
    end },

    { "character score: penalty per category, feats only for the first", function()
        local ns = Setup()
        local a = { guid = "Player-1-A", level = 21, isDead = true, completions = { [1] = 100, [2] = 100, [500] = 50 },
            counters = { cloth = 250 } }
        local b = { guid = "Player-1-B", level = 5, completions = { [500] = 40 }, counters = {} }
        local winners = ns.Scoring.FeatWinners({ [a.guid] = a, [b.guid] = b })
        T.eq(winners[500], b.guid, "earliest feat completion wins")
        local s = ns.Scoring.Character(a, winners)
        T.eq(s.raw.level, 23)
        T.eq(s.level, 11)
        T.eq(s.raw.achievements, 15)
        T.eq(s.achievements, 7, "15 halved, rounded down")
        T.eq(s.raw.bounties, 2, "250 cloth = 2 bounties")
        T.eq(s.bounties, 1)
        T.eq(s.feats, 0, "feat claimed by b")
        T.eq(s.total, 19)
        T.eq(s.lost, 21)
        T.eq(ns.Scoring.Character(b, winners).feats, 10)
    end },

    { "merge never revives the dead or lowers a level", function()
        local ns = Setup()
        local mine = { guid = "Player-1-A", name = "Al", level = 30, isDead = true, diedAt = 5, rev = 10,
            completions = { [1] = 100 }, counters = { kills = 50 } }
        local stale = { guid = "Player-1-A", name = "Al", level = 12, isDead = false, rev = 4,
            completions = { [7] = 90 }, counters = { kills = 10, cloth = 5 } }
        local changed, events = ns.Store.MergeCharacter(mine, stale)
        T.truthy(changed, "new completion and counter merged")
        T.eq(mine.isDead, true)
        T.eq(mine.level, 30)
        T.eq(mine.rev, 10)
        T.eq(mine.completions[7], 90, "completions union")
        T.eq(mine.counters.kills, 50, "counters keep max")
        T.eq(mine.counters.cloth, 5)
        T.eq(#events, 1)
        T.eq(events[1].kind, "completion")
        -- The same record again changes nothing.
        T.falsy((ns.Store.MergeCharacter(mine, stale)), "idempotent")
    end },

    { "merge takes renames from the newer revision only", function()
        local ns = Setup()
        local rec = { guid = "Player-1-A", name = "Old", level = 5, rev = 3, completions = {}, counters = {} }
        ns.Store.MergeCharacter(rec, { guid = "Player-1-A", name = "Older", level = 5, rev = 2 })
        T.eq(rec.name, "Old")
        ns.Store.MergeCharacter(rec, { guid = "Player-1-A", name = "New", level = 5, rev = 4 })
        T.eq(rec.name, "New")
        T.eq(rec.rev, 4)
    end },

    { "protocol sanitizers reject malformed data", function()
        local ns = Setup()
        T.eq(ns.Protocol.SanitizeCharacter({ guid = "nope", owner = "A#1" }), nil, "bad guid")
        T.eq(ns.Protocol.SanitizeCharacter({ guid = "Player-1-0A", owner = "nobattletag" }), nil, "bad owner")
        T.eq(ns.Protocol.SanitizeCharacter("string"), nil)
        local clean = ns.Protocol.SanitizeCharacter({ guid = "Player-1-0A", owner = "A#1", level = "999", isDead = "yes",
            completions = { [1] = 5, [99999] = 5, x = 1 }, counters = { cloth = 3, bogus = 1 }, extra = { 1, 2 } })
        T.eq(clean.level, 1, "non-numeric level")
        T.eq(clean.isDead, false)
        T.eq(clean.completions[1], 5)
        T.eq(clean.completions[99999], nil, "unknown definition")
        T.eq(clean.counters.cloth, 3)
        T.eq(clean.counters.bogus, nil)
        T.eq(clean.extra, nil)
        T.eq(ns.Protocol.Decode("garbage"), nil)
    end },

    { "contest records are rebuilt from what their format allows", function()
        local ns = Setup()
        local function Contest(fields)
            local rec = { id = "X#1-1", host = "X#1", state = "lobby" }
            for k, v in pairs(fields) do rec[k] = v end
            return ns.Protocol.SanitizeContest(rec)
        end
        local old = Contest({ teams = { { name = "A" }, { name = "B" } }, members = { ["X#1"] = { team = 2 } } })
        T.eq(old.format, "teams", "no format: a two-team contest from before formats")
        T.eq(#old.teams, 2)
        T.eq(old.members["X#1"].team, 2)

        local many = Contest({ teams = { { name = "1" }, { name = "2" }, { name = "3" }, { name = "4" }, { name = "5" } },
            members = { ["X#1"] = { team = 5 }, ["Y#2"] = { team = 4 } } })
        T.eq(#many.teams, 4, "at most four teams")
        T.eq(many.members["X#1"], nil, "there is no fifth team")
        T.eq(many.members["Y#2"].team, 4)
        T.eq(#Contest({ teams = { { name = "Lonely" } } }).teams, 2, "at least two teams")
        T.eq(#Contest({ teams = "junk" }).teams, 2)

        local sides = Contest({ format = "factions", faction = "Horde", teams = { { name = "Hackers", faction = "Undead" } },
            members = { ["X#1"] = { team = 2 } } })
        T.eq(#sides.teams, 2)
        T.eq(sides.teams[1].name, "Alliance")
        T.eq(sides.teams[1].faction, "Alliance")
        T.eq(sides.teams[2].faction, "Horde")
        T.eq(sides.faction, nil, "each side has its own faction")

        local solo = Contest({ format = "solo", cap = 3, teams = { { name = "A" } },
            members = { ["X#1"] = { team = 1 }, ["Y#2"] = {}, ["Z#3"] = "junk" } })
        T.eq(#solo.teams, 0)
        T.eq(solo.members["X#1"].team, nil, "no teams when every player is on their own")
        T.truthy(solo.members["Y#2"])
        T.eq(solo.members["Z#3"], nil)
        T.eq(Contest({ format = "chaos" }).format, "teams", "unknown format")
    end },

    { "ordinals", function()
        local ns = Setup()
        local got = {}
        for _, n in ipairs({ 1, 2, 3, 4, 10, 11, 12, 13, 21, 22, 23, 101, 111 }) do got[#got + 1] = ns.Util.Ordinal(n) end
        T.eq(table.concat(got, " "), "1st 2nd 3rd 4th 10th 11th 12th 13th 21st 22nd 23rd 101st 111th")
    end },

    { "full names on Forever include the surname in either API shape", function()
        local ns, client = Setup()
        T.eq(ns.Compat.UnitFullName("player"), "Unit Testerson")
        client.state.name, client.state.surname = "Unit Testerson", nil
        T.eq(ns.Compat.UnitFullName("player"), "Unit Testerson", "combined first return")
        client.state.name = T.World.SECRET
        T.eq(ns.Compat.UnitFullName("player"), nil, "secret")
    end },

    { "professions are read from the retail API by name", function()
        local ns, client = Setup()
        client.state.professions = { { name = "Tailoring", rank = 80, skillLine = 8175 }, { name = "First Aid", rank = 151 },
            { name = "Bogus", rank = 300 } }
        local ranks = ns.Compat.GetProfessionRanks()
        T.eq(ranks.Tailoring, 80)
        T.eq(ranks["First Aid"], 151)
        T.eq(ranks.Bogus, nil)
    end },

    { "definitions are consistent", function()
        local ns = Setup()
        local Defs = ns.Definitions
        local count = 0
        for _, def in ipairs(Defs.list) do
            count = count + 1
            T.truthy(def.name and def.description and def.points, "fields of " .. def.id)
            if def.kind == "achievement" then T.truthy(def.id < 500, "achievement range") end
            if def.kind == "feat" then T.truthy(def.id >= 500 and def.id < 800, "feat range") end
            if def.kind == "bounty" then T.truthy(def.id >= 800 and def.id < 900, "bounty range") end
            local c = def.criteria
            if c and c.type == "dungeon" then T.truthy(Defs.dungeonByKey[c.dungeon], "dungeon " .. c.dungeon) end
            if c and c.type == "counter" then T.truthy(Defs.counters[c.counter], "counter " .. c.counter) end
            if c and c.type == "profession" then
                T.truthy(ns.Compat.GetProfessionRanks and c.profession, "profession")
            end
        end
        local raidBosses = 0
        for _, raid in ipairs(Defs.raids) do raidBosses = raidBosses + #raid.bosses end
        T.eq(raidBosses, 59)
        T.eq(count, 6 + 48 + 25 + raidBosses + 8 + 8 + 22 + 11) -- ... attunements, milestones, feats, bounties
    end },
})

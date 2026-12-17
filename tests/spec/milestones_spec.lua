-- Raid bosses, named rares, gold earned and mounts.
local function Player(opts)
    local world = T.World.New()
    opts = opts or {}
    opts.name = opts.name or "Pat"
    opts.battleTag = opts.battleTag or "PeterPiper#1450"
    opts.guild = opts.guild or "WELL MET"
    local client = T.Client(world, opts)
    world:Advance(1)
    if opts.contest ~= false then T.Solo(world, client, { faction = opts.contestFaction }) end
    world:Advance(3)
    return client, world, client.ns, client.ns.Store:GetCharacter(client.state.guid)
end

local GOLD = 10000 -- copper

T.describe("raids, rares, gold and mounts", {
    { "raid bosses by encounter name or ID, end bosses worth more, counted once", function()
        local client, world, ns, char = Player({ level = 60 })
        client.state.instanceType = "raid"
        client:Fire("ENCOUNTER_END", 663, "Lucifron", 9, 40, 1)
        client:Fire("BOSS_KILL", 663, "Lucifron")
        client:Fire("ENCOUNTER_END", 99999, "Ragnaros", 9, 40, 1) -- unknown ID, known name
        client:Fire("ENCOUNTER_END", 1084, "Some Localized Name", 9, 40, 1) -- known ID: Onyxia
        client:Fire("ENCOUNTER_END", 664, "Magmadar", 9, 40, 0) -- wipe
        world:Advance(1)
        T.truthy(char.completions[100], "Lucifron")
        T.truthy(char.completions[109], "Ragnaros")
        T.truthy(char.completions[110], "Onyxia")
        T.falsy(char.completions[101], "a wipe does not count")
        T.eq(ns.Store:Progress(char.guid).raidKills[100], 1, "ENCOUNTER_END and BOSS_KILL count once")
        T.eq(ns.Definitions.byId[100].points, 3)
        T.eq(ns.Definitions.byId[109].points, 8)
        T.chat(client, "Achievement earned: |cffffd100Ragnaros")
        T.falsy(char.counters.dungeonClears, "raid bosses are not dungeon clears")
    end },

    { "named rares count once each, only when tagged", function()
        local client, world, ns, char = Player({ level = 30 })
        local function Kill(guid, name, classification, tapDenied)
            client.state.target = { guid = guid, name = name, level = 31, classification = classification, dead = false, tapDenied = tapDenied }
            world:Advance(0.3)
            client.state.target.dead = true
            world:Advance(0.3)
        end
        Kill("Creature-0-6941-0-12-5832-0000AAAA", "Gnarl", "rare")
        Kill("Creature-0-6941-0-12-5832-0000BBBB", "Gnarl", "rare") -- same rare, respawned
        Kill("Creature-0-6941-0-12-1910-0000CCCC", "Muad", "rareelite")
        Kill("Creature-0-6941-0-12-2000-0000DDDD", "Stolen", "rare", true)
        Kill("Creature-0-6941-0-12-3000-0000EEEE", "Boar", "normal")
        T.eq(char.counters.rares, 2)
        T.chat(client, "Bounty earned: |cff00bfffRare Hunter")
        T.eq(ns.Scoring.Standings().characters[char.guid].bounties, 4)
    end },

    { "gold earned counts, gold received by mail or trade does not", function()
        local client, world, ns, char = Player({ level = 30, money = 5 * GOLD })
        T.eq(char.counters.moneyEarned, 5 * GOLD, "money held when tracking started")
        client.state.money = 12 * GOLD
        client:Fire("PLAYER_MONEY")
        T.truthy(char.completions[80], "10 gold earned")

        client:Fire("MAIL_SHOW")
        client.state.money = 500 * GOLD
        client:Fire("PLAYER_MONEY")
        client:Fire("MAIL_CLOSED")
        world:Advance(1)
        client.state.money = 600 * GOLD -- still within the grace period after closing
        client:Fire("PLAYER_MONEY")
        world:Advance(3)
        client:Fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 1) -- trade
        client.state.money = 700 * GOLD
        client:Fire("PLAYER_MONEY")
        client:Fire("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 1)
        world:Advance(3)
        T.eq(char.counters.moneyEarned, 12 * GOLD, "transfers ignored")
        T.falsy(char.completions[81], "50 gold not reached by earning")

        client.state.money = 600 * GOLD -- spending never lowers earnings
        client:Fire("PLAYER_MONEY")
        client.state.money = 640 * GOLD
        client:Fire("PLAYER_MONEY")
        world:Advance(1)
        T.eq(char.counters.moneyEarned, 52 * GOLD)
        T.truthy(char.completions[81], "50 gold earned")
    end },

    { "first mount, and an epic mount by speed; taxis do not count", function()
        local client, world, ns, char = Player({ level = 40 })
        client.state.mounted, client.state.onTaxi, client.state.speed = true, true, 20
        world:Advance(1)
        T.falsy(char.completions[86], "flight path")
        client.state.onTaxi, client.state.speed = false, 11.2
        world:Advance(1)
        T.truthy(char.completions[86], "First Mount")
        T.falsy(char.completions[87], "60% mount")
        client.state.speed = 14
        world:Advance(1)
        T.truthy(char.completions[87], "Epic Mount")
    end },

    { "attunements: quest turn-in, keys on the keyring, items, and earlier completions", function()
        local client, world, ns, char = Player({ level = 58 })
        client.state.questTitles[7848] = "Attunement to the Core"
        client:Fire("QUEST_TURNED_IN", 7848, 0, 0)
        client.state.keyring = { { id = 12344, name = "Seal of Ascension" } }
        client.state.bags = { { id = 16309, name = "Drakefire Amulet" } }
        client:Fire("BAG_UPDATE_DELAYED")
        world:Advance(3)
        T.truthy(char.completions[200], "Molten Core")
        T.truthy(char.completions[203], "UBRS key on the keyring")
        T.truthy(char.completions[201], "Onyxia")
        T.chat(client, "Achievement earned: |cffffd100Attuned: Molten Core")

        local world2 = T.World.New() -- finished before installing the addon
        local veteran = T.Client(world2, { name = "Vet", battleTag = "Gad#1528", guild = "WELL MET", level = 60, login = false })
        veteran.state.completedQuests[7761] = true
        veteran:Login(3)
        T.Solo(world2, veteran)
        world2:Advance(3)
        T.truthy(veteran.ns.Store:GetCharacter(veteran.state.guid).completions[202], "Blackwing Lair from the quest record")
    end },

    { "a quest with an attunement's ID but another title does not count; the right title always does", function()
        local client, world, ns, char = Player({ level = 60 })
        client.state.questTitles[7848] = "Some Other Quest"
        client:Fire("QUEST_TURNED_IN", 7848, 0, 0)
        world:Advance(1)
        T.falsy(char.completions[200], "wrong title")
        client.state.questTitles[55555] = "The Dread Citadel - Naxxramas"
        client:Fire("QUEST_TURNED_IN", 55555, 0, 0)
        world:Advance(1)
        T.truthy(char.completions[207], "matched by title")
    end },

    { "fully explored zones: earlier exploration counts, partial zones don't, four make Mr. Worldwide", function()
        local world = T.World.New()
        local client = T.Client(world, { name = "Pat", battleTag = "PeterPiper#1450", level = 30, login = false })
        local ns = client.ns
        local function AllPieces(uiMapID)
            local list = {}
            for piece in ns.MapData.zones[uiMapID].pieces:gmatch("[^;]+") do list[#list + 1] = piece end
            return list
        end
        local elwynn, westfall, duskwood, redridge = 1429, 1436, 1431, 1433
        client.state.explored[elwynn] = AllPieces(elwynn)      -- explored before installing the addon
        client.state.explored[westfall] = AllPieces(westfall)
        local partial = AllPieces(duskwood)
        table.remove(partial)
        client.state.explored[duskwood] = partial              -- one piece missing
        client:Login(1)
        T.Solo(world, client)
        world:Advance(5)
        local char = ns.Store:GetCharacter(client.state.guid)
        T.eq(char.counters.zonesExplored, 2)
        T.chat(client, "Zone fully explored: |cffffd100Elwynn Forest")
        local revealed, total = ns.ExplorationTracker.Progress(duskwood)
        T.eq(revealed, total - 1)

        client.state.explored[duskwood] = AllPieces(duskwood)
        client.state.explored[redridge] = AllPieces(redridge)
        client:Fire("MAP_EXPLORATION_UPDATED")
        world:Advance(5)
        T.eq(char.counters.zonesExplored, 4)
        T.truthy(char.completions[507], "Mr. Worldwide")
    end },

    { "map data covers the explorable zones", function()
        local world = T.World.New()
        local client = T.Client(world, { name = "Pat", battleTag = "PeterPiper#1450" })
        local zones = client.ns.MapData.zones
        local count = 0
        for id, zone in pairs(zones) do
            count = count + 1
            T.truthy(zone.name and zone.pieces:match("^%-?%d+,%-?%d+"), "zone " .. id)
        end
        T.truthy(count >= 40, "zones: " .. count)
        T.truthy(zones[1429] and zones[1429].name == "Elwynn Forest")
        T.eq(zones[1453], nil, "cities have no pieces to explore")
    end },

    { "back-loaded levels: a level 60 outscores many fresh alts", function()
        local client, world, ns = Player()
        local function Total(level)
            local points = ns.Scoring.LevelPoints(level)
            for _, def in ipairs(ns.Definitions.ForCategory("level")) do
                if def.criteria.level <= level then points = points + def.points end
            end
            return points
        end
        T.eq(Total(10), 15)
        T.eq(Total(60), 380)
        T.truthy(Total(60) > 20 * Total(10), "a 60 beats twenty level-10 alts")
        T.eq(ns.Definitions.byId[75].points, 5, "Stratholme")
        T.eq(ns.Definitions.byId[51].points, 1, "Ragefire Chasm")
    end },
})

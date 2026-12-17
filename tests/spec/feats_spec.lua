-- Feats and the bounties added for WoW Forever's APIs.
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

local function Link(id, name, color)
    return string.format("|cff%s|Hitem:%d::::::::|h[%s]|h|r", color or "ffffff", id, name)
end

T.describe("feats and bounties", {
    { "rare loot counts toward Treasure Hunter, by quality or link color", function()
        local client, world, ns, char = Player({ level = 30 })
        client.state.itemQuality[9999] = 3
        client:Fire("CHAT_MSG_LOOT", "You receive loot: " .. Link(9999, "Blue Thing") .. ".")
        client:Fire("CHAT_MSG_LOOT", "You receive loot: " .. Link(8888, "Purple Thing", "a335ee") .. ".")
        client:Fire("CHAT_MSG_LOOT", "You receive loot: " .. Link(7777, "Green Thing", "1eff00") .. ".")
        T.eq(char.counters.rareLoot, 2)
    end },

    { "unique quests count once, and six zones before 20 make Zone Hopper", function()
        local client, world, ns, char = Player({ level = 12 })
        local zones = { "Elwynn Forest", "Westfall", "Redridge Mountains", "Loch Modan", "Dun Morogh", "Darkshore" }
        for i, zone in ipairs(zones) do
            client.state.zone = zone
            client:Fire("QUEST_TURNED_IN", 100 + i, 100, 0)
            client:Fire("QUEST_TURNED_IN", 100 + i, 100, 0)
        end
        world:Advance(1)
        T.eq(char.counters.quests, 6, "duplicates ignored")
        T.truthy(char.completions[512], "Zone Hopper")
        for i = 1, 19 do client:Fire("QUEST_TURNED_IN", 200 + i, 100, 0) end
        T.eq(char.counters.quests, 25)
        T.chat(client, "Bounty earned: |cff00bfffDedicated Quester")
    end },

    { "Zone Hopper needs the quests before level 20", function()
        local client, world, ns, char = Player({ level = 20 })
        for i = 1, 6 do
            client.state.zone = "Zone " .. i
            client:Fire("QUEST_TURNED_IN", i, 100, 0)
        end
        world:Advance(1)
        T.falsy(char.completions[512])
    end },

    { "reputation: Exalted factions and Honored with the home factions", function()
        local client, world, ns, char = Player({ level = 40 })
        local rep = client.state.reputation
        rep[72], rep[47], rep[69] = 6, 7, 8
        rep[609] = 8
        client:Fire("UPDATE_FACTION")
        world:Advance(3)
        T.eq(char.counters.exaltedFactions, 2)
        T.falsy(char.completions[508], "Gnomeregan Exiles still neutral")
        rep[54] = 6
        client:Fire("UPDATE_FACTION")
        world:Advance(3)
        T.truthy(char.completions[508], "Honored Hero")
        T.eq(ns.Scoring.Standings().characters[char.guid].bounties, 10, "2 exalted x 5 points")
    end },

    { "item feats need the right class and level", function()
        local client, world, ns, char = Player({ class = "WARRIOR", level = 30 })
        client.state.bags = { { id = 6975, name = "Whirlwind Axe" } }
        client:Fire("BAG_UPDATE_DELAYED")
        world:Advance(3)
        T.truthy(char.completions[503], "Spin to Win")

        local late = Player({ class = "WARRIOR", level = 33, battleTag = "Gad#1528" })
        late.state.bags = { { id = 6975, name = "Whirlwind Axe" } }
        late:Fire("BAG_UPDATE_DELAYED")
        late.world:Advance(3)
        T.falsy(late.ns.Store:GetCharacter(late.state.guid).completions[503], "too high")

        local paladin = Player({ class = "PALADIN", level = 24, battleTag = "Laobod#1570" })
        paladin.state.bags = { { id = 123456, name = "Verigan's Fist" } } -- matched by name too
        paladin:Fire("BAG_UPDATE_DELAYED")
        paladin.world:Advance(3)
        T.truthy(paladin.ns.Store:GetCharacter(paladin.state.guid).completions[506], "Champion of the Light")
    end },

    { "spell feats: Aquatic Form and priest racials", function()
        local druid, world, ns, char = Player({ class = "DRUID", level = 16 })
        druid.state.spells[1066] = true
        druid:Fire("SPELLS_CHANGED")
        world:Advance(2)
        T.truthy(char.completions[510], "Ocean Man")
        local priest = Player({ class = "PRIEST", level = 10, battleTag = "Gad#1528" })
        priest.state.spells[13908] = true
        priest:Fire("SPELLS_CHANGED")
        priest.world:Advance(2)
        T.truthy(priest.ns.Store:GetCharacter(priest.state.guid).completions[514], "Clerical Work")
    end },

    { "crafting a rare item", function()
        local client, world, ns, char = Player({ level = 25 })
        client:Fire("CHAT_MSG_LOOT", "You create: " .. Link(5555, "Common Shirt") .. ".")
        world:Advance(1)
        T.falsy(char.completions[511])
        client:Fire("CHAT_MSG_LOOT", "You create: " .. Link(5556, "Fine Blade", "0070dd") .. ".")
        world:Advance(1)
        T.truthy(char.completions[511], "Blue Ribbon Artisan")
        T.chat(client, "first in the contest")
    end },

    { "Speedrunner reads /played at level 20", function()
        local fast, world, ns, char = Player({ level = 19 })
        fast.state.played = { total = 14 * 3600, level = 0 }
        fast.state.level = 20
        fast:Fire("PLAYER_LEVEL_UP", 20)
        world:Advance(5)
        T.truthy(char.completions[501], "under 15 hours")

        local slow = Player({ level = 19, battleTag = "Gad#1528" })
        slow.state.played = { total = 16 * 3600, level = 0 }
        slow.state.level = 20
        slow:Fire("PLAYER_LEVEL_UP", 20)
        slow.world:Advance(5)
        T.falsy(slow.ns.Store:GetCharacter(slow.state.guid).completions[501], "over 15 hours")
    end },

    { "entering an enemy capital", function()
        local client, world, ns, char = Player({ level = 25 })
        client.state.zone, client.state.subzone = "Stormwind City", "Trade District"
        client:Fire("ZONE_CHANGED_NEW_AREA")
        T.falsy(char.completions[502], "own capital")
        client.state.zone, client.state.subzone = "Orgrimmar", "Valley of Strength"
        client:Fire("ZONE_CHANGED_NEW_AREA")
        world:Advance(1)
        T.truthy(char.completions[502], "Dangerous Diplomacy")
    end },

    { "Warpten: final boss within 30 minutes of entering", function()
        local client, world, ns, char = Player({ level = 20 })
        client.state.instanceType, client.state.instanceMapID = "party", 36
        client:Fire("ZONE_CHANGED_NEW_AREA")
        world:Advance(20 * 60, 5)
        client:Fire("ENCOUNTER_END", 1, "Edwin VanCleef", 1, 5, 1)
        world:Advance(1)
        T.truthy(char.completions[509], "Warpten")

        local slow = Player({ level = 20, battleTag = "Gad#1528" })
        slow.state.instanceType, slow.state.instanceMapID = "party", 36
        slow:Fire("ZONE_CHANGED_NEW_AREA")
        slow.world:Advance(40 * 60, 5)
        slow:Fire("ENCOUNTER_END", 1, "Edwin VanCleef", 1, 5, 1)
        slow.world:Advance(1)
        T.falsy(slow.ns.Store:GetCharacter(slow.state.guid).completions[509], "too slow")
    end },

    { "Dungeoneer of Legend: solo, within 5 levels of the boss", function()
        local client, world, ns, char = Player({ level = 22 })
        client.state.instanceType, client.state.bossLevel = "party", 18
        client:Fire("ENCOUNTER_START", 1, "Mutanus the Devourer", 1, 5)
        client:Fire("ENCOUNTER_END", 1, "Mutanus the Devourer", 1, 5, 1)
        world:Advance(1)
        T.truthy(char.completions[505])

        local over = Player({ level = 24, battleTag = "Gad#1528" })
        over.state.instanceType, over.state.bossLevel = "party", 18
        over:Fire("ENCOUNTER_START", 1, "Mutanus the Devourer", 1, 5)
        over:Fire("ENCOUNTER_END", 1, "Mutanus the Devourer", 1, 5, 1)
        over.world:Advance(1)
        T.falsy(over.ns.Store:GetCharacter(over.state.guid).completions[505], "6 levels above")
    end },

    { "Lone Wolf: ten yellow elites killed solo", function()
        local client, world, ns, char = Player({ level = 30 })
        for i = 1, 10 do
            client.state.target = { guid = "Creature-0-1-" .. i, name = "Elite Ogre", level = 31, classification = "elite", dead = true }
            client:Fire("CHAT_MSG_COMBAT_XP_GAIN", "Elite Ogre dies, you gain 500 experience.")
        end
        client.state.target = { guid = "Creature-0-2-1", name = "Ogre", level = 31, classification = "normal", dead = true }
        client:Fire("CHAT_MSG_COMBAT_XP_GAIN", "Ogre dies, you gain 300 experience.")
        world:Advance(1)
        T.eq(char.counters.soloElites, 10)
        T.eq(char.counters.kills, 11)
        T.truthy(char.completions[504], "Lone Wolf")
    end },

    { "falling to your death", function()
        local client, world, ns, char = Player({ level = 12 })
        client.state.falling = true
        world:Advance(2)
        client.state.falling = false
        world:Advance(0.3)
        client.state.dead = true
        client:Fire("PLAYER_DEAD")
        world:Advance(1)
        T.truthy(char.completions[513], "Acrophilia")
        T.eq(char.isDead, true)
    end },

    { "short falls and low-level falls do not count", function()
        local client, world, ns, char = Player({ level = 8 })
        client.state.falling = true
        world:Advance(2)
        client.state.falling = false
        world:Advance(0.3)
        client:Fire("PLAYER_DEAD")
        world:Advance(1)
        T.falsy(char.completions[513], "below level 10")

        local hop = Player({ level = 30, battleTag = "Gad#1528" })
        hop.state.falling = true
        hop.world:Advance(0.5)
        hop.state.falling = false
        hop.world:Advance(0.2)
        hop:Fire("PLAYER_DEAD")
        hop.world:Advance(1)
        T.falsy(hop.ns.Store:GetCharacter(hop.state.guid).completions[513], "short hop")
    end },

    { "Death Defier: low health in combat, then survive", function()
        local client, world, ns, char = Player({ level = 20 })
        client.state.inCombat, client.state.health = true, 15
        world:Advance(1)
        client.state.inCombat, client.state.health = false, 40
        client:Fire("PLAYER_REGEN_ENABLED")
        T.eq(char.counters.nearDeaths, 1)
        T.chat(client, "You escaped death!")
        client.state.inCombat, client.state.health = true, 50
        world:Advance(1)
        client:Fire("PLAYER_REGEN_ENABLED")
        T.eq(char.counters.nearDeaths, 1, "a healthy fight does not count")
        client.state.health = T.World.SECRET -- hidden health never counts
        client.state.inCombat = true
        world:Advance(1)
        client:Fire("PLAYER_REGEN_ENABLED")
        T.eq(char.counters.nearDeaths, 1)
    end },

    { "grey kills: only targets seen alive, tagged by you", function()
        local client, world, ns, char = Player({ level = 30 }) -- grey at level 22 and below
        client.state.target = { guid = "Creature-0-1-1", name = "Kobold", level = 20, dead = false }
        world:Advance(0.5)
        client.state.target.dead = true
        world:Advance(0.5)
        T.eq(char.counters.greyKills, 1)
        client.state.target = { guid = "Creature-0-1-2", name = "Old corpse", level = 20, dead = true }
        world:Advance(0.5)
        client.state.target = { guid = "Creature-0-1-3", name = "Someone else's", level = 20, dead = false, tapDenied = true }
        world:Advance(0.5)
        client.state.target.dead = true
        world:Advance(0.5)
        client.state.target = { guid = "Creature-0-1-4", name = "Green mob", level = 26, dead = false }
        world:Advance(0.5)
        client.state.target.dead = true
        world:Advance(0.5)
        T.eq(char.counters.greyKills, 1)
    end },

    { "opening treasure chests", function()
        local client, world, ns, char = Player({ level = 20 })
        client:Fire("UNIT_SPELLCAST_SENT", "player", "Battered Chest", "Cast-1", 3365)
        client:Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", 3365)
        client:Fire("UNIT_SPELLCAST_SENT", "player", "Peacebloom", "Cast-2", 2366)
        client:Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-2", 2366)
        client:Fire("UNIT_SPELLCAST_SENT", "player", "Solid Chest", "Cast-3", 3365) -- interrupted
        T.eq(char.counters.chests, 1)
    end },

    { "need rolls: 100, 1, and winning or losing by one", function()
        local client, world, ns, char = Player({ level = 30 })
        local axe, shield = Link(333, "Axe"), Link(444, "Shield")
        client:Fire("CHAT_MSG_LOOT", "Need Roll - 90 for " .. axe .. " by Pat")
        client:Fire("CHAT_MSG_LOOT", "Need Roll - 50 for " .. axe .. " by Bob")
        client:Fire("CHAT_MSG_LOOT", "You won: " .. axe)
        client:Fire("CHAT_MSG_LOOT", "Need Roll - 40 for " .. shield .. " by Pat")
        client:Fire("CHAT_MSG_LOOT", "Need Roll - 70 for " .. shield .. " by Bob")
        client:Fire("CHAT_MSG_LOOT", "Bob won: " .. shield)
        world:Advance(1)
        T.falsy(char.completions[518], "won by 40")
        T.falsy(char.completions[519], "lost by 30")
        local sword = Link(111, "Sword")
        client:Fire("CHAT_MSG_LOOT", "Need Roll - 100 for " .. sword .. " by Pat")
        client:Fire("CHAT_MSG_LOOT", "Need Roll - 99 for " .. sword .. " by Bob")
        client:Fire("CHAT_MSG_LOOT", "You won: " .. sword)
        local ring = Link(222, "Ring")
        client:Fire("CHAT_MSG_LOOT", "Need Roll - 1 for " .. ring .. " by You")
        client:Fire("CHAT_MSG_LOOT", "Need Roll - 2 for " .. ring .. " by Bob + Role Bonus")
        client:Fire("CHAT_MSG_LOOT", "Bob won: " .. ring)
        world:Advance(1)
        T.truthy(char.completions[520], "I Have A Mage Alt")
        T.truthy(char.completions[518], "Loot Hoarder")
        T.truthy(char.completions[521], "Roll Under Pressure")
        T.truthy(char.completions[519], "Unworthy Roller")
    end },

    { "a feat completed after someone else claimed it scores nothing", function()
        local world = T.World.New()
        local alice = T.Client(world, { name = "Alice", battleTag = "PeterPiper#1450", guild = "WELL MET", level = 25 })
        local bob = T.Client(world, { name = "Bob", battleTag = "Gad#1528", guild = "WELL MET", level = 25 })
        T.Contest(world, alice, { { bob, 2 } })
        world:Advance(15)
        alice.state.zone = "Orgrimmar"
        alice:Fire("ZONE_CHANGED_NEW_AREA")
        world:Advance(10)
        bob.state.zone = "Orgrimmar"
        bob:Fire("ZONE_CHANGED_NEW_AREA")
        world:Advance(10)
        T.chat(alice, "first in the contest")
        T.chat(bob, "claimed it first")
        local standings = bob.ns.Scoring.Standings()
        T.eq(standings.characters[alice.state.guid].feats, 5)
        T.eq(standings.characters[bob.state.guid].feats, 0)
    end },

    { "timestamps use the realm clock", function()
        local client, world, ns = Player()
        client.env.GetServerTime = function() return 2000000000 end
        T.eq(ns.Compat.Now(), 2000000000)
    end },
})

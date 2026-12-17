-- Several players in one contest: data sharing over the guild channel.
-- (Battle.net friends and the lobby are covered in lobby_spec.lua.)
local GUILD = "WELL MET"

local function Join(world, name, battleTag, opts)
    opts = opts or {}
    opts.name, opts.battleTag, opts.guild = name, battleTag, opts.guild or GUILD
    return T.Client(world, opts)
end

local function CharOf(viewer, owner)
    return viewer.ns.Store:GetCharacter(owner.state.guid)
end

T.describe("sync", {
    { "a level up reaches the other players within seconds", function()
        local world = T.World.New()
        local alice = Join(world, "Alice", "PeterPiper#1450", { level = 9 })
        local bob = Join(world, "Bob", "Gad#1528", { level = 5 })
        T.Contest(world, alice, { { bob, 2 } })
        world:Advance(15)
        T.eq(CharOf(bob, alice).level, 9, "initial exchange")
        alice.state.level = 10
        alice:Fire("PLAYER_LEVEL_UP", 10)
        world:Advance(6)
        local copy = CharOf(bob, alice)
        T.eq(copy.level, 10)
        T.truthy(copy.completions[1], "achievement shared")
        T.chat(bob, "earned |cffffd100Level 10 Reached")
        T.noChat(alice, "Alice Testerson|r earned", "no announcement of your own echo")
    end },

    { "players who join later catch up from the owner", function()
        local world = T.World.New()
        local alice = Join(world, "Alice", "PeterPiper#1450", { level = 25 })
        T.Solo(world, alice)
        world:Advance(20)
        local bob = Join(world, "Bob", "Gad#1528")
        world:Advance(10)
        local contest = alice.ns.Store:Contest()
        T.truthy(bob.ns.Lobby:RequestJoin(contest, 2))
        world:Advance(20)
        T.eq(CharOf(bob, alice).level, 25)
        T.eq(CharOf(alice, bob).level, 1)
        T.truthy(bob.ns.Store:GetUser("PeterPiper#1450"))
    end },

    { "offline players' data is relayed once, not by everyone", function()
        local world = T.World.New()
        local carol = Join(world, "Carol", "Laobod#1570")
        local alice = Join(world, "Alice", "PeterPiper#1450", { level = 30 })
        local dave = Join(world, "Dave", "FunkyMonk#16573")
        T.Contest(world, carol, { { alice, 1 }, { dave, 2 } })
        world:Advance(20)
        T.eq(CharOf(carol, alice).level, 30)
        T.eq(CharOf(dave, alice).level, 30)
        alice:Logout()
        local bob = Join(world, "Bob", "Gad#1528")
        world:Advance(5)
        local carolBefore, daveBefore = #carol.sent, #dave.sent
        T.truthy(bob.ns.Lobby:RequestJoin(carol.ns.Store:Contest(), 2))
        world:Advance(30)
        T.eq(CharOf(bob, alice) and CharOf(bob, alice).level, 30, "Bob learned about Alice from a relay")
        local relays = 0
        for i = carolBefore + 1, #carol.sent do if carol.sent[i].text:find(alice.state.guid, 1, true) then relays = relays + 1 end end
        for i = daveBefore + 1, #dave.sent do if dave.sent[i].text:find(alice.state.guid, 1, true) then relays = relays + 1 end end
        T.eq(relays, 1, "one relay of Alice's record")
    end },

    { "a stale copy cannot revive a dead character", function()
        local world = T.World.New()
        local alice = Join(world, "Alice", "PeterPiper#1450", { level = 20 })
        local bob = Join(world, "Bob", "Gad#1528")
        local carol = Join(world, "Carol", "Laobod#1570")
        T.Contest(world, alice, { { bob, 2 }, { carol, 2 } })
        world:Advance(15)
        -- Carol keeps an old copy of Alice from before her death.
        local oldCopy = {}
        for k, v in pairs(CharOf(carol, alice)) do oldCopy[k] = v end
        alice.state.dead = true
        alice:Fire("PLAYER_DEAD")
        world:Advance(6)
        T.eq(CharOf(bob, alice).isDead, true)
        T.chat(bob, "has died at level 20")
        oldCopy.isDead, oldCopy.rev = false, 1
        carol.ns.Sync:SendRecords({}, { oldCopy }, "NORMAL")
        world:Advance(5)
        T.eq(CharOf(bob, alice).isDead, true, "still dead after the stale copy")
    end },

    { "players outside the contest never get its data", function()
        local world = T.World.New()
        local alice = Join(world, "Alice", "PeterPiper#1450", { level = 15 })
        local mallory = Join(world, "Mallory", "Gad#1528", { guild = "OTHER GUILD" })
        local eve = Join(world, "Eve", "Dimenster#1890") -- same guild, not in the contest
        T.Solo(world, alice)
        world:Advance(20)
        T.eq(CharOf(mallory, alice), nil)
        T.eq(CharOf(eve, alice), nil)
    end },

    { "messages wait out chat lockdown", function()
        local world = T.World.New()
        local alice = Join(world, "Alice", "PeterPiper#1450", { level = 9 })
        local bob = Join(world, "Bob", "Gad#1528")
        T.Contest(world, alice, { { bob, 1 } })
        world:Advance(15)
        alice.state.lockdown = true
        alice.state.level = 10
        alice:Fire("PLAYER_LEVEL_UP", 10)
        world:Advance(15)
        T.eq(CharOf(bob, alice).level, 9, "held back during lockdown")
        alice.state.lockdown = false
        world:Advance(15)
        T.eq(CharOf(bob, alice).level, 10, "sent after lockdown")
    end },

    { "malformed and newer-protocol messages are dropped safely", function()
        local world = T.World.New()
        local alice = Join(world, "Alice", "PeterPiper#1450")
        local contest = T.Solo(world, alice)
        world:Advance(10)
        local ns = alice.ns
        alice:Fire("CHAT_MSG_ADDON", ns.PREFIX, "garbage", "GUILD", "Someone", "", 0, 0, "", 0)
        local future = ns.addon:Serialize({ v = 99, av = "9.0", t = "UPD", g = "Player-1-0F", d = {} })
        alice:Fire("CHAT_MSG_ADDON", ns.PREFIX, future, "GUILD", "Someone", "", 0, 0, "", 0)
        alice:Fire("CHAT_MSG_ADDON", ns.PREFIX, future, "GUILD", "Someone", "", 0, 0, "", 0)
        for _, t in ipairs({ "UPD", "REQ", "CON", "HI", "INV", "JOIN", "DENY", "LEAVE" }) do
            local bad = ns.addon:Serialize({ v = ns.PROTOCOL, t = t, g = "Player-1-0F", b = "Mal#1", c = contest.id,
                d = { characters = { { guid = 5 }, "x" }, users = "no", contest = { id = 3 }, team = "x" } })
            alice:Fire("CHAT_MSG_ADDON", ns.PREFIX, bad, "GUILD", "Someone", "", 0, 0, "", 0)
            local junk = ns.addon:Serialize({ v = ns.PROTOCOL, t = t, b = "Mal#1", c = contest.id, d = "junk" })
            alice:Fire("CHAT_MSG_ADDON", ns.PREFIX, junk, "GUILD", "Someone", "", 0, 0, "", 0)
        end
        world:Advance(1)
        local warnings = 0
        for _, line in ipairs(alice.chat) do if line:find("newer version", 1, true) then warnings = warnings + 1 end end
        T.eq(warnings, 1, "one update notice")
        T.eq(ns.Store:Contest().id, contest.id, "still in the contest")
    end },

    { "periodic re-broadcast repairs lost messages", function()
        local world = T.World.New()
        local alice = Join(world, "Alice", "PeterPiper#1450", { level = 9 })
        local bob = Join(world, "Bob", "Gad#1528")
        T.Contest(world, alice, { { bob, 2 } })
        world:Advance(15)
        bob.online = false -- Bob's client misses everything for a while (no logout)
        alice.state.level = 10
        alice:Fire("PLAYER_LEVEL_UP", 10)
        world:Advance(10)
        bob.online = true
        T.eq(CharOf(bob, alice).level, 9)
        world:Advance(16 * 60, 1)
        T.eq(CharOf(bob, alice).level, 10)
    end },
})

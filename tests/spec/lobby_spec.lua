-- The in-game lobby and Battle.net friends: creating, finding, joining, switching, starting, leaving.
local function Player(world, name, tag, opts)
    opts = opts or {}
    opts.name, opts.battleTag = name, tag
    return T.Client(world, opts)
end

local function CharOf(viewer, owner)
    return viewer.ns.Store:GetCharacter(owner.state.guid)
end

local function Find(list, contestId)
    for _, entry in ipairs(list) do
        if entry.contest.id == contestId then return entry end
    end
end

T.describe("lobby", {
    { "friends without a shared guild find, join and play over Battle.net", function()
        local world = T.World.New()
        local alice = Player(world, "Alice", "Alice#1001", { level = 9 })
        local bob = Player(world, "Bob", "Bob#1002", { level = 5 })
        world:Befriend(alice, bob)
        T.truthy(alice.ns.Lobby:Create({ name = "Friday Hardcore", cap = 1, team = 1 }))
        world:Advance(15)

        local entry = T.WaitFor(world, function() return Find(bob.ns.Lobby:Joinable(), alice.ns.Store:Contest().id) end, 30)
        local found = Find(bob.ns.Lobby:Joinable(), alice.ns.Store:Contest().id)
        T.eq(found.contest.name, "Friday Hardcore", "Bob sees Alice's contest without exchanging BattleTags")
        T.truthy(bob.ns.Lobby:HasAddon("Alice#1001"))

        T.truthy(bob.ns.Lobby:RequestJoin(found.contest, 1))
        world:Advance(5)
        T.chat(bob, "Couldn't join: Crimson Vanguards is full")
        T.falsy(bob.ns.Player:IsMember())
        T.truthy(bob.ns.Lobby:RequestJoin(found.contest, 2))
        T.WaitFor(world, function() return bob.ns.Player:IsMember() end, 30, "Bob seated")
        T.chat(bob, "You joined")
        world:Advance(10)

        alice.state.level = 10
        alice:Fire("PLAYER_LEVEL_UP", 10)
        bob.state.level = 6
        bob:Fire("PLAYER_LEVEL_UP", 6)
        world:Advance(10)
        T.eq(CharOf(bob, alice).level, 10, "Alice's level reached Bob over Battle.net")
        T.eq(CharOf(alice, bob).level, 6, "and the other way")
        T.eq(#alice.sent, 0, "nothing went to a guild channel")
    end },

    { "the last seat goes to exactly one player", function()
        local world = T.World.New()
        local alice = Player(world, "Alice", "Alice#1001")
        local bob = Player(world, "Bob", "Bob#1002")
        local carol = Player(world, "Carol", "Carol#1003")
        world:Befriend(alice, bob)
        world:Befriend(alice, carol)
        T.truthy(alice.ns.Lobby:Create({ name = "Duel", cap = 1, team = 1 }))
        world:Advance(10)
        local contest = alice.ns.Store:Contest()
        T.truthy(bob.ns.Lobby:RequestJoin(contest, 2))
        T.truthy(carol.ns.Lobby:RequestJoin(contest, 2))
        world:Advance(15)
        local seated = (bob.ns.Player:IsMember() and 1 or 0) + (carol.ns.Player:IsMember() and 1 or 0)
        T.eq(seated, 1)
        T.eq(alice.ns.Teams:Size(alice.ns.Store:Contest(), 2), 1)
        local loser = bob.ns.Player:IsMember() and carol or bob
        T.chat(loser, "is full")
    end },

    { "teams can be switched until the start, then they lock", function()
        local world = T.World.New()
        local alice = Player(world, "Alice", "Alice#1001")
        local bob = Player(world, "Bob", "Bob#1002")
        local dave = Player(world, "Dave", "Dave#1004")
        world:Befriend(alice, bob)
        world:Befriend(alice, dave)
        T.Contest(world, alice, { { bob, 2 } }, { cap = 2 })
        T.truthy(bob.ns.Lobby:RequestJoin(bob.ns.Store:Contest(), 1))
        T.WaitFor(world, function() return bob.ns.Teams:ForBattleTag("Bob#1002") == 1 end, 30, "switched")
        T.truthy(alice.ns.Lobby:Start())
        world:Advance(5)
        T.eq(bob.ns.Store:Contest().state, "started")
        T.chat(bob, "has started")
        T.truthy(bob.ns.Lobby:RequestJoin(bob.ns.Store:Contest(), 2))
        world:Advance(5)
        T.chat(bob, "teams are locked")
        T.eq(alice.ns.Teams:ForBattleTag("Bob#1002"), 1)
        T.truthy(dave.ns.Lobby:RequestJoin(alice.ns.Store:Contest(), 2))
        T.WaitFor(world, function() return dave.ns.Player:IsMember() end, 30, "late players can still take an open seat")
    end },

    { "four teams: players spread over them and each team adds up its own points", function()
        local world = T.World.New()
        local alice = Player(world, "Alice", "Alice#1001", { level = 10 })
        local bob = Player(world, "Bob", "Bob#1002", { level = 20 })
        local carol = Player(world, "Carol", "Carol#1003", { level = 5 })
        world:Befriend(alice, bob)
        world:Befriend(alice, carol)
        local contest = T.Contest(world, alice, { { bob, 3 }, { carol, 4 } },
            { cap = 1, teams = { "North", "", "South", "West", "Too Many" } })
        T.eq(#contest.teams, 4, "at most four teams")
        T.eq(contest.teams[2].name, alice.ns.Rules.defaultTeams[2].name, "a blank name gets the default")
        T.eq(contest.teams[4].name, "West")
        T.chat(carol, "You joined")
        T.truthy(bob.ns.Lobby:RequestJoin(bob.ns.Store:Contest(), 5))
        world:Advance(5)
        T.chat(bob, "Couldn't join: there is no such team")
        world:Advance(15)

        local standings = carol.ns.Scoring.Standings()
        T.eq(#standings.teams, 4)
        T.eq(standings.teams[3].members[1], "Bob#1002")
        T.eq(standings.teams[3].points, standings.users["Bob#1002"].points)
        T.eq(standings.teams[4].points, standings.users["Carol#1003"].points)
        T.eq(standings.teams[2].points, 0, "an empty team scores nothing")
        T.truthy(standings.teams[3].points > standings.teams[1].points, "level 20 beats level 10")
        local _, vs = carol.ns.MainWindow:StandingsText():gsub("vs", "")
        T.eq(vs, 3, "the status bar shows all four teams")
    end },

    { "every player for themselves: seats instead of teams, ranked on their own", function()
        local world = T.World.New()
        local alice = Player(world, "Alice", "Alice#1001", { level = 12 })
        local bob = Player(world, "Bob", "Bob#1002", { level = 30 })
        local carol = Player(world, "Carol", "Carol#1003", { level = 3 })
        world:Befriend(alice, bob)
        world:Befriend(alice, carol)
        T.Contest(world, alice, { { bob } }, { format = "solo", cap = 2 })
        T.truthy(bob.ns.Teams:IsSolo())
        T.eq(alice.ns.Store:Contest().members["Bob#1002"].team, nil, "members have no team")
        T.chat(bob, 'You joined "Test Contest". Good luck!')
        T.chat(alice, "Bob#1002 joined.")

        T.WaitFor(world, function() return Find(carol.ns.Lobby:Joinable(), alice.ns.Store:Contest().id) end, 60)
        T.truthy(carol.ns.Lobby:RequestJoin(alice.ns.Store:Contest()))
        world:Advance(5)
        T.chat(carol, "Couldn't join: the contest is full")
        T.falsy(carol.ns.Player:IsMember())
        world:Advance(15)

        local standings = alice.ns.Scoring.Standings()
        T.eq(#standings.teams, 0)
        T.eq(standings.ranking[1], "Bob#1002", "the higher level leads")
        T.eq(standings.users["Bob#1002"].rank, 1)
        T.eq(standings.users["Alice#1001"].rank, 2)
        local status = alice.ns.MainWindow:StandingsText()
        T.truthy(status:find("1st Bob", 1, true) and status:find("2nd You", 1, true), status)

        T.truthy(alice.ns.Lobby:Start())
        world:Advance(5)
        T.chat(bob, "has started!|r Good luck!")
        T.noChat(bob, "Teams are locked")
    end },

    { "Alliance vs Horde: only characters of your side's faction count", function()
        local world = T.World.New()
        local alice = Player(world, "Alice", "Alice#1001", { level = 10 })
        local bob = Player(world, "Bob", "Bob#1002", { level = 10, faction = "Horde" })
        local dave = Player(world, "Dave", "Dave#1004", { level = 10 })
        world:Befriend(alice, bob)
        world:Befriend(alice, dave)
        local contest = T.Contest(world, alice, { { bob, 2 }, { dave, 2 } }, { format = "factions", cap = 2, faction = "Horde" })
        T.eq(contest.teams[1].name, "Alliance")
        T.eq(contest.teams[2].faction, "Horde")
        T.eq(contest.faction, nil, "each side limits its own faction instead")
        T.truthy(alice.ns.Player:IsTracking(), "Alliance character on the Alliance side")
        T.truthy(bob.ns.Player:IsTracking(), "Horde character on the Horde side")
        T.falsy(dave.ns.Player:IsTracking(), "Alliance character on the Horde side")
        T.chat(dave, "This character is not tracked: you play for the Horde")
        world:Advance(15)
        T.eq(alice.ns.Scoring.Standings().users["Dave#1004"].characters, 0)

        -- Switching sides in the lobby: his character starts counting at once...
        T.truthy(dave.ns.Lobby:RequestJoin(dave.ns.Store:Contest(), 1))
        T.WaitFor(world, function() return dave.ns.Teams:ForBattleTag("Dave#1004") == 1 end, 30, "switched")
        T.truthy(dave.ns.Player:IsTracking(), "tracked after switching to the Alliance")
        T.WaitFor(world, function() return alice.ns.Scoring.Standings().users["Dave#1004"].characters == 1 end, 30,
            "Dave's character counts for the Alliance")
        -- ...and stops counting when he switches back, though its record stays.
        T.truthy(dave.ns.Lobby:RequestJoin(dave.ns.Store:Contest(), 2))
        T.WaitFor(world, function() return alice.ns.Teams:ForBattleTag("Dave#1004") == 2 end, 30, "switched back")
        T.truthy(CharOf(alice, dave), "the record is kept")
        T.eq(alice.ns.Scoring.Standings().users["Dave#1004"].characters, 0, "but no longer counts")
        T.eq(alice.ns.Scoring.Standings().teams[2].points, alice.ns.Scoring.Standings().users["Bob#1002"].points)
    end },

    { "the creator of an Alliance vs Horde contest starts on their own faction's side", function()
        local world = T.World.New()
        local bob = Player(world, "Bob", "Bob#1002", { faction = "Horde" })
        T.truthy(bob.ns.Lobby:Create({ name = "Faction War", format = "factions", cap = 3 }))
        T.eq(bob.ns.Teams:ForBattleTag("Bob#1002"), 2)
        T.truthy(bob.ns.Player:IsTracking())
    end },

    { "invitations reach friends and show who has the addon", function()
        local world = T.World.New()
        local alice = Player(world, "Alice", "Alice#1001")
        local bob = Player(world, "Bob", "Bob#1002")
        world:Befriend(alice, bob)
        T.Solo(world, alice)
        world:Advance(15)
        local invitable = alice.ns.Lobby:Invitable()
        T.eq(#invitable, 1)
        T.eq(invitable[1].battleTag, "Bob#1002")
        T.truthy(invitable[1].hasAddon, "Bob greeted Alice, so she knows he has the addon")
        T.truthy(alice.ns.Lobby:Invite("Bob#1002"))
        world:Advance(5)
        T.eq(bob.popup, "HCT_INVITE")
        local entry = Find(bob.ns.Lobby:Joinable(), alice.ns.Store:Contest().id)
        T.eq(entry and entry.invitedBy, "Alice#1001")
    end },

    { "members who aren't friends hear about each other through a mutual friend", function()
        local world = T.World.New()
        local alice = Player(world, "Alice", "Alice#1001")
        local bob = Player(world, "Bob", "Bob#1002", { level = 7 })
        local carol = Player(world, "Carol", "Carol#1003")
        world:Befriend(alice, bob)
        world:Befriend(alice, carol) -- Bob and Carol are strangers, and nobody shares a guild
        T.Contest(world, alice, { { bob, 2 }, { carol, 2 } })
        world:Advance(15)
        T.eq(CharOf(carol, bob) and CharOf(carol, bob).level, 7, "Bob's character reached Carol")
        bob.state.level = 8
        bob:Fire("PLAYER_LEVEL_UP", 8)
        world:Advance(15)
        T.eq(CharOf(carol, bob).level, 8, "and his level-up, through Alice")
        T.eq(carol.ns.Teams:Size(carol.ns.Store:Contest(), 2), 2, "Carol knows both members of her side")
    end },

    { "two contests in one guild stay separate", function()
        local world = T.World.New()
        local function Guildie(name, tag) return Player(world, name, tag, { guild = "WELL MET" }) end
        local alice, bob = Guildie("Alice", "Alice#1001"), Guildie("Bob", "Bob#1002")
        local carol, dave = Guildie("Carol", "Carol#1003"), Guildie("Dave", "Dave#1004")
        T.Contest(world, alice, { { bob, 2 } }, { name = "Contest A" })
        T.Contest(world, carol, { { dave, 2 } }, { name = "Contest B" })
        world:Advance(20)
        T.truthy(CharOf(bob, alice))
        T.eq(CharOf(bob, carol), nil, "no data from the other contest")
        T.eq(CharOf(dave, alice), nil)
        T.eq(bob.ns.Store:Contest().name, "Contest A")
        T.truthy(Find(bob.ns.Lobby:Joinable(), carol.ns.Store:Contest().id), "but it is listed to join")
    end },

    { "leaving, including while the creator is offline", function()
        local world = T.World.New()
        local alice = Player(world, "Alice", "Alice#1001")
        local bob = Player(world, "Bob", "Bob#1002")
        local carol = Player(world, "Carol", "Carol#1003")
        world:Befriend(alice, bob)
        world:Befriend(alice, carol)
        T.Contest(world, alice, { { bob, 2 }, { carol, 2 } })
        world:Advance(10)
        local ok, reason = alice.ns.Lobby:Leave()
        T.falsy(ok, "the creator can't abandon players")
        T.truthy(reason:find("can't leave"))

        T.truthy(bob.ns.Lobby:Leave())
        world:Advance(5)
        T.falsy(bob.ns.Player:IsMember())
        T.eq(alice.ns.Store:Contest().members["Bob#1002"], nil)

        alice:Logout()
        T.truthy(carol.ns.Lobby:Leave())
        alice = T.Relog(world, alice, 60)
        T.truthy(alice.ns.Store:Contest().members["Carol#1003"], "Alice didn't hear about it while away")
        world:Advance(30)
        T.eq(alice.ns.Store:Contest().members["Carol#1003"], nil, "Carol's leave reached Alice when she came back")
        T.falsy(carol.ns.Player:IsMember(), "Carol was not pulled back in")
    end },

    { "Battle.net data from someone who isn't a friend is ignored", function()
        local world = T.World.New()
        local alice = Player(world, "Alice", "Alice#1001")
        T.Solo(world, alice)
        local contest = alice.ns.Store:Contest()
        local forged = alice.ns.addon:Serialize({ v = alice.ns.PROTOCOL, t = "LEAVE", b = "Alice#1001", d = { contest = contest.id } })
        alice:Fire("BN_CHAT_MSG_ADDON", alice.ns.PREFIX, "1~1~1~" .. forged, "WHISPER", 424242)
        alice:Fire("BN_CHAT_MSG_ADDON", alice.ns.PREFIX, "nonsense", "WHISPER", 424242)
        world:Advance(1)
        T.truthy(alice.ns.Player:IsMember())
    end },

    { "long messages arrive whole over Battle.net and the guild, whatever their priority", function()
        local world = T.World.New()
        local alice = Player(world, "Alice", "Alice#1001", { guild = "WELL MET" })
        local bob = Player(world, "Bob", "Bob#1002", { guild = "WELL MET" })
        world:Befriend(alice, bob)
        T.Contest(world, alice, { { bob, 2 } })
        world:Advance(10)
        local fakes = {}
        for i = 1, 12 do
            fakes[i] = { guid = string.format("Player-6941-%08X", 900 + i), owner = "Alice#1001", name = "Alt " .. i,
                level = i, rev = 1, completions = { [1] = 100, [2] = 100, [51] = 100 }, counters = { kills = i * 10 } }
        end
        alice.ns.Sync:SendRecords({}, { unpack(fakes, 1, 6) }, "BULK")
        alice.ns.Sync:SendRecords({}, { unpack(fakes, 7, 12) }, "ALERT")
        world:Advance(20)
        for _, fake in ipairs(fakes) do
            local copy = bob.ns.Store:GetCharacter(fake.guid)
            T.truthy(copy and copy.counters.kills == fake.counters.kills, fake.name .. " arrived intact")
        end
    end },
})

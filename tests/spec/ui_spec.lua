-- The window, every page, and the slash commands, with real AceGUI on mocked frames.
local function Scene()
    local world = T.World.New()
    local alice = T.Client(world, { name = "Alice", battleTag = "PeterPiper#1450", guild = "WELL MET", level = 24,
        professions = { { name = "Mining", rank = 160 } } })
    local bob = T.Client(world, { name = "Bob", battleTag = "Dimenster#1890", guild = "WELL MET", level = 12 })
    T.Contest(world, alice, { { bob, 2 } })
    world:Advance(20)
    bob.state.dead = true
    bob:Fire("PLAYER_DEAD")
    world:Advance(6)
    return world, alice, bob
end

T.describe("ui", {
    { "every page draws, with filters, for own and other characters", function()
        local world, alice, bob = Scene()
        local ns = alice.ns
        alice:Slash("/hct", "")
        T.truthy(ns.MainWindow:IsShown(), "window open")
        for _, page in ipairs(ns.MainWindow.pages) do
            ns.MainWindow:Show(page.key)
            T.eq(ns.MainWindow.current, page)
        end
        local characters = ns.MainWindow:GetPage("characters")
        characters.state.team, characters.state.showDead = 2, false
        ns.MainWindow:Show("characters")
        local achievements = ns.MainWindow:GetPage("achievements")
        achievements.state.character = bob.state.guid
        achievements.state.category = "bounty"
        ns.MainWindow:Show("achievements")
        achievements.state.category = "all"
        achievements.state.character = alice.state.guid
        ns.MainWindow:Show("achievements")
        world:Advance(2)
    end },

    { "every page opens quickly: few widgets and one layout pass", function()
        local world, alice = Scene()
        local AceGUI = alice.env.LibStub("AceGUI-3.0")
        local widgets, layoutSteps = 0, 0
        local create = AceGUI.Create
        AceGUI.Create = function(self, ...) widgets = widgets + 1 return create(self, ...) end
        for _, name in ipairs({ "Flow", "List", "Fill" }) do
            local layout = AceGUI:GetLayout(name)
            AceGUI:RegisterLayout(name, function(content, children)
                layoutSteps = layoutSteps + #children
                return layout(content, children)
            end)
        end
        for _, page in ipairs(alice.ns.MainWindow.pages) do
            widgets, layoutSteps = 0, 0
            alice.ns.MainWindow:Show(page.key)
            T.truthy(widgets < 100, page.key .. " widgets: " .. widgets)
            T.truthy(layoutSteps < 250, page.key .. " layout steps: " .. layoutSteps)
        end
        AceGUI.Create = create
    end },

    { "achievements refresh for the contest or just the selected character", function()
        local world, alice, bob = Scene()
        local ns = alice.ns
        ns.MainWindow:Show("achievements")
        local page = ns.MainWindow:GetPage("achievements")
        T.truthy(page:ShouldRefresh({ { kind = "character", key = bob.state.guid } }), "contest scope includes Bob")
        page.state.character = alice.state.guid
        ns.MainWindow:Refresh()
        T.falsy(page:ShouldRefresh({ { kind = "character", key = bob.state.guid } }), "someone else's kill")
        T.truthy(page:ShouldRefresh({ { kind = "character", key = alice.state.guid } }), "own change")
        T.truthy(page:ShouldRefresh({ { kind = "all" } }), "bulk sync")
    end },

    { "the contest tab before joining: friends' contests and the create form", function()
        local world, alice = Scene()
        local zoe = T.Client(world, { name = "Zoe", battleTag = "Zoe#1009", level = 3 })
        world:Befriend(alice, zoe)
        world:Advance(20)
        local ns = zoe.ns
        zoe:Slash("/hct", "")
        T.eq(ns.MainWindow.current.key, "contest", "opens on the Contest tab when not in a contest")
        T.truthy(#ns.Lobby:Joinable() >= 1, "Alice's contest is listed")
        local page = ns.MainWindow:GetPage("contest")
        T.truthy(page.state.form, "the create form is filled with defaults")
        page.state.form.name = "Zoe's Run"
        ns.MainWindow:Show("teams")
        ns.MainWindow:Show("contest")
        T.eq(page.state.form.name, "Zoe's Run", "typed text survives a redraw")
        T.truthy(ns.Lobby:Create({ name = page.state.form.name, cap = 2, team = 2, teams = { "Reds", "Blues" } }))
        world:Advance(2)
        ns.MainWindow:Show("contest")
        T.eq(ns.Store:Contest().teams[2].name, "Blues")
        T.eq(ns.Teams:ForBattleTag("Zoe#1009"), 2)
    end },

    { "every page draws in each contest format, and so does the create form", function()
        for _, setup in ipairs({ { format = "solo" }, { format = "factions" }, { teams = { "N", "E", "S", "W" } } }) do
            local world = T.World.New()
            local alice = T.Client(world, { name = "Alice", battleTag = "Alice#1001", guild = "WELL MET", level = 14 })
            local bob = T.Client(world, { name = "Bob", battleTag = "Bob#1002", guild = "WELL MET", level = 8, faction = "Horde" })
            T.Contest(world, alice, { { bob, setup.format ~= "solo" and 2 or nil } }, setup)
            world:Advance(15)
            for _, client in ipairs({ alice, bob }) do
                for _, page in ipairs(client.ns.MainWindow.pages) do
                    client.ns.MainWindow:Show(page.key)
                    T.eq(client.ns.MainWindow.current, page)
                end
            end
            local characters = alice.ns.MainWindow:GetPage("characters")
            characters.state.team = 4
            alice.ns.MainWindow:Show("characters")
            T.eq(characters.state.team, setup.teams and 4 or "all", "a team filter that doesn't exist is reset")

            -- The dashboard: a card per team, or per player (the top three) without teams.
            local solo = setup.format == "solo"
            alice.ns.MainWindow:Show("contest")
            local dashboard = alice.ns.Dashboard
            local cards = 0
            for _, card in ipairs(dashboard.cards.list) do
                if card:IsShown() then cards = cards + 1 end
            end
            T.eq(cards, setup.teams and 4 or 2, "score cards")
            T.eq(dashboard.cards.versus:IsShown(), not solo and not setup.teams, "crossed swords between two teams")
            T.eq(dashboard.standings.columns.team:GetText(), solo and "Player" or "Team")
            T.eq(alice.ns.MainWindow.tabs[2].label:GetText(), solo and "Players" or "Teams", "the second tab's title")
        end

        local world = T.World.New()
        local zoe = T.Client(world, { name = "Zoe", battleTag = "Zoe#1009", level = 3, faction = "Horde" })
        zoe:Slash("/hct", "")
        local page = zoe.ns.MainWindow:GetPage("contest")
        local form = page.state.form
        T.eq(form.side, 2, "the side defaults to the character's faction")
        for _, format in ipairs({ "solo", "factions", "teams" }) do
            form.format, form.teamCount = format, 4
            zoe.ns.MainWindow:Show("contest")
        end
        form.names[3] = "Third Wheel"
        local opts = page.CreateOptions(form)
        T.eq(#opts.teams, 4)
        T.eq(opts.teams[3], "Third Wheel")
        T.truthy(zoe.ns.Lobby:Create(opts))
        T.eq(#zoe.ns.Store:Contest().teams, 4)
        T.eq(zoe.ns.Store:Contest().teams[3].name, "Third Wheel")
        world:Advance(2)
    end },

    { "the contest tab is the dashboard: cards, standings, activity, highlights and sync status", function()
        local world, alice, bob = Scene()
        local ns = alice.ns
        alice:Slash("/hct", "")
        T.eq(ns.MainWindow.current.key, "contest")
        local d = ns.Dashboard
        T.eq(ns.MainWindow.view, d.root, "the dashboard replaces the AceGUI content")
        -- The mock's frames are tiny; give the dashboard a real window's size.
        d.root.GetWidth = function() return 904 end
        d.root.GetHeight = function() return 516 end
        d:Update()

        T.eq(d.cards.list[1].name:GetText(), ns.Teams:Name(1))
        T.eq(d.cards.list[2].name:GetText(), ns.Teams:Name(2))
        T.truthy(d.standings.visible >= 10, "rows that fit: " .. d.standings.visible)
        T.eq(#d.list, 2, "both characters are listed")
        local rows = d.standings.rows
        T.eq(rows[1].guid, alice.state.guid, "the living level 24 leads")
        T.truthy(rows[1].name:GetText():find("Alice", 1, true))
        T.eq(rows[1].status:GetText(), "Alive")
        T.eq(rows[2].status:GetText(), "Fallen")
        T.truthy(rows[2].mine:IsShown() == false and rows[1].mine:IsShown(), "own characters are marked")

        local feed = {}
        for _, row in ipairs(d.activity.rows) do
            if row:IsShown() then feed[#feed + 1] = row.text:GetText() end
        end
        feed = table.concat(feed, "\n")
        T.truthy(feed:find("died at level 12", 1, true), "Bob's death is in the feed:\n" .. feed)
        T.truthy(feed:find("reached level 20", 1, true), "Alice's level checkpoint is in the feed:\n" .. feed)
        T.truthy(feed:find("joined the contest", 1, true), "joining is in the feed:\n" .. feed)
        T.eq(d.highlights.cells[5].label:GetText(), "Deaths (1)")
        T.truthy(d.progress.total:GetText():find("pts in all", 1, true))

        ns.MainWindow:UpdateStatus()
        T.truthy(ns.MainWindow.footer.sync:GetText():find("1 player online", 1, true), ns.MainWindow.footer.sync:GetText())
        T.truthy(ns.MainWindow.footer.updated:GetText():find("^Last update: "), ns.MainWindow.footer.updated:GetText())

        -- Hovering a row explains its points; scrolling stays in range; a click opens its achievements.
        rows[2].__scripts.OnEnter(rows[2])
        d.standings.__scripts.OnMouseWheel(d.standings, -1)
        T.eq(d.offset, 0, "two characters never scroll")
        rows[2].__scripts.OnClick(rows[2])
        T.eq(ns.MainWindow.current.key, "achievements")
        T.eq(ns.MainWindow:GetPage("achievements").state.character, bob.state.guid)
        world:Advance(25) -- the window's tick refreshes the times
    end },

    { "the dashboard's start button is for the creator, until the contest starts", function()
        local world, alice, bob = Scene()
        alice:Slash("/hct", "")
        bob:Slash("/hct", "")
        T.truthy(alice.ns.Dashboard.header.start:IsShown(), "the creator can start the contest")
        T.falsy(bob.ns.Dashboard.header.start:IsShown(), "other players can't")
        T.truthy(alice.ns.Dashboard.header.info[4].text:GetText():find("Waiting to start", 1, true))
        alice.ns.Lobby:Start()
        world:Advance(5)
        T.falsy(alice.ns.Dashboard.header.start:IsShown(), "gone once started")
        T.truthy(bob.ns.Dashboard.header.info[4].text:GetText():find("In progress", 1, true), "every player sees the start")
    end },

    { "the event recorder writes what fires, skips noise, and stops", function()
        local world, alice = Scene()
        alice:Slash("/hct", "record")
        T.truthy(alice.ns.Recorder:IsRecording())
        alice:Fire("DUEL_REQUESTED", "Bob Testerson")
        alice:Fire("DUEL_FINISHED")
        for _ = 1, 50 do alice:Fire("UNIT_AURA", "player") end
        alice:Fire("UNIT_HEALTH", "nameplate3")
        alice:Fire("CHAT_MSG_SYSTEM", "Alice Testerson has defeated Bob Testerson in a duel")
        alice:Slash("/hct", "record")
        T.falsy(alice.ns.Recorder:IsRecording())
        local lines = table.concat(alice.ns.Log:Tail(40), "\n")
        T.truthy(lines:find('DUEL_REQUESTED "Bob Testerson"', 1, true), "event and arguments written")
        T.truthy(lines:find("has defeated Bob Testerson", 1, true))
        T.falsy(lines:find("] [rec] +%d+%.%ds UNIT_AURA"), "noise is only counted")
        T.truthy(lines:find("UNIT_AURA x50,", 1, true), "counted in the summary")
        T.chat(alice, "Recording stopped")
    end },

    { "the window toggles and refreshes on new data", function()
        local world, alice, bob = Scene()
        local ns = alice.ns
        ns.MainWindow:Toggle()
        T.truthy(ns.MainWindow:IsShown())
        ns.MainWindow:Show("teams")
        bob.state.level = 13
        bob:Fire("PLAYER_LEVEL_UP", 13)
        world:Advance(8)
        ns.MainWindow:Toggle("teams")
        T.falsy(ns.MainWindow:IsShown(), "toggled closed")
    end },

    { "slash commands", function()
        local world, alice = Scene()
        local ns = alice.ns
        for _, input in ipairs({ "help", "diag", "log 5", "sync", "options", "debug", "debug", "nonsense", "reset" }) do
            alice:Slash("/hct", input)
        end
        T.chat(alice, "Diagnostics written")
        T.chat(alice, "Sync started")
        T.eq(alice.cvars and alice.cvars.scriptErrors, "1", "debug mode shows Lua errors")
        T.eq(alice.popup, "HCT_CONFIRM_RESET")
        alice.env.StaticPopupDialogs.HCT_CONFIRM_RESET.OnAccept()
        T.truthy(ns.Store:GetCharacter(alice.state.guid), "own records recreated after reset")
        T.eq(ns.Store:GetCharacter(world.clients[2].state.guid), nil, "others' data gone after reset")
        T.truthy(alice.openedSettings, "options opened")
        world:Advance(2)
    end },
})

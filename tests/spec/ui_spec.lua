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

    { "the achievements page ignores other characters' updates", function()
        local world, alice, bob = Scene()
        local ns = alice.ns
        ns.MainWindow:Show("achievements")
        local page = ns.MainWindow:GetPage("achievements")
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
        ns.MainWindow:Show("overview")
        ns.MainWindow:Show("contest")
        T.eq(page.state.form.name, "Zoe's Run", "typed text survives a redraw")
        T.truthy(ns.Lobby:Create({ name = page.state.form.name, cap = 2, team = 2, teams = { "Reds", "Blues" } }))
        world:Advance(2)
        ns.MainWindow:Show("contest")
        T.eq(ns.Store:Contest().teams[2].name, "Blues")
        T.eq(ns.Teams:ForBattleTag("Zoe#1009"), 2)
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
        ns.MainWindow:Show("overview")
        bob.state.level = 13
        bob:Fire("PLAYER_LEVEL_UP", 13)
        world:Advance(8)
        ns.MainWindow:Toggle("overview")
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

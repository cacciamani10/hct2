-- Loading the addon and logging in on WoW Forever and Classic Era.
T.describe("smoke", {
    { "loads and logs in on WoW Forever", function()
        local world = T.World.New()
        local alice = T.Client(world, { name = "Alice", surname = "Ironbarrel", battleTag = "Alice#1111", guild = "WELL MET" })
        world:Advance(3)
        T.chat(alice, "not in a contest yet")
        T.falsy(alice.ns.Store:GetCharacter(alice.state.guid), "nothing tracked before joining a contest")
        T.Solo(world, alice)
        local ns = alice.ns
        T.truthy(ns.Compat.isForever, "isForever")
        T.eq(ns.Player.ready, true, "identity ready")
        T.eq(ns.Player.name, "Alice Ironbarrel", "full name with surname")
        T.truthy(ns.Store:GetCharacter(alice.state.guid), "own character record")
        T.chat(alice, "loaded")
    end },

    { "loads on Classic Era", function()
        local world = T.World.New()
        local bob = T.Client(world, { name = "Bob", battleTag = "Bob#2222", guild = "WELL MET", forever = false })
        world:Advance(3)
        T.Solo(world, bob)
        T.falsy(bob.ns.Compat.isForever, "isForever")
        T.eq(bob.ns.Player.name, "Bob", "name without surname")
        T.truthy(bob.ns.Store:GetCharacter(bob.state.guid), "own character record")
    end },
})

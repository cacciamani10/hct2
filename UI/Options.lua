-- UI/Options.lua
-- The settings panel (Esc > Options > AddOns > Hardcore Challenge Tracker).
local _, ns = ...

local Options = ns:NewModule("Options")
ns.Options = Options

local function Setting(key)
    return {
        get = function() return ns.Store.settings[key] end,
        set = function(_, value) ns.Store.settings[key] = value end,
    }
end

function Options:Table()
    local notifications = Setting("notifications")
    return {
        type = "group",
        name = "Hardcore Challenge Tracker",
        args = {
            intro = { type = "description", order = 1, fontSize = "medium",
                name = "Tracks your team's contest progress and shares it with your guild.\n" },
            open = { type = "execute", order = 2, name = "Open tracker",
                func = function() ns.MainWindow:Show() end },
            sync = { type = "execute", order = 3, name = "Sync now",
                desc = "Share your data and ask guild members for theirs.",
                func = function() ns.Sync:ForceSync() end },
            notifications = { type = "toggle", order = 10, width = "full",
                name = "Announce other players' deaths and achievements in chat",
                get = notifications.get, set = notifications.set },
            debug = { type = "toggle", order = 20, width = "full",
                name = "Debug mode",
                desc = "Print the debug log to chat and show Lua errors. Same as /hct debug.",
                get = function() return ns.Store.settings.debug end,
                set = function(_, value) ns.Commands:SetDebug(value) end },
        },
    }
end

function Options:OnEnable()
    LibStub("AceConfig-3.0"):RegisterOptionsTable(ns.name, function() return self:Table() end)
    -- On retail-engine clients the second return is the Settings category ID needed to open it.
    local _, categoryID = LibStub("AceConfigDialog-3.0"):AddToBlizOptions(ns.name, "Hardcore Challenge Tracker")
    self.categoryID = categoryID
end

function Options:Open()
    if Settings and Settings.OpenToCategory and self.categoryID then
        Settings.OpenToCategory(self.categoryID)
    elseif InterfaceOptionsFrame_OpenToCategory then
        InterfaceOptionsFrame_OpenToCategory("Hardcore Challenge Tracker")
    else
        LibStub("AceConfigDialog-3.0"):Open(ns.name)
    end
end

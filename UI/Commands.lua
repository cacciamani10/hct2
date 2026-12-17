-- Commands.lua
-- /hct slash commands.
local _, ns = ...

local Commands = {}
ns.Commands = Commands

local HELP = {
    { "", "open or close the tracker (the Contest tab creates, joins and starts contests)" },
    { "sync", "share your data and request everyone else's now" },
    { "options", "open the settings panel" },
    { "debug", "toggle debug mode (log to chat, show Lua errors)" },
    { "diag", "write client and API diagnostics to the log" },
    { "record", "start or stop recording game events to the log (for testing how the game reports something)" },
    { "log [n]", "show the last n log lines (default 20)" },
    { "reset", "delete all locally stored contest data" },
}

function Commands:SetDebug(enabled)
    ns.Store.settings.debug = enabled and true or false
    ns.Log.verbose = ns.Store.settings.debug
    if enabled then ns.Compat.SetCVar("scriptErrors", "1") end
    ns.Print("Debug mode %s.", enabled and "|cff40ff40on|r (Lua errors are shown)" or "|cffff4040off|r")
end

StaticPopupDialogs.HCT_CONFIRM_RESET = {
    text = "Delete all locally stored Hardcore Challenge Tracker data?\n\nYou stay in your contest. Your progress is restored from the other players the next time you sync; data only you had is lost.",
    button1 = YES,
    button2 = NO,
    OnAccept = function()
        ns.Store:Reset()
        ns.Player.trackedContest = nil
        ns.Player:UpdateTracking()
        ns.Print("Local data deleted.")
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

local handlers = {
    [""] = function() ns.MainWindow:Toggle() end,
    show = function() ns.MainWindow:Show() end,
    sync = function()
        local ok, reason = ns.Sync:CanSend()
        if not ok then return ns.Print("Cannot sync right now: %s.", reason) end
        ns.Sync:ForceSync()
        ns.Print("Sync started.")
    end,
    options = function() ns.Options:Open() end,
    debug = function() Commands:SetDebug(not ns.Store.settings.debug) end,
    diag = function() ns.Diagnostics:Run() end,
    record = function(arg) ns.Recorder:Toggle(tonumber(arg)) end,
    log = function(arg)
        local n = math.max(1, math.min(tonumber(arg) or 20, 200))
        for _, line in ipairs(ns.Log:Tail(n)) do DEFAULT_CHAT_FRAME:AddMessage(line) end
    end,
    reset = function() StaticPopup_Show("HCT_CONFIRM_RESET") end,
    help = function()
        ns.Print("Commands:")
        for _, entry in ipairs(HELP) do
            DEFAULT_CHAT_FRAME:AddMessage(string.format("  |cffffd100/hct %s|r - %s", entry[1], entry[2]))
        end
    end,
}

function Commands:Run(input)
    local command, arg = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
    command = (command or ""):lower()
    local handler = handlers[command] or handlers.help
    handler(arg)
end

SLASH_HARDCORECHALLENGETRACKER1 = "/hct"
SlashCmdList.HARDCORECHALLENGETRACKER = function(input)
    ns.SafeCall("/hct", Commands.Run, Commands, input)
end

-- Core/Init.lua
-- Creates the addon object and the private namespace every other file shares.
--
-- WoW calls each file listed in the .toc with (addonName, ns), where ns is a table private to this
-- addon. Everything hangs off ns instead of globals, so files never depend on load-order globals and
-- nothing leaks into _G. The only global this addon defines is its SavedVariables.
local addonName, ns = ...

local addon = LibStub("AceAddon-3.0"):NewAddon(addonName, "AceComm-3.0", "AceSerializer-3.0")
ns.addon = addon
ns.name = addonName

local GetMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
ns.version = (GetMetadata and GetMetadata(addonName, "Version")) or "dev"

-- Wire-protocol and storage versions. Bump PROTOCOL when a message changes shape in a way older
-- clients would misread; bump SCHEMA when SavedVariables need a migration (see Data/Store.lua).
ns.PREFIX = "HCTracker" -- AceComm prefix (max 16 chars). Distinct from 1.x's "HCT2Addon" on purpose.
ns.PROTOCOL = 4 -- 4: contest formats (teams, Alliance vs Horde, every player for themselves)
ns.SCHEMA = 3

-- Internal message names published on ns.Events (see Core/Events.lua).
ns.MSG = {
    DATA_CHANGED = "HCT_DATA_CHANGED",       -- (kind, key) the store changed; kind = "user"|"character"|"all"
    IDENTITY_READY = "HCT_IDENTITY_READY",   -- the local player's BattleTag/GUID are known (once)
    TRACKING_STARTED = "HCT_TRACKING_STARTED", -- this character started counting (login in a contest, or joining)
    CONTEST_CHANGED = "HCT_CONTEST_CHANGED",   -- the contest we are in changed: joined, left, members, state
    PRESENCE_CHANGED = "HCT_PRESENCE_CHANGED", -- we heard from a friend or guildmate (contests to join)
    SELF_CHANGED = "HCT_SELF_CHANGED",       -- (kind, key, urgent) one of our own records changed; broadcast it
    PROGRESS_CHANGED = "HCT_PROGRESS_CHANGED", -- (guid) local tracker progress changed; re-check achievements
}

-- Modules (Trackers, Sync, UI, ...) are AceAddon modules so they get OnInitialize/OnEnable, in the
-- order the files load. They register events through ns.Events, which isolates their errors.
function ns:NewModule(name)
    return addon:NewModule(name)
end

function ns:GetModule(name)
    return addon:GetModule(name)
end

function addon:OnInitialize()
    ns.Log:Attach()
    ns.Store:Init()
    ns.Log:Info("Loaded %s %s (toc %s, %s)", addonName, ns.version, tostring(ns.Compat.toc), ns.Compat.flavor)
end

function addon:OnEnable()
    -- AceAddon enables the addon before its modules; wait a frame so every module has registered its
    -- events and subscriptions before identity is announced.
    C_Timer.After(0, function() ns.SafeCall("Player:Resolve", ns.Player.Resolve, ns.Player) end)
    ns.Print("v%s loaded. |cffffd100/hct|r opens the tracker.", ns.version)
end

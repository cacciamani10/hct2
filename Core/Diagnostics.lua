-- Core/Diagnostics.lua
-- /hct diag: probes the client APIs this addon relies on and writes what it finds to the log.
-- After a /reload the results can be read from SavedVariables (python tools/dev.py log), which makes
-- it quick to check behavior on a new client build without stepping through it in game.
local _, ns = ...

local Diagnostics = {}
ns.Diagnostics = Diagnostics

local EVENTS = {
    "PLAYER_LEVEL_UP", "PLAYER_DEAD", "PLAYER_ENTERING_WORLD", "SKILL_LINES_CHANGED", "CHAT_MSG_SKILL",
    "TRADE_SKILL_SHOW", "ENCOUNTER_END", "BOSS_KILL", "CHAT_MSG_COMBAT_XP_GAIN", "CHAT_MSG_LOOT",
    "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED", "COMBAT_LOG_EVENT_UNFILTERED", "QUEST_TURNED_IN", "UPDATE_FACTION",
    "SPELLS_CHANGED", "BAG_UPDATE_DELAYED", "PLAYER_EQUIPMENT_CHANGED", "TIME_PLAYED_MSG", "ENCOUNTER_START",
    "UNIT_SPELLCAST_SENT", "UNIT_SPELLCAST_SUCCEEDED", "PLAYER_REGEN_ENABLED", "PLAYER_MONEY", "MAIL_SHOW",
    "BN_CHAT_MSG_ADDON", "BN_FRIEND_ACCOUNT_ONLINE",
    "MAIL_CLOSED", "TRADE_SHOW", "TRADE_CLOSED", "PLAYER_INTERACTION_MANAGER_FRAME_SHOW",
    "MAP_EXPLORATION_UPDATED",
    -- Not used yet; tell whether more feats could be tracked:
    "DUEL_TO_THE_DEATH_REQUESTED", "DUEL_REQUESTED", "DUEL_FINISHED", "ACHIEVEMENT_EARNED", "CRAFT_SHOW",
    "PET_TRAINING_UPDATE", "UNIT_COMBAT", "PLAYER_REGEN_DISABLED",
}

local GLOBALS = {
    "WOW_PROJECT_ID", "WOW_PROJECT_CAMELOT", "WOW_PROJECT_MAINLINE", "WOW_PROJECT_CLASSIC",
    "LOOT_ITEM_SELF", "LOOT_ITEM_SELF_MULTIPLE", "COMBATLOG_XPGAIN_FIRSTPERSON", "COMBATLOG_XPGAIN_FIRSTPERSON_GROUP",
    "LOOT_ITEM_CREATED_SELF", "LOOT_ITEM_CREATED_SELF_MULTIPLE", "LOOT_ROLL_ROLLED_NEED", "LOOT_ROLL_ROLLED_NEED_ROLE_BONUS",
    "LOOT_ROLL_YOU_WON", "LOOT_ROLL_WON", "YOU",
}

local FUNCTIONS = {
    "issecretvalue", "BNGetInfo", "UnitNameUnmodified", "GetRealmID", "GetNormalizedRealmName",
    "GetProfessions", "GetProfessionInfo", "GetNumSkillLines", "GetSkillLineInfo",
    "C_SkillInfo.GetNumSkillLines", "C_SkillInfo.GetSkillLineInfo", "C_ChatInfo.SendAddonMessage",
    "C_ChatInfo.InChatMessagingLockdown", "C_EventUtils.IsEventValid", "UnitIsInMyGuild",
    "Settings.OpenToCategory", "CombatLogGetCurrentEventInfo", "GetServerTime", "C_Reputation.GetFactionDataByID",
    "C_Reputation.GetNumFactions", "GetFactionInfoByID", "IsPlayerSpell", "IsSpellKnown", "C_Container.GetContainerItemInfo",
    "C_Item.GetItemQualityByID", "RequestTimePlayed", "GetInstanceInfo", "IsFalling", "UnitIsTapDenied",
    "GetMoney", "IsMounted", "UnitOnTaxi", "GetUnitSpeed", "Enum.PlayerInteractionType.MailInfo",
    "C_QuestLog.IsQuestFlaggedCompleted", "C_QuestLog.GetTitleForQuestID", "KEYRING_CONTAINER",
    "BNGetNumFriends", "C_BattleNet.GetFriendAccountInfo", "C_BattleNet.GetFriendNumGameAccounts",
    "C_BattleNet.GetFriendGameAccountInfo", "C_BattleNet.SendGameData", "BNSendGameData", "BNET_CLIENT_WOW",
    -- Not used yet; tell whether more feats could be tracked:
    "GetAchievementInfo", "C_MapExplorationInfo.GetExploredMapTextures", "GetNumCrafts", "GetCraftInfo",
    "GetCraftDisplaySkillLine", "C_DeathRecap.GetRecapEvents", "C_DeathRecap.HasRecapEvents", "GetPetActionInfo",
    "C_QuestLog.GetAllCompletedQuestIDs",
}

-- Looks up "C_Foo.Bar" without triggering any metatable on the way.
local function Resolve(path)
    local value = _G
    for part in path:gmatch("[^%.]+") do
        if type(value) ~= "table" then return nil end
        value = rawget(value, part)
    end
    return value
end

local function Show(value)
    if ns.Compat.IsSecret(value) then return "<secret>" end
    if type(value) == "string" then return string.format("%q", value) end
    return tostring(value)
end

local function Line(fmt, ...)
    ns.Log:Info("[diag] " .. fmt, ...)
end

function Diagnostics:Run()
    local C = ns.Compat
    Line("addon %s protocol %d schema %d", ns.version, ns.PROTOCOL, ns.SCHEMA)
    local version, build, buildDate, toc = GetBuildInfo()
    Line("client %s build %s (%s) toc %s flavor %s", tostring(version), tostring(build), tostring(buildDate), tostring(toc), C.flavor)
    for _, name in ipairs(GLOBALS) do Line("global %s = %s", name, Show(_G[name])) end
    for _, path in ipairs(FUNCTIONS) do Line("api %s: %s", path, type(Resolve(path))) end

    local first, second = UnitName("player")
    Line("UnitName(player) = %s, %s", Show(first), Show(second))
    if UnitNameUnmodified then
        local a, b = UnitNameUnmodified("player")
        Line("UnitNameUnmodified(player) = %s, %s", Show(a), Show(b))
    end
    Line("full name %s, GUID %s, server %s", Show(C.UnitFullName("player")), Show(C.PlayerGUID()), Show(C.ServerID(C.PlayerGUID())))
    Line("GetRealmName %s, GetRealmID %s, normalized %s", Show(GetRealmName()), Show(GetRealmID and GetRealmID()),
        Show(GetNormalizedRealmName and GetNormalizedRealmName()))
    Line("BattleTag %s, faction %s, level %s, class %s, race %s", Show(C.BattleTag()), Show(UnitFactionGroup("player")),
        Show(UnitLevel("player")), Show(select(2, UnitClass("player"))), Show(select(2, UnitRace("player"))))
    Line("guild %s (in guild: %s), chat lockdown %s", Show(C.GuildName()), tostring(IsInGuild()), tostring(C.InChatLockdown()))

    for _, event in ipairs(EVENTS) do Line("event %s valid: %s", event, tostring(C.IsEventValid(event))) end

    if GetProfessions then
        local slots = { GetProfessions() }
        for i = 1, select("#", GetProfessions()) do
            if slots[i] then
                local name, _, rank, maxRank, _, _, skillLine = GetProfessionInfo(slots[i])
                Line("GetProfessionInfo slot %d: %s %s/%s skillLine %s", i, Show(name), Show(rank), Show(maxRank), Show(skillLine))
            end
        end
    end
    if C_SkillInfo and C_SkillInfo.GetNumSkillLines then
        for i = 1, C_SkillInfo.GetNumSkillLines() or 0 do
            local info = C_SkillInfo.GetSkillLineInfo(i)
            if type(info) == "table" and not info.isHeader then
                local fields = {}
                for k, v in pairs(info) do fields[#fields + 1] = k .. "=" .. Show(v) end
                table.sort(fields)
                Line("C_SkillInfo line %d: %s", i, table.concat(fields, " "))
            end
        end
    end
    local ranks = C.GetProfessionRanks()
    local parts = {}
    for _, name in ipairs(ns.Util.SortedKeys(ranks)) do parts[#parts + 1] = name .. "=" .. ranks[name] end
    Line("profession ranks used: %s", #parts > 0 and table.concat(parts, ", ") or "(none)")

    local hp, max = UnitHealth("player"), UnitHealthMax("player")
    Line("health %s/%s (readable now: %s); falling %s; in combat %s", Show(hp), Show(max), tostring(C.Health("player") ~= nil),
        Show(IsFalling and IsFalling()), Show(UnitAffectingCombat("player")))
    Line("server time %s vs local time %s", Show(GetServerTime and GetServerTime()), Show(time()))
    local instanceType, mapID = C.InstanceInfo()
    Line("instance type %s map %s", Show(instanceType), Show(mapID))
    local home = ns.Definitions.homeFactions[UnitFactionGroup("player")] or {}
    local standings = C.FactionStandings(ns.Definitions.factionIDs)
    local homeParts, exalted = {}, 0
    for _, id in ipairs(home) do homeParts[#homeParts + 1] = id .. "=" .. tostring(standings[id]) end
    for _, standing in pairs(standings) do if standing and standing >= 8 then exalted = exalted + 1 end end
    Line("home faction standings %s; exalted factions %d; factions read %d", table.concat(homeParts, " "), exalted, ns.Util.Count(standings))
    Line("items carried or worn (keyring included): %d", #C.OwnedItems())

    -- Exploration: the current zone's revealed pieces against the map data.
    local mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local zoneMap = mapID
    while zoneMap and not ns.MapData.zones[zoneMap] do
        local info = C_Map.GetMapInfo(zoneMap)
        zoneMap = info and info.parentMapID ~= 0 and info.parentMapID or nil
    end
    if zoneMap then
        local revealed, total = ns.ExplorationTracker.Progress(zoneMap)
        local known = {}
        for piece in ns.MapData.zones[zoneMap].pieces:gmatch("[^;]+") do known[piece] = true end
        local unknown = {}
        for piece in pairs(C.ExploredPieces(zoneMap)) do
            if not known[piece] then unknown[#unknown + 1] = piece end
        end
        Line("exploration %s (map %d): %d/%d pieces; revealed pieces missing from the data: %s", ns.MapData.zones[zoneMap].name,
            zoneMap, revealed, total, #unknown > 0 and table.concat(unknown, " ") or "none")
    else
        Line("exploration: current map %s is not in the map data (build %s)", tostring(mapID), ns.MapData.build)
    end
    local numSlots = C_Container and C_Container.GetContainerNumSlots
    if numSlots then
        local ok, keyring = pcall(numSlots, Resolve("KEYRING_CONTAINER") or -2)
        Line("keyring slots: %s", ok and tostring(keyring) or "error")
    end
    for _, questID in ipairs({ 7848, 7761, 9121 }) do
        Line("attunement quest %d: completed %s, title %s", questID, tostring(C.QuestCompleted(questID)), Show(C.QuestTitle(questID)))
    end
    Line("money %s copper; mounted %s; on taxi %s; speed %s", Show(GetMoney()), Show(IsMounted and IsMounted()),
        Show(UnitOnTaxi and UnitOnTaxi("player")), Show(GetUnitSpeed and GetUnitSpeed("player")))
    local achievementInfo = Resolve("GetAchievementInfo")
    if achievementInfo then
        local ok, id, name = pcall(achievementInfo, 776) -- "Explore Elwynn Forest" on retail
        Line("achievement 776: ok=%s id=%s name=%s", tostring(ok), Show(id), Show(name))
    end

    local total, online = 0, 0
    if BNGetNumFriends then total, online = BNGetNumFriends() end
    local friends = ns.Friends:Online()
    local names = {}
    for _, f in ipairs(friends) do
        names[#names + 1] = string.format("%s%s", f.battleTag, ns.Lobby:HasAddon(f.battleTag) and " (addon)" or "")
    end
    Line("Battle.net friends %s total, %s online; in this game: %d %s", tostring(total), tostring(online), #friends,
        #names > 0 and ("- " .. table.concat(names, ", ")) or "")
    local contest = ns.Store:Contest()
    Line("contest %s (%s), host %s, members %d, joinable seen %d", contest and contest.name or "none",
        contest and contest.state or "-", contest and contest.host or "-", contest and ns.Util.Count(contest.members) or 0,
        #ns.Lobby:Joinable())

    Line("identity ready %s eligible %s team %s", tostring(ns.Player.ready), tostring(ns.Player.eligible), tostring(ns.Player:Team()))
    Line("store: %d users, %d characters", ns.Util.Count(ns.Store:Users()), ns.Util.Count(ns.Store:Characters()))

    ns.Print("Diagnostics written to the log. /hct log 60 shows them; /reload saves them to disk.")
end

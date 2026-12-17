-- Trackers/QuestTracker.lua
-- Quests turned in: unique quests (Dedicated Quester), the zones of quests completed before level 20
-- (Zone Hopper), and goal quests such as attunements. Counts only include quests turned in while the
-- addon runs; goal quests are also looked up in the game's completed-quest record on login.
local _, ns = ...

local Tracker = ns:NewModule("QuestTracker")

local ZONE_HOPPER_ZONES, ZONE_HOPPER_LEVEL = 6, 20

function Tracker:OnEnable()
    ns.Events:On("QUEST_TURNED_IN", self, self.OnQuestTurnedIn)
    ns.Events:Subscribe(ns.MSG.TRACKING_STARTED, self, self.CheckCompletedGoals)
end

local function Contains(list, value)
    for _, v in ipairs(list or {}) do
        if v == value then return true end
    end
    return false
end

-- Definitions completed by a quest: criteria.quests (IDs) and/or criteria.questNames (titles).
-- An ID only counts if the quest's title, when the client knows it, is one of the expected titles,
-- so a wrong ID can never award the goal; a matching title counts whatever its ID.
local function Matches(c, questID, title)
    if title and Contains(c.questNames, title) then return true end
    if not Contains(c.quests, questID) then return false end
    return not (title and c.questNames)
end

function Tracker:CheckQuestGoals(questID, title)
    local char = ns.Player:Character()
    if not char then return end
    for _, def in ipairs(ns.Definitions.list) do
        local c = def.criteria
        if c and (c.quests or c.questNames) and not char.completions[def.id] and Matches(c, questID, title) then
            ns.Player:RecordFlag(ns.Achievements.FlagFor(def))
        end
    end
end

-- Goal quests finished before the addon was installed (or while it was off).
function Tracker:CheckCompletedGoals()
    local char = ns.Player:Character()
    if not char then return end
    for _, def in ipairs(ns.Definitions.list) do
        local c = def.criteria
        if c and c.quests and not char.completions[def.id] then
            for _, questID in ipairs(c.quests) do
                if ns.Compat.QuestCompleted(questID) and Matches(c, questID, ns.Compat.QuestTitle(questID)) then
                    ns.Player:RecordFlag(ns.Achievements.FlagFor(def))
                    break
                end
            end
        end
    end
end

function Tracker:OnQuestTurnedIn(_, questID)
    questID = tonumber(ns.Compat.Readable(questID))
    if not questID or not ns.Player:IsTracking() then return end
    local title = ns.Compat.QuestTitle(questID)
    ns.Log:Debug("Quest turned in: %d %s", questID, tostring(title))
    self:CheckQuestGoals(questID, title)
    local progress = ns.Store:Progress(ns.Player.guid)
    if not progress.quests[questID] then
        progress.quests[questID] = true
        ns.Player:AddToCounter("quests", 1)
    end

    if UnitLevel("player") < ZONE_HOPPER_LEVEL then
        local zone = ns.Compat.ReadableString(GetZoneText())
        if zone and not progress.questZones[zone] then
            progress.questZones[zone] = true
            ns.Log:Debug("Quest zones before 20: %d (%s)", ns.Util.Count(progress.questZones), zone)
        end
        if ns.Util.Count(progress.questZones) >= ZONE_HOPPER_ZONES then
            ns.Player:RecordFlag("zoneHopper")
        end
    end
end

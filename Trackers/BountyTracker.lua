-- Trackers/BountyTracker.lua
-- Counters behind the repeatable bounties and counted feats (see Config/Definitions.lua):
--   cloth       cloth looted while it suits the character's level (Cloth Collector)
--   rareLoot    rare or better items looted (Treasure Hunter)
--   kills       kills that award experience (Headhunter)
--   soloElites  yellow elites killed while not in a group (Lone Wolf feat)
--   chests      treasure chests opened (Treasure Seeker)
-- Dungeon counters are kept by Player:RecordDungeonClear; grey kills and near-death escapes by
-- Trackers/StateTracker.lua.
local _, ns = ...

local Tracker = ns:NewModule("BountyTracker")

-- [itemID] = { min level, max level }: cloth only counts while it is "level appropriate".
local CLOTH = {
    [2589] = { 1, 20 },   -- Linen Cloth
    [2592] = { 13, 30 },  -- Wool Cloth
    [4306] = { 25, 40 },  -- Silk Cloth
    [4338] = { 30, 50 },  -- Mageweave Cloth
    [14047] = { 45, 60 }, -- Runecloth
    [14256] = { 55, 60 }, -- Felcloth
}

local RARE = 3
local YELLOW_RANGE = 2 -- a mob within 2 levels of the player shows yellow

-- World objects that count as treasure chests when opened.
local CHEST_NAMES = { "Chest$", "Footlocker$", "Strongbox$", "Coffer$" }

function Tracker:OnEnable()
    self.casts = {} -- [castGUID] = true while an "open a chest" cast is in progress
    ns.Events:On("CHAT_MSG_LOOT", self, self.OnLoot)
    ns.Events:On("CHAT_MSG_COMBAT_XP_GAIN", self, self.OnXPGain)
    ns.Events:On("UNIT_SPELLCAST_SENT", self, self.OnCastSent)
    ns.Events:On("UNIT_SPELLCAST_SUCCEEDED", self, self.OnCastSucceeded)
end

function Tracker:OnLoot(_, text)
    local itemID, quantity, link = ns.ChatParse.SelfLoot(text)
    if not itemID then return end
    local level = UnitLevel("player")
    local range = CLOTH[itemID]
    if range and level >= range[1] and level <= range[2] then
        ns.Player:AddToCounter("cloth", quantity)
    end
    if (ns.Compat.ItemQuality(link, itemID) or 0) >= RARE then
        ns.Player:AddToCounter("rareLoot", quantity)
    end
end

function Tracker:OnXPGain(_, text)
    local mob = ns.ChatParse.KilledMob(text)
    if not mob then return end
    ns.Player:AddToCounter("kills", 1)
    if not IsInGroup() and self:IsYellowEliteTarget(mob) then
        ns.Player:AddToCounter("soloElites", 1)
    end
end

-- After a kill the dead mob is usually still targeted, so its details can be read.
function Tracker:IsYellowEliteTarget(mob)
    if ns.Compat.ReadableString(UnitName("target")) ~= mob then return false end
    local classification = ns.Compat.Readable(UnitClassification("target"))
    if classification ~= "elite" and classification ~= "rareelite" then return false end
    local level = tonumber(ns.Compat.Readable(UnitLevel("target")))
    return level ~= nil and level > 0 and math.abs(level - UnitLevel("player")) <= YELLOW_RANGE
end

local function IsChest(name)
    name = ns.Compat.ReadableString(name)
    if not name then return false end
    for _, pattern in ipairs(CHEST_NAMES) do
        if name:match(pattern) then return true end
    end
    return false
end

-- UNIT_SPELLCAST_SENT names the object being opened; the count waits for the cast to succeed.
function Tracker:OnCastSent(_, unit, target, castGUID)
    if unit == "player" and castGUID and IsChest(target) then
        self.casts[castGUID] = true
    end
end

function Tracker:OnCastSucceeded(_, unit, castGUID)
    if unit ~= "player" or not castGUID or not self.casts[castGUID] then return end
    self.casts = {}
    ns.Player:AddToCounter("chests", 1)
end

-- Core/Compat.lua
-- Client detection and API shims. This is the only file that should know which WoW client is running.
--
-- WoW: Forever (codename "Camelot", Interface 16xxx) is a fork of the *retail* client running
-- vanilla content. Compared with Classic Era (Interface 11xxx), on Forever:
--   * WOW_PROJECT_ID == WOW_PROJECT_CAMELOT (from build 1.60.1.70170; earlier builds said MAINLINE).
--   * Realms have no name: GetRealmName() returns "" and GetRealmID() returns 0.
--   * Characters have surnames. UnitName(unit) returns first name and surname, and the game writes
--     players as "First Surname" (addon-message senders, whisper targets). First names are not
--     unique, so this addon identifies characters by GUID.
--   * Retail's addon restrictions apply: COMBAT_LOG_EVENT_UNFILTERED is unavailable, and some values
--     (chat text in instances, for example) can be "secret" and must not be compared or stored.
--   * Professions use the retail API (GetProfessions/GetProfessionInfo, C_SkillInfo); the global
--     GetSkillLineInfo of Classic Era does not exist.
local _, ns = ...

local Compat = {}
ns.Compat = Compat

local _, _, _, toc = GetBuildInfo()
Compat.toc = tonumber(toc) or 0

Compat.isForever = (WOW_PROJECT_CAMELOT ~= nil and WOW_PROJECT_ID == WOW_PROJECT_CAMELOT)
    or (Compat.toc >= 16000 and Compat.toc < 20000)
Compat.isClassicEra = not Compat.isForever and Compat.toc < 20000
Compat.flavor = Compat.isForever and "forever" or (Compat.isClassicEra and "classic-era" or "other")

---------------------------------------------------------------------------------------------------
-- Secret values
---------------------------------------------------------------------------------------------------

-- True if the client handed us a restricted ("secret") value, which errors on comparison or
-- arithmetic. Only retail-engine clients have them.
function Compat.IsSecret(value)
    return issecretvalue ~= nil and issecretvalue(value) == true
end

-- The value itself, or nil if it is secret, so callers can treat it as "unknown".
function Compat.Readable(value)
    if Compat.IsSecret(value) then return nil end
    return value
end

-- A usable non-empty string, or nil.
local function ReadableString(value)
    if type(value) ~= "string" or Compat.IsSecret(value) or value == "" then return nil end
    return value
end
Compat.ReadableString = ReadableString

---------------------------------------------------------------------------------------------------
-- Identity
---------------------------------------------------------------------------------------------------

local function SurnameSeparator()
    local consts = Constants and Constants.CharacterNameSeparatorConsts
    local sep = consts and consts.CHARACTERNAME_SURNAME_SEPARATOR
    return ReadableString(sep) or " "
end

-- "First Surname" on Forever (how the game addresses players there), "Name" elsewhere.
-- Handles both shapes Forever builds have returned for the player: (first, surname) and
-- ("First Surname", nil).
function Compat.UnitFullName(unit)
    local first, second = (UnitNameUnmodified or UnitName)(unit)
    first = ReadableString(first)
    if not first or first == UNKNOWNOBJECT then return nil end
    second = ReadableString(second)
    if Compat.isForever and second and not first:find(" ", 1, true) then
        return first .. SurnameSeparator() .. second
    end
    return first
end

function Compat.PlayerGUID()
    return ReadableString(UnitGUID("player"))
end

-- Remote appearances aren't synced. Use the client's cached portrait variant when available.
function Compat.PortraitSex(guid)
    if guid == Compat.PlayerGUID() and UnitSex then return Compat.Readable(UnitSex("player")) end
    if guid and GetPlayerInfoByGUID then
        local ok, _, _, _, _, sex = pcall(GetPlayerInfoByGUID, guid)
        if ok then return Compat.Readable(sex) end
    end
end

-- The server segment of a player GUID ("Player-<server>-<id>"), which on Forever stands in for the
-- realm. Used for display and diagnostics only.
function Compat.ServerID(guid)
    return type(guid) == "string" and guid:match("^Player%-(%d+)%-") or nil
end

-- The realm's name, or nil when the client has none (Forever).
function Compat.RealmName()
    return ReadableString(GetRealmName and GetRealmName())
end

-- "Name#1234", or nil while Battle.net hasn't answered yet (early in loading, or when offline).
function Compat.BattleTag()
    if not BNGetInfo then return nil end
    local _, battleTag = BNGetInfo()
    battleTag = ReadableString(battleTag)
    return battleTag and battleTag:match("^(%S+#%d+)$") or nil
end

function Compat.GuildName()
    if not IsInGuild() then return nil end
    return ReadableString((GetGuildInfo("player")))
end

---------------------------------------------------------------------------------------------------
-- Professions
---------------------------------------------------------------------------------------------------

-- Canonical (enUS) profession names by their classic skill line IDs. Forever's GetProfessionInfo
-- reports different skill line IDs, so lookups fall back to the profession's name.
Compat.PROFESSION_BY_SKILL_LINE = {
    [171] = "Alchemy", [164] = "Blacksmithing", [185] = "Cooking", [333] = "Enchanting",
    [202] = "Engineering", [129] = "First Aid", [356] = "Fishing", [182] = "Herbalism",
    [165] = "Leatherworking", [186] = "Mining", [393] = "Skinning", [197] = "Tailoring",
}
local PROFESSION_BY_NAME = {}
for _, name in pairs(Compat.PROFESSION_BY_SKILL_LINE) do PROFESSION_BY_NAME[name:lower()] = name end

local function CanonicalProfession(name, skillLine)
    name = ReadableString(name)
    local byName = name and PROFESSION_BY_NAME[name:lower()]
    if byName then return byName end
    skillLine = Compat.Readable(skillLine)
    return skillLine and Compat.PROFESSION_BY_SKILL_LINE[skillLine] or nil
end

local function Pack(...)
    return { ... }, select("#", ...)
end

local function Keep(ranks, name, rank)
    rank = tonumber(Compat.Readable(rank))
    if name and rank and rank > (ranks[name] or -1) then ranks[name] = rank end
end

-- Returns { ["Alchemy"] = 150, ... } with the character's base rank in every known profession.
-- Every API that exists on this client is consulted; the highest rank seen wins.
function Compat.GetProfessionRanks()
    local ranks = {}

    -- Retail API (Forever). GetProfessions leaves nil gaps for empty slots: walk every return.
    if GetProfessions and GetProfessionInfo then
        local slots, count = Pack(GetProfessions())
        for i = 1, count do
            local index = slots[i]
            if index then
                local name, _, rank, _, _, _, skillLine = GetProfessionInfo(index)
                Keep(ranks, CanonicalProfession(name, skillLine), rank)
            end
        end
    end

    -- C_SkillInfo lists every skill line (secondary professions included).
    if C_SkillInfo and C_SkillInfo.GetNumSkillLines and C_SkillInfo.GetSkillLineInfo then
        for i = 1, C_SkillInfo.GetNumSkillLines() or 0 do
            local info = C_SkillInfo.GetSkillLineInfo(i)
            if type(info) == "table" and not info.isHeader then
                local name = info.skillName or info.name or info.skillLineName
                Keep(ranks, CanonicalProfession(name, info.skillID or info.skillLineID), info.rank or info.skillRank)
            end
        end
    end

    -- Classic Era API.
    if GetNumSkillLines and GetSkillLineInfo then
        for i = 1, GetNumSkillLines() or 0 do
            local name, isHeader, _, rank = GetSkillLineInfo(i)
            if not isHeader then Keep(ranks, CanonicalProfession(name), rank) end
        end
    end

    return ranks
end

---------------------------------------------------------------------------------------------------
-- Items
---------------------------------------------------------------------------------------------------

local QUALITY_BY_COLOR = {
    ["9d9d9d"] = 0, ["ffffff"] = 1, ["1eff00"] = 2, ["0070dd"] = 3, ["a335ee"] = 4, ["ff8000"] = 5,
}

-- Quality (0 poor ... 5 legendary) of an item from its ID or chat link, or nil if unknown.
function Compat.ItemQuality(link, itemID)
    if itemID and C_Item and C_Item.GetItemQualityByID then
        local quality = Compat.Readable(C_Item.GetItemQualityByID(itemID))
        if quality then return quality end
    end
    link = ReadableString(link)
    if not link then return nil end
    local token = link:match("|cnIQ(%d):") -- retail-style quality color token
    if token then return tonumber(token) end
    local hex = link:match("|cff(%x%x%x%x%x%x)")
    return hex and QUALITY_BY_COLOR[hex:lower()] or nil
end

-- "Linen Cloth" from "|cff...|Hitem:2589:...|h[Linen Cloth]|h|r".
function Compat.ItemNameFromLink(link)
    link = ReadableString(link)
    return link and link:match("|h%[(.-)%]|h") or nil
end

-- Every item the player carries or wears: { { id = itemID, name = name }, ... }.
function Compat.OwnedItems()
    local items = {}
    local function Add(itemID, link)
        itemID = tonumber(Compat.Readable(itemID)) or (link and tonumber(link:match("|Hitem:(%d+)")))
        if itemID then items[#items + 1] = { id = itemID, name = Compat.ItemNameFromLink(link) } end
    end
    local numSlots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
    local slotInfo = C_Container and C_Container.GetContainerItemInfo
    local bags = {}
    for bag = 0, (NUM_BAG_SLOTS or 4) do bags[#bags + 1] = bag end
    bags[#bags + 1] = KEYRING_CONTAINER or -2 -- keys live on the keyring
    for _, bag in ipairs(bags) do
        local ok, slots = pcall(numSlots or function() return 0 end, bag)
        for slot = 1, (ok and tonumber(slots)) or 0 do
            if slotInfo then
                local info = slotInfo(bag, slot)
                if type(info) == "table" then Add(info.itemID, info.hyperlink) end
            elseif GetContainerItemLink then
                Add(nil, GetContainerItemLink(bag, slot))
            end
        end
    end
    for slot = 1, 19 do
        local link = GetInventoryItemLink("player", slot)
        if link then Add(GetInventoryItemID and GetInventoryItemID("player", slot), link) end
    end
    return items
end

---------------------------------------------------------------------------------------------------
-- Spells, reputation, instances, health
---------------------------------------------------------------------------------------------------

function Compat.KnowsSpell(spellID)
    if IsPlayerSpell and Compat.Readable(IsPlayerSpell(spellID)) then return true end
    if IsSpellKnown and Compat.Readable(IsSpellKnown(spellID)) then return true end
    return false
end

-- Whether the character has ever completed a quest (the game's own record, so it covers quests done
-- before the addon was installed).
function Compat.QuestCompleted(questID)
    local f = (C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted) or IsQuestFlaggedCompleted
    return f ~= nil and Compat.Readable(f(questID)) == true
end

function Compat.QuestTitle(questID)
    local f = C_QuestLog and C_QuestLog.GetTitleForQuestID
    return f and ReadableString(f(questID)) or nil
end

-- Standing with a faction: 1 Hated ... 4 Neutral, 5 Friendly, 6 Honored, 7 Revered, 8 Exalted.
function Compat.FactionStanding(factionID)
    if C_Reputation and C_Reputation.GetFactionDataByID then
        local data = C_Reputation.GetFactionDataByID(factionID)
        return type(data) == "table" and tonumber(Compat.Readable(data.reaction)) or nil
    end
    if GetFactionInfoByID then
        local _, _, standing = GetFactionInfoByID(factionID)
        return tonumber(Compat.Readable(standing))
    end
end

-- { [factionID] = standing } for every faction the reputation list shows, plus `extraIDs`
-- (collapsed headers hide their factions from the list, so known IDs are asked for directly).
function Compat.FactionStandings(extraIDs)
    local standings = {}
    if C_Reputation and C_Reputation.GetNumFactions and C_Reputation.GetFactionDataByIndex then
        for i = 1, C_Reputation.GetNumFactions() or 0 do
            local data = C_Reputation.GetFactionDataByIndex(i)
            if type(data) == "table" and not data.isHeader and data.factionID then
                standings[data.factionID] = tonumber(Compat.Readable(data.reaction))
            end
        end
    elseif GetNumFactions and GetFactionInfo then
        for i = 1, GetNumFactions() or 0 do
            local _, _, standing, _, _, _, _, _, isHeader, _, _, _, _, factionID = GetFactionInfo(i)
            if not isHeader and factionID then standings[factionID] = tonumber(Compat.Readable(standing)) end
        end
    end
    for _, id in ipairs(extraIDs or {}) do
        if standings[id] == nil then standings[id] = Compat.FactionStanding(id) end
    end
    return standings
end

-- The pieces of a map the character has revealed, as a set of "offsetX,offsetY" keys.
function Compat.ExploredPieces(uiMapID)
    local explored = {}
    local f = C_MapExplorationInfo and C_MapExplorationInfo.GetExploredMapTextures
    local list = f and f(uiMapID)
    for _, info in ipairs(type(list) == "table" and list or {}) do
        local x, y = Compat.Readable(info.offsetX), Compat.Readable(info.offsetY)
        if x and y then explored[x .. "," .. y] = true end
    end
    return explored
end

-- Instance type ("party", "raid", "none", ...) and the instance's map ID.
function Compat.InstanceInfo()
    local _, instanceType, _, _, _, _, _, mapID = GetInstanceInfo()
    return Compat.Readable(instanceType), tonumber(Compat.Readable(mapID))
end

-- Current and maximum health of a unit, or nil when the client hides them.
function Compat.Health(unit)
    local hp, max = Compat.Readable(UnitHealth(unit)), Compat.Readable(UnitHealthMax(unit))
    if type(hp) ~= "number" or type(max) ~= "number" or max <= 0 then return nil end
    return hp, max
end

---------------------------------------------------------------------------------------------------
-- Drawing (the custom-drawn parts of the window: UI/Skin.lua)
---------------------------------------------------------------------------------------------------

-- The template frames with SetBackdrop need on retail-engine clients (Forever, Classic Era 1.13+).
function Compat.BackdropTemplate()
    return BackdropTemplateMixin and "BackdropTemplate" or nil
end

-- The client's standard font (it follows the game's language).
function Compat.BodyFont()
    local path = GameFontNormal and GameFontNormal:GetFont()
    return ReadableString(path) or "Fonts\\FRIZQT__.TTF"
end

-- Morpheus, the game's title lettering, for languages it has letters for (the _CYR file has Latin
-- and Cyrillic; LibSharedMedia uses it on these clients too). Other languages get the standard font.
local MORPHEUS_LOCALES = {
    enUS = true, enGB = true, deDE = true, frFR = true, esES = true, esMX = true, itIT = true,
    ptBR = true, ruRU = true,
}
function Compat.TitleFont()
    if MORPHEUS_LOCALES[GetLocale and GetLocale() or "enUS"] then return "Fonts\\MORPHEUS_CYR.TTF" end
    return Compat.BodyFont()
end

-- A two-color gradient on a texture. Retail-engine clients take color objects; older ones took
-- numbers (SetGradientAlpha).
function Compat.SetGradient(texture, orientation, r1, g1, b1, a1, r2, g2, b2, a2)
    texture:SetTexture("Interface\\Buttons\\WHITE8X8")
    if CreateColor and pcall(texture.SetGradient, texture, orientation,
        CreateColor(r1, g1, b1, a1), CreateColor(r2, g2, b2, a2)) then
        return
    end
    if texture.SetGradientAlpha then
        texture:SetGradientAlpha(orientation, r1, g1, b1, a1, r2, g2, b2, a2)
        return
    end
    texture:SetVertexColor((r1 + r2) / 2, (g1 + g2) / 2, (b1 + b2) / 2, (a1 + a2) / 2)
end

-- Clips a texture to a circle (portraits, emblems). Without mask support it stays square.
function Compat.MaskCircle(owner, texture)
    if not (owner.CreateMaskTexture and texture.AddMaskTexture) then return end
    local mask = owner:CreateMaskTexture()
    mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(texture)
    texture:AddMaskTexture(mask)
end

local CLASS_ICONS = "Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES"

-- Shows a class's icon (classFile such as "WARRIOR"), or a question mark for an unknown class.
function Compat.SetClassIcon(texture, classFile)
    local coords = CLASS_ICON_TCOORDS and classFile and CLASS_ICON_TCOORDS[classFile]
    if coords then
        texture:SetTexture(CLASS_ICONS)
        texture:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
    else
        texture:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
        texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
end

-- The smallest (and largest) size a resizable frame may be dragged to.
function Compat.SetResizeBounds(frame, minWidth, minHeight, maxWidth, maxHeight)
    if frame.SetResizeBounds then
        if maxWidth then
            frame:SetResizeBounds(minWidth, minHeight, maxWidth, maxHeight)
        else
            frame:SetResizeBounds(minWidth, minHeight)
        end
    elseif frame.SetMinResize then
        frame:SetMinResize(minWidth, minHeight)
        if maxWidth and frame.SetMaxResize then frame:SetMaxResize(maxWidth, maxHeight) end
    end
end

---------------------------------------------------------------------------------------------------
-- Misc
---------------------------------------------------------------------------------------------------

-- Seconds since the epoch by the realm's clock. Timestamps compared between players (who finished a
-- feat first) must not depend on each player's PC clock.
function Compat.Now()
    if GetServerTime then
        local now = Compat.Readable(GetServerTime())
        if type(now) == "number" and now > 0 then return now end
    end
    return time()
end

-- True while the client refuses addon/chat messages (retail-engine encounter lockdown).
function Compat.InChatLockdown()
    local f = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
    if not f then return false end
    local ok, locked = pcall(f)
    return ok and Compat.Readable(locked) == true
end

function Compat.IsEventValid(event)
    if C_EventUtils and C_EventUtils.IsEventValid then
        return C_EventUtils.IsEventValid(event)
    end
    return true
end

function Compat.SetCVar(name, value)
    if C_CVar and C_CVar.SetCVar then return C_CVar.SetCVar(name, value) end
    if SetCVar then return SetCVar(name, value) end
end

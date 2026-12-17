-- Config/Definitions.lua
-- Everything a character can earn points for, as data. Criteria are structured, so the engine in
-- Data/Achievements.lua never parses description text.
--
-- IDs are permanent: they are stored in SavedVariables and sent between players. Never renumber an
-- entry; retire it and add a new ID instead. Ranges: achievements 1-499, feats 500-799,
-- bounties 800-899.
--
-- Criteria types:
--   { type = "level", level = n }                          character level >= n
--   { type = "profession", profession = "Alchemy", rank = n } base skill >= n (canonical enUS name)
--   { type = "dungeon", dungeon = "<key>" }                 final boss of that dungeon killed
--   { type = "counter", counter = "<name>", every = n }     bounty: points x floor(counter / n)
--   flag / count / item / spell                             feats: see FEAT_CRITERIA below
-- An entry without criteria is listed in the UI but not tracked automatically.
local _, ns = ...

local Defs = {
    list = {},  -- every definition, in display order
    byId = {},
}
ns.Definitions = Defs

Defs.KIND = { ACHIEVEMENT = "achievement", FEAT = "feat", BOUNTY = "bounty" }

Defs.categories = {
    { key = "level", name = "Level Checkpoints", kind = Defs.KIND.ACHIEVEMENT },
    { key = "profession", name = "Profession Mastery", kind = Defs.KIND.ACHIEVEMENT },
    { key = "dungeon", name = "Dungeon Clears", kind = Defs.KIND.ACHIEVEMENT },
    { key = "raid", name = "Raid Bosses", kind = Defs.KIND.ACHIEVEMENT },
    { key = "attunement", name = "Attunements", kind = Defs.KIND.ACHIEVEMENT },
    { key = "milestone", name = "Milestones", kind = Defs.KIND.ACHIEVEMENT },
    { key = "feat", name = "Feats", kind = Defs.KIND.FEAT },
    { key = "bounty", name = "Bounties", kind = Defs.KIND.BOUNTY },
}
Defs.categoryByKey = {}
for _, c in ipairs(Defs.categories) do Defs.categoryByKey[c.key] = c end

local function Add(def)
    assert(not Defs.byId[def.id], "duplicate definition id " .. def.id)
    def.kind = Defs.categoryByKey[def.category].kind
    Defs.list[#Defs.list + 1] = def
    Defs.byId[def.id] = def
end

---------------------------------------------------------------------------------------------------
-- Dungeons: final bosses, matched against ENCOUNTER_END / BOSS_KILL names and kill messages.
---------------------------------------------------------------------------------------------------

-- points by difficulty: 1 for levels ~15-30, 2 for ~25-45, 3 for ~40-55, 5 for level 55-60 content.
Defs.dungeons = {
    { key = "rfc", name = "Ragefire Chasm", points = 1, bosses = { "Bazzalan" } },
    { key = "wc", name = "Wailing Caverns", points = 1, bosses = { "Mutanus the Devourer" } },
    { key = "dm", name = "The Deadmines", points = 1, bosses = { "Edwin VanCleef" } },
    { key = "sfk", name = "Shadowfang Keep", points = 1, bosses = { "Archmage Arugal" } },
    { key = "bfd", name = "Blackfathom Deeps", points = 1, bosses = { "Aku'mai" } },
    { key = "stocks", name = "The Stockade", points = 1, bosses = { "Bazil Thredd" } },
    { key = "gnomer", name = "Gnomeregan", points = 2, bosses = { "Mekgineer Thermaplugg" } },
    { key = "rfk", name = "Razorfen Kraul", points = 2, bosses = { "Charlga Razorflank" } },
    { key = "smgy", name = "Scarlet Monastery: Graveyard", points = 2, bosses = { "Bloodmage Thalnos" } },
    { key = "smlib", name = "Scarlet Monastery: Library", points = 2, bosses = { "Arcanist Doan" } },
    { key = "smarm", name = "Scarlet Monastery: Armory", points = 2, bosses = { "Herod" } },
    { key = "smcath", name = "Scarlet Monastery: Cathedral", points = 2, bosses = { "High Inquisitor Whitemane" } },
    { key = "rfd", name = "Razorfen Downs", points = 2, bosses = { "Amnennar the Coldbringer" } },
    { key = "ulda", name = "Uldaman", points = 3, bosses = { "Archaedas" } },
    { key = "zf", name = "Zul'Farrak", points = 3, bosses = { "Chief Ukorz Sandscalp" } },
    { key = "mara", name = "Maraudon", points = 3, bosses = { "Princess Theradras" } },
    { key = "st", name = "Temple of Atal'Hakkar", points = 3, bosses = { "Shade of Eranikus" } },
    { key = "brd", name = "Blackrock Depths", points = 5, bosses = { "Emperor Dagran Thaurissan" } },
    { key = "lbrs", name = "Lower Blackrock Spire", points = 5, bosses = { "Overlord Wyrmthalak" } },
    { key = "ubrs", name = "Upper Blackrock Spire", points = 5, bosses = { "General Drakkisath" } },
    { key = "dme", name = "Dire Maul: East", points = 5, bosses = { "Alzzin the Wildshaper" } },
    { key = "dmw", name = "Dire Maul: West", points = 5, bosses = { "Prince Tortheldrin" } },
    { key = "dmn", name = "Dire Maul: North", points = 5, bosses = { "King Gordok" } },
    { key = "scholo", name = "Scholomance", points = 5, bosses = { "Darkmaster Gandling" } },
    { key = "strat", name = "Stratholme", points = 5, bosses = { "Baron Rivendare" } },
}
Defs.dungeonByKey = {}
Defs.dungeonByBoss = {} -- [boss name] = dungeon
for _, d in ipairs(Defs.dungeons) do
    Defs.dungeonByKey[d.key] = d
    for _, boss in ipairs(d.bosses) do Defs.dungeonByBoss[boss] = d end
end

-- Raids: every boss is an achievement. Bosses are listed as { encounter name, encounter ID }, matched
-- on either (DungeonEncounter IDs of the vanilla raids). The last boss is the end boss and is worth
-- `endPoints`; the others `points`. idBase + position gives each boss its permanent ID.
Defs.raids = {
    { key = "mc", name = "Molten Core", idBase = 100, points = 3, endPoints = 8, bosses = {
        { "Lucifron", 663 }, { "Magmadar", 664 }, { "Gehennas", 665 }, { "Garr", 666 }, { "Shazzrah", 667 },
        { "Baron Geddon", 668 }, { "Sulfuron Harbinger", 669 }, { "Golemagg the Incinerator", 670 },
        { "Majordomo Executus", 671 }, { "Ragnaros", 672 } } },
    { key = "ony", name = "Onyxia's Lair", idBase = 110, points = 8, endPoints = 8, bosses = { { "Onyxia", 1084 } } },
    { key = "bwl", name = "Blackwing Lair", idBase = 120, points = 4, endPoints = 10, bosses = {
        { "Razorgore the Untamed", 610 }, { "Vaelastrasz the Corrupt", 611 }, { "Broodlord Lashlayer", 612 },
        { "Firemaw", 613 }, { "Ebonroc", 614 }, { "Flamegor", 615 }, { "Chromaggus", 616 }, { "Nefarian", 617 } } },
    { key = "zg", name = "Zul'Gurub", idBase = 130, points = 2, endPoints = 5, bosses = {
        { "High Priestess Jeklik", 785 }, { "High Priest Venoxis", 784 }, { "High Priestess Mar'li", 786 },
        { "Bloodlord Mandokir", 787 }, { "Edge of Madness", 788 }, { "High Priest Thekal", 789 },
        { "Gahz'ranka", 790 }, { "High Priestess Arlokk", 791 }, { "Jin'do the Hexxer", 792 }, { "Hakkar", 793 } } },
    { key = "aq20", name = "Ruins of Ahn'Qiraj", idBase = 140, points = 2, endPoints = 5, bosses = {
        { "Kurinnaxx", 718 }, { "General Rajaxx", 719 }, { "Moam", 720 }, { "Buru the Gorger", 721 },
        { "Ayamiss the Hunter", 722 }, { "Ossirian the Unscarred", 723 } } },
    { key = "aq40", name = "Temple of Ahn'Qiraj", idBase = 150, points = 5, endPoints = 12, bosses = {
        { "The Prophet Skeram", 709 }, { "Silithid Royalty", 710 }, { "Battleguard Sartura", 711 },
        { "Fankriss the Unyielding", 712 }, { "Viscidus", 713 }, { "Princess Huhuran", 714 },
        { "Twin Emperors", 715 }, { "Ouro", 716 }, { "C'Thun", 717 } } },
    { key = "naxx", name = "Naxxramas", idBase = 160, points = 6, endPoints = 15, bosses = {
        { "Anub'Rekhan", 1107 }, { "Grand Widow Faerlina", 1110 }, { "Maexxna", 1116 },
        { "Noth the Plaguebringer", 1117 }, { "Heigan the Unclean", 1112 }, { "Loatheb", 1115 },
        { "Instructor Razuvious", 1113 }, { "Gothik the Harvester", 1109 }, { "The Four Horsemen", 1121 },
        { "Patchwerk", 1118 }, { "Grobbulus", 1111 }, { "Gluth", 1108 }, { "Thaddius", 1120 },
        { "Sapphiron", 1119 }, { "Kel'Thuzad", 1114 } } },
}

---------------------------------------------------------------------------------------------------
-- Achievements (once per character; halved on death)
---------------------------------------------------------------------------------------------------

-- Back-loaded: the hardest levels to reach (and survive) are worth the most.
local CHECKPOINTS = { { 10, 5 }, { 20, 10 }, { 30, 20 }, { 40, 35 }, { 50, 50 }, { 60, 80 } }
for i, checkpoint in ipairs(CHECKPOINTS) do
    local level = checkpoint[1]
    Add({
        id = i, category = "level", points = checkpoint[2],
        name = string.format("Level %d Reached", level),
        description = string.format("Reach level %d on your character", level),
        criteria = { type = "level", level = level },
    })
end

local TIERS = { { "Apprentice", 75 }, { "Journeyman", 150 }, { "Expert", 225 }, { "Artisan", 300 } }

local function Profession(profession, title, ids, points)
    for i, tier in ipairs(TIERS) do
        Add({
            id = ids[i], category = "profession", points = points[i],
            name = tier[1] .. " " .. title,
            description = string.format("Reach skill %d in %s", tier[2], profession),
            criteria = { type = "profession", profession = profession, rank = tier[2] },
        })
    end
end

-- Crafting professions: 1/2/3/4 points. Gathering and secondary professions are worth less.
Profession("Alchemy", "Alchemist", { 7, 8, 9, 10 }, { 1, 2, 3, 4 })
Profession("Blacksmithing", "Blacksmith", { 11, 12, 13, 14 }, { 1, 2, 3, 4 })
Profession("Enchanting", "Enchanting", { 15, 16, 17, 18 }, { 1, 2, 3, 4 })
Profession("Engineering", "Engineering", { 19, 20, 21, 22 }, { 1, 2, 3, 4 })
Profession("Leatherworking", "Leatherworking", { 76, 77, 78, 79 }, { 1, 2, 3, 4 })
Profession("Tailoring", "Tailor", { 23, 24, 25, 26 }, { 1, 2, 3, 4 })
Profession("Herbalism", "Herbalism", { 27, 28, 29, 30 }, { 1, 1, 1, 2 })
Profession("Skinning", "Skinning", { 31, 32, 33, 34 }, { 1, 1, 1, 2 })
Profession("Mining", "Mining", { 35, 36, 37, 38 }, { 1, 1, 1, 2 })
Profession("Cooking", "Cooking", { 39, 40, 41, 42 }, { 1, 1, 2, 2 })
Profession("First Aid", "First Aid", { 43, 44, 45, 46 }, { 1, 1, 2, 2 })
Profession("Fishing", "Fishing", { 47, 48, 49, 50 }, { 1, 1, 2, 2 })

for i, dungeon in ipairs(Defs.dungeons) do
    Add({
        id = 50 + i, category = "dungeon", points = dungeon.points,
        name = dungeon.name,
        description = string.format("Defeat %s in %s", dungeon.bosses[1], dungeon.name),
        criteria = { type = "dungeon", dungeon = dungeon.key },
    })
end

Defs.raidBossByName, Defs.raidBossByEncounter = {}, {}
for _, raid in ipairs(Defs.raids) do
    for i, boss in ipairs(raid.bosses) do
        local isEnd = i == #raid.bosses
        local def = {
            id = raid.idBase + i - 1, category = "raid", raid = raid.key,
            points = isEnd and raid.endPoints or raid.points,
            name = boss[1],
            description = string.format("Defeat %s in %s%s", boss[1], raid.name, isEnd and " (end boss)" or ""),
            criteria = { type = "raid" },
        }
        Add(def)
        Defs.raidBossByName[boss[1]] = def
        Defs.raidBossByEncounter[boss[2]] = def
    end
end

-- Attunements: the quest chains and keys that open raids and late dungeons. Done when the character
-- holds the key item (bags, keyring or equipped) or has completed the quest, matched by quest ID or
-- by title. Completions from before the addon was installed are found on login.
local ATTUNEMENTS = {
    { 200, "Attuned: Molten Core", "Complete Attunement to the Core (a Core Fragment from Blackrock Depths)", 3,
        { quests = { 7848 }, questNames = { "Attunement to the Core" } } },
    { 201, "Attuned: Onyxia's Lair", "Obtain the Drakefire Amulet", 10,
        { items = { 16309 }, names = { "Drakefire Amulet" } } },
    { 202, "Attuned: Blackwing Lair", "Complete Blackhand's Command (touch the orb in Upper Blackrock Spire)", 5,
        { quests = { 7761 }, questNames = { "Blackhand's Command" } } },
    { 203, "Key: Upper Blackrock Spire", "Forge the Seal of Ascension", 5,
        { items = { 12344 }, names = { "Seal of Ascension" } } },
    { 204, "Key: Scholomance", "Obtain the Skeleton Key", 5,
        { items = { 13704 }, names = { "Skeleton Key" } } },
    { 205, "Key: Stratholme", "Obtain the Key to the City", 3,
        { items = { 12382 }, names = { "Key to the City" } } },
    { 206, "Key: Dire Maul", "Obtain the Crescent Key", 3,
        { items = { 18249 }, names = { "Crescent Key" } } },
    { 207, "Attuned: Naxxramas", "Complete The Dread Citadel - Naxxramas (Argent Dawn)", 10,
        { quests = { 9121, 9122, 9123 }, questNames = { "The Dread Citadel - Naxxramas" } } },
}
for _, a in ipairs(ATTUNEMENTS) do
    local criteria = a[5]
    criteria.type = "attunement"
    Add({ id = a[1], category = "attunement", name = a[2], description = a[3], points = a[4], criteria = criteria })
end

-- Milestones: gold earned (not gold held, so mailing gold to an alt earns nothing) and mounts.
local GOLD = { { 80, 10, 1 }, { 81, 50, 2 }, { 82, 100, 3 }, { 83, 250, 5 }, { 84, 500, 8 }, { 85, 1000, 12 } }
for _, g in ipairs(GOLD) do
    Add({
        id = g[1], category = "milestone", points = g[3],
        name = string.format("%d Gold Earned", g[2]),
        description = string.format("Earn %d gold in total (mail and trades don't count)", g[2]),
        criteria = { type = "money", gold = g[2] },
    })
end
Add({ id = 86, category = "milestone", points = 5, name = "First Mount", description = "Ride your first mount",
    criteria = { type = "flag", flag = "mounted" } })
Add({ id = 87, category = "milestone", points = 15, name = "Epic Mount", description = "Ride an epic (100% speed) mount",
    criteria = { type = "flag", flag = "epicMount" } })

---------------------------------------------------------------------------------------------------
-- Feats (only the first character in the contest to complete one scores it; never halved)
---------------------------------------------------------------------------------------------------

local FEATS = {
    { 500, "Ear Collector", "Win a duel to the death (Players minimum level 15)", 10 },
    { 501, "Speedrunner", "Reach level 20 in under 15 hours of playtime", 6 },
    { 502, "Dangerous Diplomacy", "Discover an enemy faction capital", 5 },
    { 503, "Spin to Win", "Bind the spirits of wind to create a powerful Whirlwind Weapon while Level 32 or below (Warrior Only).", 10 },
    { 504, "Lone Wolf", "Defeat 10 yellow elite mobs while solo", 7 },
    { 505, "Dungeoneer of Legend", "Clear a dungeon within 5 levels of your character solo", 10 },
    { 506, "Champion of the Light", "Obtain the warhammer \"Verigan's Fist\" while level 25 or below (Paladin Only).", 6 },
    { 507, "Mr. Worldwide", "Fully map explore 4 different map zones", 5 },
    { 508, "Honored Hero", "Reach Honoured reputation with all 4 factions", 12 },
    { 509, "Warpten", "Defeat the final boss of a dungeon in 30 minutes or less", 5 },
    { 510, "Ocean Man", "Gain the ability to shapeshift into Aquatic Form while level 18 or below (Druid Only).", 5 },
    { 511, "Blue Ribbon Artisan", "Craft a Rare (Blue) item through a profession", 3 },
    { 512, "Zone Hopper", "Complete a quest in 6 different zones before reaching level 20.", 4 },
    { 513, "Acrophilia", "Die by falling (Minimum Level 10)", 2 },
    { 514, "Clerical Work", "Gain your unique racial priest ability while level 20 or below. (Priest Only).", 1 },
    { 515, "Beast Artisan", "Learn 3 unique pet abilities before level 20. (Hunter Only).", 5 },
    { 516, "Robes of the Arcane", "Create the Lesser Spellfire Robes or Manaweave Robe before reaching level 16. (Mage Only)", 4 },
    { 517, "Shadow Orb", "Receive the shadow orb while level 38 or below (Warlock Only).", 7 },
    { 518, "Loot Hoarder", "Win a need roll by 1", 2 },
    { 519, "Unworthy Roller", "Lose a need roll by 1", 2 },
    { 520, "I Have A Mage Alt", "Roll 100 on a need roll.", 2 },
    { 521, "Roll Under Pressure", "Roll 1 on a need roll.", 2 },
}
-- How each feat is detected. Facts are recorded by trackers in local progress with the level they
-- happened at; `class`, `minLevel` and `maxLevel` are checked against that level.
--   flag    a tracker recorded the named fact
--   count   a synced counter reached `count`
--   item    the character carried any of `items` (IDs) or `names`
--   spell   the character knew any of `spells`
-- Feats without criteria cannot be detected by an addon on this client (see README).
local FEAT_CRITERIA = {
    [501] = { type = "flag", flag = "speedrun20" },                         -- level 20 under 15h played
    [502] = { type = "flag", flag = "enemyCapital" },
    [503] = { type = "item", class = "WARRIOR", maxLevel = 32,
              items = { 6975, 6976, 6977 }, names = { "Whirlwind Axe", "Whirlwind Warhammer", "Whirlwind Sword" } },
    [504] = { type = "count", counter = "soloElites", count = 10 },
    [505] = { type = "flag", flag = "soloDungeon" },
    [506] = { type = "item", class = "PALADIN", maxLevel = 25, items = { 6953 }, names = { "Verigan's Fist" } },
    [507] = { type = "count", counter = "zonesExplored", count = 4 }, -- Trackers/ExplorationTracker.lua
    [508] = { type = "flag", flag = "honoredHomeFactions" },
    [509] = { type = "flag", flag = "warpten" },
    [510] = { type = "spell", class = "DRUID", maxLevel = 18, spells = { 1066 } }, -- Aquatic Form
    [511] = { type = "flag", flag = "craftedRare" },
    [512] = { type = "flag", flag = "zoneHopper" },
    [513] = { type = "flag", flag = "fallDeath", minLevel = 10 },
    [514] = { type = "spell", class = "PRIEST", maxLevel = 20, spells = {
        13908, -- Desperate Prayer (Human, Dwarf)
        13896, -- Feedback (Human)
        6346,  -- Fear Ward (Dwarf)
        10797, -- Starshards (Night Elf)
        2651,  -- Elune's Grace (Night Elf)
        2652,  -- Touch of Weakness (Undead)
        2944,  -- Devouring Plague (Undead)
        9035,  -- Hex of Weakness (Troll)
        18137, -- Shadowguard (Troll)
    } },
    [516] = { type = "item", class = "MAGE", maxLevel = 15, names = { "Lesser Spellfire Robes", "Manaweave Robe" } },
    -- No "Shadow Orb" exists in vanilla data; the warlock-only Orb of Soran'ruk (Blackfathom Deeps quest) fits.
    [517] = { type = "item", class = "WARLOCK", maxLevel = 38, items = { 6898 }, names = { "Shadow Orb", "Orb of Soran'ruk" } },
    [518] = { type = "flag", flag = "needWinByOne" },
    [519] = { type = "flag", flag = "needLoseByOne" },
    [520] = { type = "flag", flag = "need100" },
    [521] = { type = "flag", flag = "need1" },
}
for _, f in ipairs(FEATS) do
    Add({ id = f[1], category = "feat", name = f[2], description = f[3], points = f[4], criteria = FEAT_CRITERIA[f[1]] })
end

-- Capitals of the other faction, by the player's faction (Dangerous Diplomacy).
Defs.enemyCapitals = {
    Alliance = { "Orgrimmar", "Thunder Bluff", "Undercity" },
    Horde = { "Stormwind City", "Ironforge", "Darnassus" },
}
-- Home faction reputations by the player's faction (Honored Hero).
Defs.homeFactions = {
    Alliance = { 72, 47, 69, 54 }, -- Stormwind, Ironforge, Darnassus, Gnomeregan Exiles
    Horde = { 76, 81, 68, 530 },   -- Orgrimmar, Thunder Bluff, Undercity, Darkspear Trolls
}
-- Vanilla factions, asked for by ID in case the reputation list has collapsed headers (Exalted Hero).
Defs.factionIDs = {
    21, 47, 54, 59, 68, 69, 70, 72, 76, 81, 87, 92, 93, 270, 349, 369, 470, 509, 510, 529, 530, 576,
    577, 589, 609, 729, 730, 749, 809, 889, 890, 909, 910,
}

---------------------------------------------------------------------------------------------------
-- Bounties (repeatable: points for every `every` of a counter; halved on death)
---------------------------------------------------------------------------------------------------

local BOUNTIES = {
    { 800, "Cloth Collector", "Every 100 Cloth (looted while the cloth suits your level)", 1, "cloth", 100 },
    { 801, "Headhunter", "Every 250 enemy killed (kills that give experience)", 1, "kills", 250 },
    { 802, "Death Defier", "Escape near death from an enemy 5 times (20% health or less, then survive the fight)", 1, "nearDeaths", 5 },
    { 803, "Treasure Hunter", "Every 5 rare or better items looted", 2, "rareLoot", 5 },
    { 804, "Dungeoneer", "Every 3 dungeons cleared", 1, "dungeonClears", 3 },
    { 805, "Team-work makes the dream-work", "Complete a dungeon with a full team of guild members", 1, "guildDungeonClears", 1 },
    { 806, "GrAy-okay", "Every 500 grey mobs killed (grey mobs you had targeted)", 1, "greyKills", 500 },
    { 807, "Dedicated Quester", "Every 25 unique quests completed", 1, "quests", 25 },
    { 808, "Exalted Hero", "Reach Exalted reputation with a faction", 5, "exaltedFactions", 1 },
    { 809, "Treasure Seeker", "Open 5 treasure chests in the world", 1, "chests", 5 }, -- was a second "Treasure Hunter"
    { 810, "Rare Hunter", "Kill a named rare you have not killed before (rares you had targeted)", 2, "rares", 1 },
}
for _, b in ipairs(BOUNTIES) do
    Add({
        id = b[1], category = "bounty", name = b[2], description = b[3], points = b[4],
        criteria = b[5] and { type = "counter", counter = b[5], every = b[6] } or nil,
    })
end

-- Counters that bounties and feats read, with display names. Trackers increment these and they are
-- shared with other players (Sync/Protocol.lua drops counters not listed here).
Defs.counters = {
    cloth = "Cloth looted",
    kills = "Enemies killed",
    dungeonClears = "Dungeons cleared",
    guildDungeonClears = "Guild-group dungeon clears",
    nearDeaths = "Near-death escapes",
    rareLoot = "Rare or better items looted",
    greyKills = "Grey mobs killed",
    quests = "Unique quests completed",
    exaltedFactions = "Factions at Exalted",
    chests = "Treasure chests opened",
    soloElites = "Yellow elites killed solo",
    rares = "Unique rares killed",
    zonesExplored = "Zones fully explored",
    moneyEarned = "Copper earned",
}

function Defs.ForCategory(key)
    local out = {}
    for _, def in ipairs(Defs.list) do
        if def.category == key then out[#out + 1] = def end
    end
    return out
end

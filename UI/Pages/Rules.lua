-- UI/Pages/Rules.lua
-- The contest rules, generated from Config/Contest.lua so they always match the scoring code.
local _, ns = ...

local W = ns.Widgets

local Page = { key = "rules", title = "Rules", order = 90 }

local function LevelRule()
    local parts, from = {}, 1
    for _, bracket in ipairs(ns.Rules.scoring.levelBrackets) do
        parts[#parts + 1] = string.format("levels %d-%d: %d %s per level", from, bracket.upTo, bracket.points,
            ns.Util.Plural(bracket.points, "point"))
        from = bracket.upTo + 1
    end
    return table.concat(parts, ", ")
end

function Page:Draw(container)
    container:SetLayout("Flow")
    local scroll = W.ScrollArea(container, self.state)
    local contest = ns.Store:Contest()
    local penalty = math.floor((1 - ns.Rules.scoring.deathPenalty) * 100 + 0.5)

    W.Label(scroll, contest and contest.name or ns.Rules.title, GameFontNormalLarge)
    W.Label(scroll, "Two sides compete for points. Every character you play counts for your side.")
    W.Spacer(scroll)

    W.Heading(scroll, "Who takes part")
    if contest then
        W.Label(scroll, "- " .. (contest.faction and (contest.faction .. " characters only") or "Characters of either faction")
            .. string.format(", up to %d players per side.", contest.cap))
    else
        W.Label(scroll, "- Whoever creates a contest chooses the sides, the players per side and which faction counts.")
    end
    W.Label(scroll, "- Progress is shared with the other players over Battle.net (friends) and your guild, so it reaches")
    W.Label(scroll, "  everyone as long as each player is friends with someone in the contest or shares their guild.")
    W.Spacer(scroll)

    W.Heading(scroll, "Scoring")
    W.Label(scroll, string.format("- Levels: %s. A level 30 character has %d level points, a level 60 one %d.",
        LevelRule(), ns.Scoring.LevelPoints(30), ns.Scoring.LevelPoints(60)))
    W.Label(scroll, "- Achievements, once per character: level checkpoints, profession mastery, dungeon clears (harder")
    W.Label(scroll, "  dungeons are worth more), raid bosses, attunements and keys, gold earned and mounts.")
    W.Label(scroll, "- Bounties: repeatable goals such as every 100 cloth looted or every 3 dungeons cleared.")
    W.Label(scroll, "- Feats: rare challenges. Only the first character in the contest to complete a feat scores it.")
    W.Spacer(scroll)

    W.Heading(scroll, "Death")
    W.Label(scroll, string.format("- When a character dies it loses %d%% of its level, achievement and bounty points (rounded down per category).", penalty))
    W.Label(scroll, "- Feat points are never lost. Your other characters are not affected.")
    W.Spacer(scroll)

    W.Heading(scroll, "Commands")
    W.Label(scroll, "/hct - open or close this window")
    W.Label(scroll, "/hct sync - share and request data now   /hct options - settings   /hct help - all commands")
end

ns.MainWindow:RegisterPage(Page)

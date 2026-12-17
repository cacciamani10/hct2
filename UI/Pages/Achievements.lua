-- UI/Pages/Achievements.lua
-- Achievements, feats and bounties for any character: what is done, and progress on the rest.
local _, ns = ...

local W = ns.Widgets
local Util = ns.Util
local Defs = ns.Definitions

local Page = { key = "achievements", title = "Achievements", order = 30, autoRefresh = true }

local KIND_COLORS = {
    [Defs.KIND.ACHIEVEMENT] = W.COLORS.achievement,
    [Defs.KIND.FEAT] = W.COLORS.feat,
    [Defs.KIND.BOUNTY] = W.COLORS.bounty,
}

-- Criteria with a meaningful "x / y" to show while incomplete.
local PROGRESS_TYPES = { level = true, profession = true, money = true, count = true }

-- Only the selected character's data, or a bulk sync, changes what this page shows.
function Page:ShouldRefresh(changes)
    for _, change in ipairs(changes) do
        if change.kind == "all" or change.key == self.state.character then return true end
    end
    return false
end

function Page:Status()
    return "Achievements count once per character. Feats score only for the first to complete them. Bounties repeat."
end

-- The status line under a definition for the selected character.
local function StatusLine(def, char, progress, standings)
    local completedAt = char and char.completions[def.id]

    if def.kind == Defs.KIND.BOUNTY then
        if not def.criteria then return Util.Colorize(W.COLORS.muted, "Not tracked automatically yet.") end
        if not char then return "" end
        local count = ns.Scoring.BountyCount(def, char.counters)
        local value = char.counters[def.criteria.counter] or 0
        local text = string.format("%s: %d. Earned %d %s (%d %s).", Defs.counters[def.criteria.counter], value,
            count, Util.Plural(count, "time"), count * def.points, Util.Plural(count * def.points, "point"))
        return count > 0 and Util.Colorize(W.COLORS.done, text) or text
    end

    if def.kind == Defs.KIND.FEAT then
        local winnerGuid = standings.featWinners[def.id]
        local winner = winnerGuid and ns.Store:GetCharacter(winnerGuid)
        if completedAt then
            local suffix = winnerGuid == char.guid and "" or " (already claimed by " .. (winner and winner.name or "?") .. ")"
            return Util.Colorize(W.COLORS.done, "Completed " .. Util.FormatDate(completedAt) .. suffix)
        elseif winner then
            return Util.Colorize(W.COLORS.muted, "Claimed by " .. W.CharacterName(winner) .. " on " .. Util.FormatDate(winner.completions[def.id]))
        end
        if not def.criteria then return Util.Colorize(W.COLORS.muted, "Not tracked automatically.") end
        local _, current, target = char and ns.Achievements:Evaluate(def, char, progress)
        if current and target then
            return Util.Colorize(W.COLORS.muted, string.format("Progress: %d / %d. Still unclaimed!", current, target))
        end
        return Util.Colorize(W.COLORS.muted, "Still unclaimed!")
    end

    if completedAt then return Util.Colorize(W.COLORS.done, "Completed " .. Util.FormatDate(completedAt)) end
    if not char then return "" end
    local _, current, target = ns.Achievements:Evaluate(def, char, progress)
    local showsProgress = def.criteria and PROGRESS_TYPES[def.criteria.type]
    if showsProgress and current and target then
        return Util.Colorize(W.COLORS.muted, string.format("Progress: %d / %d", current, target))
    end
    return Util.Colorize(W.COLORS.muted, "Not yet")
end

-- One definition as three lines of text: name and points, description, status.
local function EntryText(def, char, progress, standings)
    local done = char and (char.completions[def.id] or (def.kind == Defs.KIND.BOUNTY and ns.Scoring.BountyCount(def, char.counters) > 0))
    local mark = done and Util.Colorize(W.COLORS.done, "[x] ") or Util.Colorize(W.COLORS.muted, "[ ] ")
    local points = def.kind == Defs.KIND.BOUNTY and string.format("%d pt each", def.points)
        or string.format("%d %s", def.points, Util.Plural(def.points, "pt"))
    local lines = {
        string.format("%s%s  %s", mark, Util.Colorize(KIND_COLORS[def.kind], def.name), Util.Colorize(W.COLORS.muted, "(" .. points .. ")")),
        "      " .. Util.Colorize(W.COLORS.description, def.description),
    }
    local status = StatusLine(def, char, progress, standings)
    if status ~= "" then lines[#lines + 1] = "      " .. status end
    return table.concat(lines, "\n")
end

-- Entries are drawn as a few multi-line text blocks per category rather than three widgets each:
-- with ~200 definitions, one widget per line made this page slow to open.
local ENTRIES_PER_BLOCK = 10

local function DrawCategory(parent, category, char, progress, standings)
    W.Heading(parent, category.name)
    local entries = {}
    local function Flush()
        if #entries > 0 then W.Label(parent, table.concat(entries, "\n\n"), GameFontHighlight) end
        entries = {}
    end
    for _, def in ipairs(Defs.ForCategory(category.key)) do
        entries[#entries + 1] = EntryText(def, char, progress, standings)
        if #entries >= ENTRIES_PER_BLOCK then Flush() end
    end
    Flush()
end

function Page:Draw(container)
    local state = self.state
    state.scroll = state.scroll or {}
    state.category = state.category or "all"
    local characters = ns.Store:Characters()
    if not state.character or not characters[state.character] then
        state.character = (ns.Player:Character() and ns.Player.guid) or next(characters)
    end
    container:SetLayout("Flow")

    local toolbar = W.Toolbar(container)
    W.Dropdown(toolbar, "Character", W.CharacterItems(false), state.character, 240, function(value)
        state.character = value
        ns.MainWindow:Refresh()
    end)
    local categoryItems = { { value = "all", text = "All categories" } }
    for _, c in ipairs(Defs.categories) do categoryItems[#categoryItems + 1] = { value = c.key, text = c.name } end
    W.Dropdown(toolbar, "Category", categoryItems, state.category, 200, function(value)
        state.category = value
        ns.MainWindow:Refresh()
    end)

    local scroll = W.ScrollArea(container, state.scroll)
    local char = state.character and characters[state.character]
    -- Detailed progress (professions, dungeons) is only known for your own characters.
    local progress = char and char.owner == ns.Player.battleTag and ns.Store:Progress(char.guid) or nil
    local standings = ns.Scoring.Standings()

    if char then
        local breakdown = standings.characters[char.guid]
        W.Label(scroll, string.format("%s  -  %s points", W.CharacterName(char),
            Util.Colorize(W.COLORS.gold, breakdown and breakdown.total or 0)), GameFontNormalLarge)
    else
        W.Label(scroll, Util.Colorize(W.COLORS.muted, "No character selected."))
    end

    for _, category in ipairs(Defs.categories) do
        if state.category == "all" or state.category == category.key then
            DrawCategory(scroll, category, char, progress, standings)
        end
    end
end

ns.MainWindow:RegisterPage(Page)

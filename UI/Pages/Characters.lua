-- UI/Pages/Characters.lua
-- Every tracked character, grouped by player, with a points breakdown.
local _, ns = ...

local W = ns.Widgets
local Util = ns.Util

local Page = { key = "characters", title = "Characters", order = 20, autoRefresh = true }

function Page:Status()
    return "Dead characters keep half of their level, achievement and bounty points."
end

local function DrawCharacter(parent, char, breakdown)
    local group = W.Section(parent, "")
    local race = char.race and (char.race .. " ") or ""
    W.Label(group, string.format("%s  -  level %d %s%s", W.CharacterName(char), char.level or 0, race,
        Util.ClassColored(char.class, char.class and char.class:lower():gsub("^%l", string.upper) or "")),
        GameFontNormal)
    W.Label(group, string.format("Total: %s   (level %d, achievements %d, bounties %d, feats %d)",
        Util.Colorize(W.COLORS.gold, breakdown.total), breakdown.level, breakdown.achievements,
        breakdown.bounties, breakdown.feats))
    if char.isDead then
        W.Label(group, Util.Colorize(W.COLORS.dead, string.format("Died at level %s on %s; %d points lost.",
            tostring(char.diedLevel or char.level), Util.FormatDate(char.diedAt), breakdown.lost)))
    end
end

function Page:Draw(container)
    local state = self.state
    state.team = state.team or "all"
    if state.showDead == nil then state.showDead = true end
    state.scroll = state.scroll or {}
    container:SetLayout("Flow")

    local toolbar = W.Toolbar(container)
    local teamItems = { { value = "all", text = "All teams" } }
    for index = 1, ns.Teams:Count() do teamItems[#teamItems + 1] = { value = index, text = ns.Teams:Name(index) } end
    W.Dropdown(toolbar, "Team", teamItems, state.team, 200, function(value)
        state.team = value
        ns.MainWindow:Refresh()
    end)
    W.CheckBox(toolbar, "Show dead characters", state.showDead, function(value)
        state.showDead = value
        ns.MainWindow:Refresh()
    end)

    local scroll = W.ScrollArea(container, state.scroll)
    local standings = ns.Scoring.Standings()

    local players = {}
    for tag, user in pairs(standings.users) do
        if user.characters > 0 and (state.team == "all" or user.team == state.team) then players[#players + 1] = tag end
    end
    table.sort(players, function(a, b)
        local pa, pb = standings.users[a].points, standings.users[b].points
        if pa ~= pb then return pa > pb end
        return a:lower() < b:lower()
    end)

    if #players == 0 then
        W.Label(scroll, Util.Colorize(W.COLORS.muted, ns.Player:IsMember()
            and "No characters yet. Other players' data arrives a few seconds after they log in."
            or "You're not in a contest yet. Open the Contest tab to join or start one."))
        return
    end

    for _, tag in ipairs(players) do
        local user = standings.users[tag]
        W.Heading(scroll, string.format("%s  -  %s  -  %d pts", tag, ns.Teams:Colored(user.team), user.points))
        local shown = 0
        for _, char in ipairs(ns.Store:CharactersOf(tag)) do
            if state.showDead or not char.isDead then
                DrawCharacter(scroll, char, standings.characters[char.guid])
                shown = shown + 1
            end
        end
        if shown == 0 then W.Label(scroll, Util.Colorize(W.COLORS.muted, "All of this player's characters have died.")) end
    end
end

ns.MainWindow:RegisterPage(Page)

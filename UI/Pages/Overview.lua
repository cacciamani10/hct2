-- UI/Pages/Overview.lua
-- Team standings and each player's contribution.
local _, ns = ...

local W = ns.Widgets
local Util = ns.Util

local Page = { key = "overview", title = "Standings", order = 10, autoRefresh = true }

local function PlayerLine(standings, tag)
    local user = standings.users[tag]
    local you = tag == ns.Player.battleTag and Util.Colorize(W.COLORS.gold, " (you)") or ""
    if not user or user.characters == 0 then
        return string.format("%s%s - %s", tag, you, Util.Colorize(W.COLORS.muted, "no characters yet"))
    end
    return string.format("%s%s - %s  %s",
        tag, you,
        Util.Colorize(W.COLORS.gold, user.points .. " pts"),
        Util.Colorize(W.COLORS.muted, string.format("(%d %s, %d alive)", user.characters,
            Util.Plural(user.characters, "character"), user.alive)))
end

function Page:Draw(container)
    container:SetLayout("Flow")
    local scroll = W.ScrollArea(container, self.state)
    if not ns.Player:IsMember() then
        W.Label(scroll, "You're not in a contest yet. Open the |cffffd100Contest|r tab to join a friend's or start your own.", GameFontHighlight)
        return
    end
    local standings = ns.Scoring.Standings()

    local leader, best, tied = nil, -1, false
    for _, team in ipairs(standings.teams) do
        if team.points > best then leader, best, tied = team, team.points, false
        elseif team.points == best then tied = true end
    end
    local headline
    if best <= 0 then headline = "No points scored yet. Get out there!"
    elseif tied then headline = "It's neck and neck!"
    else headline = ns.Teams:Colored(leader.index) .. " lead the contest!" end
    W.Label(scroll, headline, GameFontNormalLarge)
    W.Spacer(scroll)

    for _, team in ipairs(standings.teams) do
        local section = W.Section(scroll, "")
        W.Label(section, string.format("%s  -  %s", ns.Teams:Colored(team.index),
            Util.Colorize(W.COLORS.gold, team.points .. " points")), GameFontNormalLarge)
        if #team.members == 0 then
            W.Label(section, Util.Colorize(W.COLORS.muted, "No players yet."))
        end
        for _, tag in ipairs(team.members) do W.Label(section, PlayerLine(standings, tag)) end
    end

end

ns.MainWindow:RegisterPage(Page)

-- UI/Dashboard.lua
-- The contest overview. Drill down from a standing to that character's achievements.
local _, ns = ...
local A, Util = ns.Atlas, ns.Util
local C, Num = A.C, Util.FormatNumber
local D = { offset=0 }
ns.Dashboard = D

local VERBS = { dungeon="cleared", raid="defeated", profession="became" }
function D.DescribeEvent(event)
    local char, def = event.char, event.def
    local name = Util.ClassColored(char.class, char.name or "?")
    if event.kind == "death" then
        return name .. " died at level " .. (event.level or "?") .. Util.Colorize("ff7263","  -"..Num(event.points).." pts")
    elseif event.kind == "joined" then
        return name .. " joined the contest"
    end
    local action
    if def.category == "level" and def.criteria then
        action = "reached level "..def.criteria.level
    elseif def.kind == ns.Definitions.KIND.FEAT then
        action = "claimed the feat "..def.name
    else
        action = (VERBS[def.category] or "earned").." "..def.name
    end
    return name.." "..action..Util.Colorize("80ff68","  +"..Num(event.points).." pts")
end

local function Header(a, contest)
    local w = a.w
    a:Art(0,0,w,125,"Panels",12,15,1524,186,-5)
    a:Fill(0,123,w,2,C.line)
    local lobby = contest.state == "lobby"
    local solo = ns.Teams:IsSolo()
    local status = lobby and "Waiting to start" or "In progress"
    local format = solo and "Individual standings" or ns.Teams:Format() == "factions" and "Alliance vs Horde"
        or (ns.Teams:Count().." teams")
    local text = a:Text(235,10,w-470,51,status,36,lobby and C.light or C.green,"CENTER")
    local cap = solo and ("Up to "..contest.cap.." players") or ("Up to "..contest.cap.." per team")
    local when = not lobby and ("   ·   Started "..Util.FormatDay(contest.startedAt)) or ""
    a:Text(220,63,w-440,40,format.."   ·   "..cap..when,22,C.white,"CENTER")
    local start = a:Hit(w-222,40,197,50,function() StaticPopup_Show("HCT_CONFIRM_START", contest.name) end)
    if lobby and ns.Lobby:IsHost() then
        a:Art(w-222,40,197,50,"Window",644,111,866,167)
        a:Text(w-214,40,181,50,"Start contest",20,C.white,"CENTER")
    else
        start:Hide()
    end
    D.header = { info={ [4]={ text=text } }, start=start }
end

local function Standings(a, s, y, w, h)
    local solo = ns.Teams:IsSolo()
    a:Panel(0,y,w,h,"Live Standings","trophy")
    local columns = {}
    local names = { "#", "Character", solo and "Player" or "Team", "Lvl", "Status", "Points" }
    local function Columns(ry, width, row, entry, rank)
        local x = 13
        local r = x+width
        local nameW = width-448
        if not entry then
            a:Text(x+1,ry,43,33,names[1],18,C.muted,"CENTER")
            a:Text(x+51,ry,nameW+22,33,names[2],18,C.muted)
            columns.team = a:Text(r-368,ry,130,33,names[3],18,C.muted)
            a:Text(r-232,ry,46,33,names[4],18,C.muted,"CENTER")
            a:Text(r-168,ry,82,33,names[5],18,C.muted)
            a:Text(r-85,ry,77,33,names[6],18,C.muted,"RIGHT")
            return
        end
        local char = entry.char
        row.guid = entry.guid
        row.mine = a:Fill(x,ry,3,33,C.gold)
        row.mine:SetShown(char.owner == ns.Player.battleTag)
        a:Text(x+1,ry,43,34,rank,19,C.light,"CENTER")
        a:Icon(char.class,x+46,ry+3,28)
        row.name = a:Text(x+81,ry,nameW-9,34,Util.ClassColored(char.class,char.name or "?"),21)
        a:Text(r-368,ry,129,34,solo and char.owner:match("^[^#]+") or ns.Teams:Colored(entry.team),19)
        a:Text(r-232,ry,46,34,char.level or "?",19,C.white,"CENTER")
        a:Icon(char.isDead and "skull" or "alive",r-173,ry+6,21)
        row.status = a:Text(r-147,ry,69,34,char.isDead and "Fallen" or "Alive",19,char.isDead and C.red or C.white)
        a:Text(r-83,ry,75,34,Num(entry.points),20,C.white,"RIGHT")
    end
    local rows, list = {}, A.Entries(s)
    D.list = list
    local viewport = a:List(D,"offset",13,y+91,w-26,h-105,34,#list,function(i,ry,width,slot)
        local entry = list[i]
        local row = a:Hit(13,ry,width,34,function() A.OpenAchievements(entry.guid) end,
            A.CharacterTip(entry).."\nClick for achievements.")
        rows[slot] = row
        Columns(ry,width,row,entry,entry.rank)
    end)
    Columns(y+55,w-26-(#list > viewport.visible and 15 or 0))
    a:Fill(15,y+89,w-30,1,C.line)
    if #list == 0 then a:Empty("Waiting for characters to sync.",0,y+90,w,h-105) end
    viewport.columns, viewport.rows = columns, rows
    D.standings = viewport
end

local function Activity(a, x, y, w, h)
    a:Panel(x,y,w,h,"Recent Activity","scroll")
    local rows = {}
    for i, event in ipairs(ns.Activity.Recent(math.floor((h-69)/39))) do
        local ry = y+56+(i-1)*39
        local text = D.DescribeEvent(event)
        a:Icon(event.def and event.def.category or event.kind, x+20, ry+4, 31)
        local row = a:Hit(x+11,ry,w-22,39,function() A.OpenAchievements(event.guid) end,
            text.."\n"..Util.FormatDate(event.time))
        row.text = a:Text(x+59,ry,w-178,39,text,19)
        rows[i] = row
        a:Text(x+w-113,ry,92,39,Util.TimeAgo(ns.Compat.Now()-event.time),17,C.muted,"RIGHT")
        a:Fill(x+20,ry+38,w-40,1,C.line)
    end
    D.activity = { rows=rows }
    if #rows == 0 then a:Empty("New characters, deaths and milestones appear here.",x,y+55,w,h-64) end
end

local function Highlights(a, x, y, w, h, totals)
    a:Panel(x,y,w,h,"Contest Highlights","crown")
    local cells = {}
    local groups = {
        {"level","Levels",totals.level}, {"trophy","Achievements",totals.achievements},
        {"bounty","Bounties",totals.bounties}, {"star","Feats",totals.feats},
        {"skull","Deaths ("..totals.deaths..")",-totals.lost},
    }
    local width = (w-28)/#groups
    for i, data in ipairs(groups) do
        local cx = x+14+(i-1)*width
        if i > 1 then a:Fill(cx,y+66,1,h-87,C.line) end
        a:Icon(data[1],cx+width/2-21,y+65,42)
        cells[i] = { label=a:Text(cx+2,y+109,width-4,27,data[2],18,C.white,"CENTER") }
        a:Text(cx+2,y+135,width-4,31,Num(data[3]),23,i==5 and C.red or C.gold,"CENTER")
    end
    D.highlights = { cells=cells }
end

function D:Render(a, contest)
    local s = ns.Scoring.Standings()
    self.root = a.root
    Header(a, contest)
    self.cards = a:Scores(0,134,a.w,111,s)
    local y, h = 256, a.h-256
    local left = math.floor(a.w*.515)
    local x, w = left+11, a.w-left-11
    Standings(a,s,y,left,h)
    Activity(a,x,y,w,h-193)
    Highlights(a,x,y+h-182,w,182,s.totals)
    self.progress = { total=a:Text(x+w-218,y+h-175,192,42,Num(s.totals.points).." pts in all",18,C.muted,"RIGHT") }
end

function D:Update()
    if ns.MainWindow.view == self.root then ns.MainWindow:Refresh() end
end
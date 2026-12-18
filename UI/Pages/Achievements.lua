-- UI/Pages/Achievements.lua
-- A scope shared by the overview, history, and goal browser. Totals come from scoring;
-- progress counts completed goals, independent of the points a death took away.
local _, ns = ...
local A, Defs, Util = ns.Atlas, ns.Definitions, ns.Util
local C, Num = A.C, Util.FormatNumber
local Page = { key="achievements", title="Achievements", order=30, tick=true,
    state={ section="overview", category="all" } }

local function View(section,category)
    local s=Page.state
    s.section, s.category, s.offset = section, category or "all", 0
    ns.MainWindow:Refresh()
end

function Page:ShouldRefresh(changes)
    local s = self.state
    if not s.character or s.character=="all" or type(s.character)=="number" or
        s.category=="feat" or (s.section=="category" and s.category=="all") then return true end
    for _,c in ipairs(changes) do
        if c.kind=="all" or c.key==s.character then return true end
    end
    return false
end

local function Sidebar(a,s)
    a:Sidebar("Achievements")
    Page.menu={}
    for _,item in ipairs({
        {"overview","Overview","trophy"}, {"category","By category","chart"},
        {"recent","Recent completions","scroll"}, {"feat","Feats","star"}, {"bounty","Bounties","bounty"},
    }) do
        local key = item[1]
        Page.menu[key]=a:Option(item[2],item[3],s.section==key,function() View(key,key=="feat" and "feat" or key=="bounty" and "bounty" or "all") end)
    end
    a:Subheading("Show progress for")
    local function Scope(key)
        s.character,s.offset=key,0
        ns.MainWindow:Refresh()
    end
    a:Option("Entire contest","group",s.character=="all",function() Scope("all") end,nil,50)
    for _,team in ipairs(A.Order()) do
        a:Option(ns.Teams:Name(team),A.Team(team),s.character==team,function() Scope(team) end,nil,50)
    end
    local items = ns.Widgets.CharacterItems(false)
    if #items>0 then
        table.insert(items,1,{value="all",text="Choose character"})
        Page.selector=a:Select(28,a.menuY+10,228,items,type(s.character)=="string" and s.character or "all",Scope)
    end
end

local function Summary(list,standings)
    local report={ done=0, feats=0, bounties=0, points=0, counts={}, raw={}, included={} }
    local bounties=Defs.ForCategory("bounty")
    for _,def in ipairs(Defs.list) do
        report.counts[def.category]=0
        report.raw[def.category]=0
    end
    for _,e in ipairs(list) do
        local char=e.char
        report.included[e.guid]=true
        if e.score then report.points=report.points+e.score.achievements end
        for id in pairs(char.completions or {}) do
            local def=Defs.byId[id]
            if def and def.kind==Defs.KIND.ACHIEVEMENT then
                report.done=report.done+1
                report.counts[def.category]=report.counts[def.category]+1
                report.raw[def.category]=report.raw[def.category]+def.points
            elseif standings.featWinners[id]==e.guid then
                report.feats=report.feats+1
            end
        end
        for _,def in ipairs(bounties) do
            report.bounties=report.bounties+ns.Scoring.BountyCount(def,char.counters)
        end
    end
    return report
end

local function Recent(a,x,y,w,h,report)
    local events={}
    for _,event in ipairs(ns.Activity.Recent()) do
        if event.kind=="completion" and report.included[event.guid] then events[#events+1]=event end
    end
    a:Panel(x,y,w,h,"Recent Completions","swords")
    local function Line(ry,event)
        local char,def = event and event.char,event and event.def
        local color=event and C.white or C.muted
        a:Text(x+22,ry,107,35,event and Util.TimeAgo(ns.Compat.Now()-event.time) or "Time",18,color)
        a:Text(x+138,ry,204,35,char and Util.ClassColored(char.class,char.name or "?") or "Character",19,color)
        local team=char and ns.Teams:ForBattleTag(char.owner)
        local label=char and (team and ns.Teams:Colored(team) or char.owner:match("^[^#]+")) or (ns.Teams:IsSolo() and "Player" or "Team")
        a:Text(x+355,ry,188,35,label,18,color)
        if def then a:Icon(def.category,x+561,ry+3,29) end
        a:Text(x+597,ry,w-730,35,def and def.name or "Achievement",19,color)
        a:Text(x+w-119,ry,81,35,event and ("+"..Num(event.points)) or "Points",19,event and C.light or color,"RIGHT")
    end
    Line(y+55)
    a:Fill(x+13,y+90,w-26,1,C.line)
    a:List(Page.state,"offset",x+13,y+92,w-26,h-109,36,#events,function(i,ry,width)
        local e=events[i]
        Line(ry,e)
        a:Hit(x+13,ry,width,36,function() A.OpenAchievements(e.guid) end,
            e.char.name.."\n"..e.def.description.."\n"..Util.FormatDate(e.time))
    end)
    if #events==0 then a:Empty("No completions yet.",x,y+93,w,h-105) end
end

local function Overview(a,x,y,w,list,report)
    local lw = math.floor(w*.625)
    local rx,rw = x+lw+11,w-lw-11
    a:Panel(x,y,lw,355,"Achievement Progress","trophy")
    local row=0
    for _,cat in ipairs(Defs.categories) do
        if cat.kind==Defs.KIND.ACHIEVEMENT then
            local cy=y+62+row*46
            local done, total = report.counts[cat.key], #list*#Defs.ForCategory(cat.key)
            a:Icon(cat.key,x+20,cy+4,35)
            a:Text(x+64,cy,198,44,cat.name,19)
            a:Progress(x+271,cy+9,lw-393,26,done,total,Num(done).." / "..Num(total))
            a:Text(x+lw-114,cy,95,44,"+"..Num(report.raw[cat.key]),19,C.light,"RIGHT")
            a:Hit(x+10,cy,lw-20,46,function() View("category",cat.key) end,
                cat.name.."\n"..Num(report.raw[cat.key]).." points before death penalties.\nClick to browse goals.")
            row=row+1
        end
    end
    local scope=Page.state.character
    local totals=scope=="all" and "Contest Totals" or type(scope)=="number" and "Team Totals" or "Character Totals"
    a:Panel(rx,y,rw,355,totals,"notes")
    for i,item in ipairs({
        {"Achievements completed",report.done}, {"Feats won",report.feats}, {"Bounties earned",report.bounties},
        {"Achievement points",report.points},
    }) do
        local cy=y+62+(i-1)*54
        a:Text(rx+21,cy,rw-140,51,item[1],20)
        a:Text(rx+rw-113,cy,89,51,Num(item[2]),22,C.light,"RIGHT")
        a:Fill(rx+19,cy+52,rw-38,1,C.line)
    end
    a:Text(rx+21,y+282,rw-42,57,"Category rewards are shown before death penalties. Totals include penalties.",17,C.muted,"LEFT",true)
    Recent(a,x,y+366,w,a.h-y-366,report)
end

local function GoalStatus(def,list,standings,personal,progress)
    if def.kind==Defs.KIND.FEAT then
        local guid=standings.featWinners[def.id]
        local winner=guid and ns.Store:GetCharacter(guid)
        if winner then
            local name=winner.name or "?"
            if personal and personal.guid==guid then return "Won  ·  "..Util.FormatDay(winner.completions[def.id]),C.green end
            if personal and personal.completions[def.id] then return "Completed  ·  "..name.." won",C.light end
            return "Won by "..name,C.light
        end
    end
    if not def.criteria then return "Not tracked",C.muted end
    local count=0
    if def.kind==Defs.KIND.BOUNTY then
        for _,e in ipairs(list) do count=count+ns.Scoring.BountyCount(def,e.char.counters) end
        local suffix=""
        if personal then
            local c=def.criteria
            local v=(personal.counters or {})[c.counter] or 0
            suffix="  ·  "..Num(v%c.every).." / "..Num(c.every)
        end
        return Num(count).." earned"..suffix,count>0 and C.green or C.muted
    end
    if personal then
        local when=personal.completions[def.id]
        if when then return "Done  ·  "..Util.FormatDay(when),C.green end
        local _,current,target=ns.Achievements:Evaluate(def,personal,progress)
        if current and target and (progress or def.criteria.type~="dungeon" and def.criteria.type~="raid") then
            return Num(current).." / "..Num(target),C.muted
        end
    end
    if def.kind==Defs.KIND.FEAT then return "Unclaimed",C.muted end
    if personal then return "Not yet",C.muted end
    for _,entry in ipairs(list) do if entry.char.completions[def.id] then count=count+1 end end
    return count.." / "..#list.." complete",count>0 and C.green or C.muted
end

local function Goals(a,x,y,w,list,standings,personal)
    local s = Page.state
    local defs = s.category=="all" and Defs.list or Defs.ForCategory(s.category)
    local title=s.section=="feat" and "Feats  ·  first in contest" or s.section=="bounty" and "Repeatable Bounties" or "Goals by Category"
    a:Panel(x,y,w,a.h-y,title,s.category=="all" and "notes" or s.category)
    if s.section=="category" then
        local items={{value="all",text="All categories"}}
        for _,cat in ipairs(Defs.categories) do items[#items+1]={value=cat.key,text=cat.name} end
        Page.categorySelector=a:Select(x+w-345,y+9,318,items,s.category,function(key) View("category",key) end)
    end
    local progress=personal and personal.owner==ns.Player.battleTag and ns.Store:Progress(personal.guid) or nil
    a:List(s,"offset",x+13,y+61,w-26,a.h-y-78,79,#defs,function(i,cy,width)
        local def=defs[i]
        local status,color=GoalStatus(def,list,standings,personal,progress)
        local reward=def.points..(def.kind==Defs.KIND.BOUNTY and " pts each" or Util.Plural(def.points," pt"," pts"))
        a:Icon(def.category,x+24,cy+16,44)
        a:Text(x+81,cy+3,width-520,30,def.name,22,C.light)
        a:Text(x+width-421,cy+3,151,30,reward,18,C.gold,"RIGHT")
        a:Text(x+width-262,cy+3,254,30,status,18,color,"RIGHT")
        a:Text(x+81,cy+33,width-92,43,def.description,18,C.white,"LEFT",true)
        a:Hit(x+14,cy,width-4,78,nil,def.name.."\n"..def.description.."\n"..status)
    end)
end

function Page:Render(a,contest)
    local s,standings=self.state,ns.Scoring.Standings()
    local char=type(s.character)=="string" and ns.Store:GetCharacter(s.character)
    if not char and not standings.teams[s.character] then s.character="all" end
    Sidebar(a,s)
    local x,w=296,a.w-296
    local scope=char and char.name or s.character=="all" and "Entire contest" or ns.Teams:Name(s.character)
    local list={}
    for _,e in ipairs(A.Entries(standings,false)) do
        if s.character=="all" or s.character==e.guid or s.character==e.team then list[#list+1]=e end
    end
    if char and #list==0 then list[1]={char=char,guid=char.guid} scope=scope.."  ·  Not scored" end
    a:Art(x,0,w,79,"Panels",12,639,1524,755,-4)
    a:Icon("wreath",x+26,13,54)
    a:Text(x+96,6,w-377,66,scope,30,C.gold)
    a:Text(x+w-268,10,237,58,#list..Util.Plural(#list," character"),21,C.white,"RIGHT")
    if s.section=="overview" or s.section=="recent" then
        self.report=Summary(list,standings)
        if s.section=="overview" then Overview(a,x,90,w,list,self.report)
        else Recent(a,x,90,w,a.h-90,self.report) end
    else
        Goals(a,x,90,w,list,standings,char)
    end
end

ns.MainWindow:RegisterPage(Page)

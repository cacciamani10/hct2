-- UI/Pages/Rules.lua
-- Use the active contest, level brackets and goal definitions for every example and award.
local _, ns = ...
local A, Util, Defs = ns.Atlas, ns.Util, ns.Definitions
local C, scoring = A.C, ns.Rules.scoring
local Page = {key="rules", title="Rules", order=90, state={section="overview"}}
local loss = math.floor((1-scoring.deathPenalty)*100+.5).."%"
local topics = {
    {"overview","Contest Rules","scroll","Choose a scoring category to see its rewards and requirements."},
    {"level","Leveling Points","level","Each new level adds points. Checkpoints also earn achievement points."},
    {"achievement","Achievements","wreath","Each character can earn each achievement once."},
    {"bounty","Bounties","bounty","Earn the reward every time you meet the requirement."},
    {"feat","Feats","star","Only the first eligible character in the contest earns each feat."},
    {"death","Deaths","skull","A death reduces that character’s score. Other characters keep their points."},
    {"settings","Contest Settings","gear","Participation, team limits and sharing for this contest."},
}

local function Select(key)
    Page.state.section,Page.state.offset=key,0
    ns.MainWindow:Refresh()
end

local function Settings(contest)
    local format=ns.Teams:Format()
    local solo=ns.Teams:IsSolo()
    local faction=format=="factions" and "Your side only" or contest and contest.faction or "Either"
    return {
        {"Format",contest and (solo and "Individual" or format=="factions" and "Alliance vs Horde" or #contest.teams.." teams") or "Chosen at creation"},
        {solo and "Max players" or "Players per team",contest and contest.cap or "Up to "..ns.Rules.maxCap},
        {"Eligible faction",faction},
        {"Death penalty",loss.." except feats"},
        {"Data sharing","Battle.net and guild"},
    }
end

local function LevelLines()
    local rows, start = {}, 1
    for _,b in ipairs(scoring.levelBrackets) do
        rows[#rows+1]={"Levels "..start.."–"..b.upTo,b.points..Util.Plural(b.points," pt"," pts").." per level"}
        start=b.upTo+1
    end
    return rows
end

local function Facts(a,x,y,w,h,title,icon,rows)
    a:Panel(x,y,w,h,title,icon)
    local rh=(h-74)/#rows
    for i,pair in ipairs(rows) do
        local cy=y+59+(i-1)*rh
        a:Text(x+25,cy,w*.47-25,rh,pair[1],20,C.muted)
        a:Text(x+w*.47,cy,w*.53-25,rh,pair[2],20,C.white,"RIGHT")
        if i<#rows then a:Fill(x+23,cy+rh,w-46,1,C.line) end
    end
end

local function Overview(a,x,y,w,h,contest)
    local lw=math.floor(w*.54)
    local rx,rw=x+lw+12,w-lw-12
    local upper=math.floor(h*.59)
    a:Panel(x,y,lw,upper,"Scoring Summary","trophy")
    local rows={
        "Earn points for each level and bonuses at checkpoints.",
        "Complete goals once per character.",
        "Repeat tasks for additional points.",
        "Be the first in the contest to complete a rare challenge.",
        "Lose "..loss.." of level, achievement and bounty points.",
    }
    local rh=(upper-73)/5
    for i,description in ipairs(rows) do
        local item=topics[i+1]
        local cy=y+58+(i-1)*rh
        a:Icon(item[3],x+20,cy+rh/2-19,38)
        a:Text(x+69,cy,154,rh,i==1 and "Leveling" or item[2],21,C.light)
        a:Text(x+233,cy,lw-256,rh,description,18,C.white,"LEFT",true)
        if i<5 then a:Fill(x+15,cy+rh,lw-30,1,C.line) end
        a:Hit(x+10,cy,lw-20,rh,function() Select(item[1]) end)
    end
    Facts(a,x,y+upper+12,lw,h-upper-12,"Contest Settings","gear",Settings(contest))
    a:Panel(rx,y,rw,h,"Scoring Details","chart")
    local details={{"Leveling Points","level",LevelLines()}}
    for _,item in ipairs({{"Achievement Examples","wreath",{"dungeon","raid","profession","milestone"}},
        {"Repeatable Bounties","bounty",{"bounty"}},{"First-Only Feats","star",{"feat"}}}) do
        local examples={}
        for _,key in ipairs(item[3]) do
            for _,def in ipairs(Defs.ForCategory(key)) do
                if def.criteria then
                    examples[#examples+1]={def.name,def.points..Util.Plural(def.points," pt"," pts")}
                    if #item[3]>1 or #examples==3 then break end
                end
            end
        end
        details[#details+1]={item[1],item[2],examples}
    end
    local height=(h-78)/19
    local cy=y+59
    for _,item in ipairs(details) do
        a:Icon(item[2],rx+20,cy+3,34)
        a:Text(rx+64,cy,rw-86,height*1.5,item[1],21,C.light)
        cy=cy+height*1.5
        for _,row in ipairs(item[3]) do
            a:Text(rx+65,cy,rw-222,height,row[1],18)
            a:Text(rx+rw-150,cy,123,height,row[2],18,C.gold,"RIGHT")
            cy=cy+height
        end
        a:Fill(rx+22,cy,rw-44,1,C.line)
    end
end

local function Definitions(a,x,y,w,h,section)
    local defs={}
    for _,d in ipairs(Defs.list) do if d.kind==section then defs[#defs+1]=d end end
    a:Panel(x,y,w,h,"Rewards","trophy")
    a:List(Page.state,"offset",x+14,y+62,w-28,h-78,73,#defs,function(i,cy,width)
        local d=defs[i]
        a:Icon(d.category,x+25,cy+16,40)
        a:Text(x+81,cy+2,width-313,31,d.name,21,C.light)
        a:Text(x+width-215,cy+2,211,31,d.criteria and (d.points..Util.Plural(d.points," point"," points")) or "Not tracked",19,C.gold,"RIGHT")
        a:Text(x+81,cy+31,width-84,41,d.description,18,C.white,"LEFT",true)
    end)
end

function Page:Render(a,contest)
    local s=self.state
    local current=topics[1]
    a:Sidebar("Rules")
    self.menu={}
    for _,t in ipairs(topics) do
        if t[1]==s.section then current=t end
        self.menu[t[1]]=a:Option(t[2],t[3],t[1]==s.section,function() Select(t[1]) end,nil,66)
    end
    local x,y,w,h=296,103,a.w-296,a.h-103
    a:Icon(current[3],x+14,10,67)
    a:Text(x+101,3,w-114,45,current[2],32,C.gold)
    a:Text(x+101,48,w-116,44,current[4],20,C.white,"LEFT",true)
    if s.section=="overview" then
        Overview(a,x,y,w,h,contest)
    elseif s.section=="settings" then
        Facts(a,x,y,w,318,"Participation","group",Settings(contest))
        local instructions={
            {"Joining","Stay connected to the host through Battle.net or a shared guild."},
            {"Roster",ns.Teams:IsSolo() and "Every eligible character contributes to its owner’s rank." or "Players can switch teams until the host starts the contest."},
            {"Sync","Friends and guildmates pass updates along. Use /hct sync to request fresh data."},
            {"Commands","/hct options opens settings. Use /hct help for all commands."},
        }
        a:Panel(x,y+330,w,h-330,"How to Play","notes")
        for i,info in ipairs(instructions) do
            a:Text(x+31,y+399+(i-1)*63,183,57,info[1],20,C.light)
            a:Text(x+220,y+399+(i-1)*63,w-255,57,info[2],19,C.white,"LEFT",true)
        end
    elseif s.section=="death" then
        local before,after=ns.Scoring.LevelPoints(30),math.floor(ns.Scoring.LevelPoints(30)*scoring.deathPenalty)
        Facts(a,x,y,w,303,"Points Kept","skull",{
            {"Levels, achievements and bounties",math.floor(scoring.deathPenalty*100+.5).."% per category"},
            {"Feats","All points"},{"Rounding","Down in each category"},
        })
        Facts(a,x,y+316,w,h-316,"Example at Level 30","level",{
            {"Level points before death",before},{"Level points after death",after},{"Level points lost",before-after},
        })
    elseif s.section=="level" then
        local rows={}
        for _,d in ipairs(Defs.ForCategory("level")) do
            rows[#rows+1]={d.name,"+"..d.points.." achievement points"}
        end
        Facts(a,x,y,w,245,"Level Points","level",LevelLines())
        Facts(a,x,y+257,w,h-257,"Checkpoint Bonuses","trophy",rows)
    else
        Definitions(a,x,y,w,h,s.section)
    end
end

ns.MainWindow:RegisterPage(Page)
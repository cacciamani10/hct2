"""Builds the players' points guide (PDF) from the addon's own contest configuration.

    python tools/points_guide.py [output.pdf]

Every number comes from Config/Rules.lua and Config/Definitions.lua, so regenerate the guide
whenever those change. Default output: HCT-Points-Guide.pdf in the repository root.
"""
from __future__ import annotations

import re
import sys
from pathlib import Path
from xml.sax.saxutils import escape

from reportlab.lib import colors
from reportlab.lib.enums import TA_CENTER
from reportlab.lib.pagesizes import letter
from reportlab.lib.styles import ParagraphStyle
from reportlab.lib.units import inch
from reportlab.platypus import (KeepTogether, Paragraph, SimpleDocTemplate, Spacer, Table,
                                TableStyle)

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))
from dev import lua_runtime, toc_metadata  # noqa: E402

# ---------------------------------------------------------------------------------------------
# Contest data, loaded from the addon's Lua files
# ---------------------------------------------------------------------------------------------

def load_contest():
    lua = lua_runtime()
    ns = lua.table()
    for path in ("Config/Rules.lua", "Config/Definitions.lua"):
        chunk = lua.eval("function(src, name) return assert(loadstring(src, name)) end")(
            (ROOT / path).read_text(encoding="utf-8"), "@" + path)
        chunk("HardcoreChallengeTracker", ns)
    return ns.Rules, ns.Definitions


def lua_list(table):
    return list(table.values()) if table else []


def cloth_ranges():
    """[(name, min level, max level)] from the bounty tracker's cloth table."""
    src = (ROOT / "Trackers" / "BountyTracker.lua").read_text(encoding="utf-8")
    pattern = r"\[\d+\]\s*=\s*\{\s*(\d+),\s*(\d+)\s*\},\s*--\s*(.+)"
    return [(name.strip(), int(lo), int(hi)) for lo, hi, name in re.findall(pattern, src)]


def level_points(level, brackets):
    points, previous = 0, 0
    for b in brackets:
        if level <= previous:
            break
        points += (min(level, b["upTo"]) - previous) * b["points"]
        previous = b["upTo"]
    return points


# ---------------------------------------------------------------------------------------------
# Styling
# ---------------------------------------------------------------------------------------------

INK = colors.HexColor("#1f2430")
GOLD = colors.HexColor("#b8860b")
MUTED = colors.HexColor("#6b7080")
RULE = colors.HexColor("#d9d4c7")
STRIPE = colors.HexColor("#f6f3ea")
HEADER_BG = colors.HexColor("#2b3040")
NOTE_BG = colors.HexColor("#fbf6e6")

BASE = ParagraphStyle("base", fontName="Helvetica", fontSize=10, leading=14, textColor=INK)
STYLES = {
    "title": ParagraphStyle("title", BASE, fontName="Helvetica-Bold", fontSize=26, leading=30),
    "subtitle": ParagraphStyle("subtitle", BASE, fontSize=12, leading=16, textColor=MUTED),
    "h1": ParagraphStyle("h1", BASE, fontName="Helvetica-Bold", fontSize=16, leading=20,
                         spaceBefore=14, spaceAfter=4, textColor=INK),
    "h2": ParagraphStyle("h2", BASE, fontName="Helvetica-Bold", fontSize=12, leading=16,
                         spaceBefore=10, spaceAfter=3, textColor=GOLD),
    "body": BASE,
    "small": ParagraphStyle("small", BASE, fontSize=8.5, leading=11, textColor=MUTED),
    "cell": ParagraphStyle("cell", BASE, fontSize=9, leading=11.5),
    "cellBold": ParagraphStyle("cellBold", BASE, fontName="Helvetica-Bold", fontSize=9, leading=11.5),
    "cellHead": ParagraphStyle("cellHead", BASE, fontName="Helvetica-Bold", fontSize=9, leading=11.5,
                               textColor=colors.white),
    "cellHeadNum": ParagraphStyle("cellHeadNum", BASE, fontName="Helvetica-Bold", fontSize=9, leading=11.5,
                                  textColor=colors.white, alignment=TA_CENTER),
    "bullet": ParagraphStyle("bullet", BASE, leftIndent=14, bulletIndent=2, spaceAfter=2),
    "cellNum": ParagraphStyle("cellNum", BASE, fontSize=9, leading=11.5, alignment=TA_CENTER),
    "cellNumBold": ParagraphStyle("cellNumBold", BASE, fontName="Helvetica-Bold", fontSize=9,
                                  leading=11.5, alignment=TA_CENTER),
}


def P(text, style="body"):
    return Paragraph(text, STYLES[style])


def hexcolor(c):
    return "#%02x%02x%02x" % tuple(round(c[k] * 255) for k in ("r", "g", "b"))


def table(rows, widths, numeric_cols=(), bold_last_row=False, bold_cols=()):
    """A striped table; rows[0] is the header. Cells may be strings or flowables."""
    data = []
    for r, row in enumerate(rows):
        cells = []
        for c, cell in enumerate(row):
            if not isinstance(cell, str):
                cells.append(cell)
                continue
            bold = c in bold_cols or (bold_last_row and r == len(rows) - 1)
            if r == 0:
                style = "cellHeadNum" if c in numeric_cols else "cellHead"
            elif c in numeric_cols:
                style = "cellNumBold" if bold else "cellNum"
            else:
                style = "cellBold" if bold else "cell"
            cells.append(P(cell, style))
        data.append(cells)
    t = Table(data, colWidths=widths, repeatRows=1)
    style = [
        ("BACKGROUND", (0, 0), (-1, 0), HEADER_BG),
        ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
        ("TOPPADDING", (0, 0), (-1, -1), 4),
        ("BOTTOMPADDING", (0, 0), (-1, -1), 4),
        ("LEFTPADDING", (0, 0), (-1, -1), 6),
        ("RIGHTPADDING", (0, 0), (-1, -1), 6),
        ("LINEBELOW", (0, 1), (-1, -1), 0.4, RULE),
    ]
    for r in range(1, len(rows)):
        if r % 2 == 0:
            style.append(("BACKGROUND", (0, r), (-1, r), STRIPE))
    if bold_last_row:
        style.append(("LINEABOVE", (0, -1), (-1, -1), 1, INK))
    t.setStyle(TableStyle(style))
    return t


def note(text):
    """A shaded call-out box."""
    t = Table([[P(text)]], colWidths=[7.1 * inch])
    t.setStyle(TableStyle([
        ("BACKGROUND", (0, 0), (-1, -1), NOTE_BG),
        ("LINEBEFORE", (0, 0), (0, -1), 3, GOLD),
        ("TOPPADDING", (0, 0), (-1, -1), 7),
        ("BOTTOMPADDING", (0, 0), (-1, -1), 7),
        ("LEFTPADDING", (0, 0), (-1, -1), 10),
        ("RIGHTPADDING", (0, 0), (-1, -1), 10),
    ]))
    return t


def bullets(items):
    return [Paragraph(item, STYLES["bullet"], bulletText="\u2022") for item in items]


def plural(n, word):
    return f"{n} {word}" + ("" if n == 1 else "s")


# ---------------------------------------------------------------------------------------------
# The guide
# ---------------------------------------------------------------------------------------------

def build(out: Path):
    contest, defs = load_contest()
    version = toc_metadata().get("Version", "dev")
    scoring = contest.scoring
    brackets = [{k: int(v) for k, v in b.items()} for b in lua_list(scoring.levelBrackets)]
    penalty = scoring.deathPenalty
    keep_pct = round(penalty * 100)
    all_defs = lua_list(defs.list)
    by_category = {}
    for d in all_defs:
        by_category.setdefault(d.category, []).append(d)
    formats = lua_list(contest.formats)
    format_line = " &nbsp;&middot;&nbsp; ".join(f"<b>{escape(f.name)}</b>" for f in formats)
    max_teams = len(lua_list(contest.defaultTeams))

    story = []

    # Title
    story += [
        P("How to Earn Points", "title"),
        Spacer(1, 4),
        P(f"Hardcore Challenge Tracker &nbsp;|&nbsp; {escape(contest.title)}", "subtitle"),
        Spacer(1, 2),
        P(format_line, "subtitle"),
        Spacer(1, 12),
    ]

    story.append(note(
        "<b>The short version</b><br/>"
        "&bull; Every character you play earns points for your team, or for you when every player is on "
        "their own. Alts count too.<br/>"
        "&bull; A character's score is <b>levels + achievements + bounties + feats</b>.<br/>"
        f"&bull; If a character dies it keeps only <b>{keep_pct}%</b> of its level, achievement and "
        "bounty points. Feat points are never lost.<br/>"
        "&bull; The addon tracks everything automatically. Type <b>/hct</b> in game to see the standings."))

    # 1. Levels
    story.append(P("1. Leveling", "h1"))
    story.append(P("Each level your character reaches is worth points, and higher levels are worth more:"))
    story.append(Spacer(1, 6))
    rows = [["Levels", "Points per level", "Points for the whole range"]]
    start = 1
    for b in brackets:
        span = b["upTo"] - start + 1
        rows.append([f"{start} - {b['upTo']}", str(b["points"]), str(span * b["points"])])
        start = b["upTo"] + 1
    story.append(table(rows, [2.0 * inch, 2.4 * inch, 2.7 * inch], numeric_cols=(1, 2)))
    story.append(Spacer(1, 8))
    story.append(P("On top of that, reaching every tenth level completes a <b>Level Checkpoint</b> "
                   "achievement. Together they add up like this:"))
    story.append(Spacer(1, 6))
    checkpoints = {int(d.criteria.level): int(d.points) for d in by_category.get("level", [])}
    rows = [["Reach level", "Level points", "Checkpoint bonus", "Checkpoints so far", "Total"]]
    running = 0
    for level in sorted(checkpoints):
        running += checkpoints[level]
        lp = level_points(level, brackets)
        rows.append([str(level), str(lp), f"+{checkpoints[level]}", str(running), str(lp + running)])
    story.append(table(rows, [1.3 * inch, 1.4 * inch, 1.5 * inch, 1.5 * inch, 1.4 * inch],
                       numeric_cols=(0, 1, 2, 3, 4), bold_cols=(4,)))
    story.append(Spacer(1, 4))
    story.append(P("Levels gained while the addon was off are picked up the next time you log in.", "small"))

    # 2. Achievements

    professions = {}
    for d in by_category.get("profession", []):
        professions.setdefault(d.criteria.profession, {})[int(d.criteria.rank)] = int(d.points)
    tiers = sorted({rank for ranks in professions.values() for rank in ranks})
    rows = [["Profession"] + [f"Skill {t}" for t in tiers] + ["Max"]]
    for name, ranks in professions.items():
        rows.append([name] + [str(ranks.get(t, "-")) for t in tiers] + [str(sum(ranks.values()))])
    story.append(KeepTogether([
        P("2. Achievements", "h1"),
        P("Achievements are earned <b>once per character</b>. A new character can earn them all again."),
        P("Profession Mastery", "h2"),
        P("Reach each skill level in a profession. Your base skill counts, without racial bonuses."),
        Spacer(1, 6),
        table(rows, [1.9 * inch] + [1.05 * inch] * len(tiers) + [1.0 * inch],
              numeric_cols=tuple(range(1, len(tiers) + 2)), bold_cols=(len(tiers) + 1,)),
    ]))

    dungeons = {d.key: d for d in lua_list(defs.dungeons)}
    dungeon_defs = by_category.get("dungeon", [])
    low = min(int(d.points) for d in dungeon_defs)
    high = max(int(d.points) for d in dungeon_defs)
    story.append(KeepTogether([
        P("Dungeon Clears", "h2"),
        P(f"Defeat the final boss of a dungeon: <b>{low} to {high} points</b> depending on how hard it is, "
          f"{len(dungeon_defs)} dungeons in all. Everyone in the group who has the addon gets credit."),
        Spacer(1, 6),
    ]))
    rows = [["Dungeon", "Final boss to defeat", "Points"]]
    for d in dungeon_defs:
        dungeon = dungeons[d.criteria.dungeon]
        rows.append([escape(dungeon.name), escape(lua_list(dungeon.bosses)[0]), str(int(d.points))])
    story.append(table(rows, [2.9 * inch, 3.2 * inch, 1.0 * inch], numeric_cols=(2,)))

    # Raid bosses: one row per raid.
    rows = [["Raid", "Bosses", "Each boss", "End boss", "Full clear"]]
    for raid in lua_list(defs.raids):
        bosses = lua_list(raid.bosses)
        end_boss = bosses[-1].values()
        end_name = list(end_boss)[0]
        full = int(raid.points) * (len(bosses) - 1) + int(raid.endPoints)
        rows.append([f"<b>{escape(raid.name)}</b>", str(len(bosses)),
                     str(int(raid.points)) if len(bosses) > 1 else "-",
                     f"{int(raid.endPoints)} ({escape(end_name)})", str(full)])
    story.append(KeepTogether([
        P("Raid Bosses", "h2"),
        P("Every raid boss is an achievement of its own, once per character. Bosses count the first time "
          "your raid defeats them with you in it."),
        Spacer(1, 6),
        table(rows, [2.0 * inch, 0.8 * inch, 1.0 * inch, 2.2 * inch, 1.1 * inch],
              numeric_cols=(1, 2, 4), bold_cols=(4,)),
    ]))

    rows = [["Attunement", "How to earn it", "Points"]]
    for d in by_category.get("attunement", []):
        rows.append([f"<b>{escape(d.name)}</b>", escape(d.description), str(int(d.points))])
    story.append(KeepTogether([
        P("Attunements", "h2"),
        P("The quest chains and keys that open raids and the hardest dungeons. Keys count while you carry "
          "them (the keyring counts), and attunements finished before you installed the addon count too."),
        Spacer(1, 6),
        table(rows, [2.0 * inch, 4.3 * inch, 0.8 * inch], numeric_cols=(2,)),
    ]))

    rows = [["Milestone", "How to earn it", "Points"]]
    for d in by_category.get("milestone", []):
        rows.append([f"<b>{escape(d.name)}</b>", escape(d.description), str(int(d.points))])
    story.append(KeepTogether([
        P("Milestones", "h2"),
        P("Gold counts what you <b>earn</b>, not what you hold, so gold mailed or traded to you never counts."),
        Spacer(1, 6),
        table(rows, [1.7 * inch, 4.6 * inch, 0.8 * inch], numeric_cols=(2,)),
    ]))

    # 3. Bounties
    story.append(P("3. Bounties", "h1"))
    story.append(P("Bounties <b>repeat</b>: you earn their points again every time you reach the target. "
                   "Bounty points are halved on death like levels and achievements."))
    story.append(Spacer(1, 6))
    rows = [["Bounty", "How to earn it", "Points", "Tracking"]]
    for d in by_category.get("bounty", []):
        tracked = d.criteria is not None
        rows.append([f"<b>{escape(d.name)}</b>", escape(d.description), str(int(d.points)),
                     "Automatic" if tracked else '<font color="#6b7080">Not yet</font>'])
    story.append(table(rows, [1.9 * inch, 3.5 * inch, 0.7 * inch, 1.0 * inch], numeric_cols=(2,)))
    if any(d.criteria is None for d in by_category.get("bounty", [])):
        story.append(Spacer(1, 4))
        story.append(P("Bounties marked <i>Not yet</i> are part of the rules but the addon cannot detect them "
                       "yet, so they do not score for now.", "small"))

    cloth = cloth_ranges()
    if cloth:
        story.append(KeepTogether([
            P("Which cloth counts?", "h2"),
            P("Cloth only counts toward <b>Cloth Collector</b> while it suits your level:"),
            Spacer(1, 6),
            table([["Cloth", "Counts from level", "Up to level"]] +
                  [[name, str(lo), str(hi)] for name, lo, hi in cloth],
                  [2.9 * inch, 2.1 * inch, 2.1 * inch], numeric_cols=(1, 2)),
        ]))

    # 4. Feats
    story.append(KeepTogether([P("4. Feats", "h1"), note(
        "<b>Only the first character in the whole contest</b> to complete a feat scores it, and feat "
        "points are <b>never lost on death</b>. The tracker tells you right away whether you were first. "
        "Feats marked <i>Not yet</i> cannot be detected automatically for now."), Spacer(1, 6)]))
    rows = [["Feat", "Challenge", "Points", "Tracking"]]
    for d in by_category.get("feat", []):
        tracked = "Automatic" if d.criteria is not None else '<font color="#6b7080">Not yet</font>'
        rows.append([f"<b>{escape(d.name)}</b>", escape(d.description), str(int(d.points)), tracked])
    story.append(table(rows, [1.7 * inch, 3.8 * inch, 0.7 * inch, 0.9 * inch], numeric_cols=(2,)))

    # 5. Death
    example = {"level": 30, "achievements": [1, 2, 3, 7, 8, 52, 53], "cloth": 250}
    ach_points = sum(int(defs.byId[i].points) for i in example["achievements"])
    cloth_bounty = next(d for d in by_category["bounty"] if d.criteria and d.criteria.counter == "cloth")
    bounty_points = (example["cloth"] // int(cloth_bounty.criteria.every)) * int(cloth_bounty.points)
    lp = level_points(example["level"], brackets)
    alive = [lp, ach_points, bounty_points, 0]
    dead = [int(v * penalty) for v in alive[:3]] + [0]
    story.append(KeepTogether([
        P("5. What happens when you die", "h1"),
        P(f"A dead character keeps <b>{keep_pct}%</b> of its level, achievement and bounty points, rounded "
          "down for each category. Feat points stay. Your other characters are not affected, so a new "
          "character starts earning right away."),
        Spacer(1, 6),
        P(f"<b>Example:</b> a level {example['level']} character with the level 10, 20 and 30 checkpoints, "
          "Apprentice and Journeyman Alchemist, The Deadmines, Wailing Caverns and "
          f"{example['cloth']} cloth looted.", "body"),
        Spacer(1, 6),
        table([["", "Level", "Achievements", "Bounties", "Feats", "Total"],
               ["Alive"] + [str(v) for v in alive] + [str(sum(alive))],
               ["After death"] + [str(v) for v in dead] + [str(sum(dead))]],
              [1.5 * inch, 1.1 * inch, 1.3 * inch, 1.1 * inch, 1.0 * inch, 1.1 * inch],
              numeric_cols=(1, 2, 3, 4, 5), bold_cols=(0, 5)),
    ]))

    # 6. Good to know
    story.append(KeepTogether([
        P("6. Good to know", "h1"),
        *bullets([
            "<b>Joining:</b> type /hct and open the <b>Contest</b> tab. Contests your online Battle.net friends "
            "and guildmates are in are listed there; pick a team with an open seat. Or create your own and "
            "invite friends with one click. No BattleTags to type.",
            f"<b>Formats:</b> the creator picks <b>teams</b> (2 to {max_teams}, with names they choose), "
            "<b>Alliance vs Horde</b>, or <b>every player for themselves</b>, ranked on their own points.",
            "<b>Switching teams</b> is allowed until the contest's creator starts it. After that, teams are locked.",
            "<b>Who counts:</b> the creator chooses whether Alliance, Horde or either faction's characters count. "
            "In Alliance vs Horde, only your characters of your side's faction count.",
            "<b>Staying in sync:</b> progress travels between Battle.net friends and through your guild. Be friends "
            "with at least one other player in the contest (ideally its creator) and you'll see everyone.",
            "<b>Team totals</b> add up every character of every player on the team, alive or dead.",
            "<b>Commands:</b> /hct opens the tracker, /hct sync shares your data right away.",
        ]),
    ]))

    def footer(canvas, doc):
        canvas.saveState()
        canvas.setFont("Helvetica", 8)
        canvas.setFillColor(MUTED)
        canvas.drawString(0.7 * inch, 0.45 * inch, f"Hardcore Challenge Tracker · Points guide · addon v{version}")
        canvas.drawRightString(letter[0] - 0.7 * inch, 0.45 * inch, f"Page {doc.page}")
        canvas.setStrokeColor(GOLD)
        canvas.setLineWidth(2)
        canvas.line(0.7 * inch, letter[1] - 0.45 * inch, letter[0] - 0.7 * inch, letter[1] - 0.45 * inch)
        canvas.restoreState()

    doc = SimpleDocTemplate(str(out), pagesize=letter, leftMargin=0.7 * inch, rightMargin=0.7 * inch,
                            topMargin=0.7 * inch, bottomMargin=0.75 * inch,
                            title="Hardcore Challenge Tracker - How to Earn Points",
                            author="Hardcore Challenge Tracker", subject="Contest points guide")
    doc.build(story, onFirstPage=footer, onLaterPages=footer)
    return out


if __name__ == "__main__":
    target = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "HCT-Points-Guide.pdf"
    print(f"Wrote {build(target)}")

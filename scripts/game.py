#!/usr/bin/env python3
"""The game layer. Reads evidence, not self-reports.

Build XP comes from the dbt manifest, run_results and your git log - artifacts you
produce by doing the work. Only predictions and drills are hand-logged, because no
artifact can see those. Rules: ~/data_engineer_map/GAME.md
"""
import json, os, random, subprocess, sys, time
from datetime import date, datetime, timedelta
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
STATE = ROOT / "scripts" / "state.json"
QUESTS = ROOT / "scripts" / "quests.json"
TARGET = ROOT / "target"

C = {"g": "\033[32m", "y": "\033[33m", "r": "\033[31m", "b": "\033[34m",
     "d": "\033[2m", "B": "\033[1m", "x": "\033[0m", "c": "\033[36m"}
if not sys.stdout.isatty() or os.environ.get("NO_COLOR"):
    C = {k: "" for k in C}

MIN_DRILL = 15  # minutes before a drill block counts

LEVELS = [(0, "Reads CSVs"), (500, "Writes SQL"), (1500, "Models data"),
          (3000, "Owns a pipeline"), (5000, "Trusted with prod"),
          (8000, "Hireable, and can prove it")]


def load_state():
    if STATE.exists():
        return json.loads(STATE.read_text())
    return {"done": [], "proven": [], "drills": [], "predictions": [], "freezes": [], "ambush": []}


def save_state(s):
    STATE.write_text(json.dumps(s, indent=2) + "\n")


def manifest_nodes():
    f = TARGET / "manifest.json"
    if not f.exists():
        return {}
    return json.loads(f.read_text()).get("nodes", {})


def git_days():
    try:
        out = subprocess.run(["git", "log", "--pretty=%ad", "--date=short"],
                             cwd=ROOT, capture_output=True, text=True, timeout=10).stdout
        return {l.strip() for l in out.splitlines() if l.strip()}
    except Exception:
        return set()


def check(q, state, nodes):
    c = q["check"]
    t = c["type"]
    if t == "manual":
        return q["id"] in state["done"]
    if t == "file":
        return (ROOT / c["path"]).exists()
    if t == "glob":
        p = ROOT / c["path"]
        return p.exists() and any(p.iterdir())
    if t == "node":
        return c["id"] in nodes
    if t == "tests_min":
        return sum(1 for k in nodes if k.startswith("test.")) >= c["n"]
    if t == "singular_min":
        return sum(1 for k, v in nodes.items()
                   if k.startswith("test.") and v.get("test_metadata") is None) >= c["n"]
    return False


def active_days(state):
    """A day counts if there is evidence of work: a commit, a drill, a prediction."""
    d = set(git_days())
    d |= {x["date"] for x in state["drills"]}
    d |= {x["date"] for x in state["predictions"]}
    return d


def streak(state):
    days = active_days(state)
    frozen = {f["date"] for f in state["freezes"]}
    today = date.today()
    # today not yet worked is not a broken streak - the day is not over
    cur = today if today.isoformat() in days else today - timedelta(days=1)
    n = 0
    while True:
        s = cur.isoformat()
        if s in days:
            n += 1
        elif s in frozen:
            pass  # token spent: the chain holds, the day does not count
        else:
            break
        cur -= timedelta(days=1)
    return n


def tally(state, quests, nodes):
    xp = 0
    rows = []
    for q in quests["quests"] + quests["bosses"]:
        ok = check(q, state, nodes)
        if ok:
            xp += q["xp"]
        rows.append((q, ok))
    # a drill under MIN_DRILL minutes pays nothing: the instrument is only worth
    # anything if it cannot be gamed in one keystroke
    xp += 100 * sum(1 for d in state["drills"] if d["minutes"] >= MIN_DRILL)
    for p in state["predictions"]:
        xp += 40 if p.get("missed") else 20
    xp += 150 * len(state["ambush"])
    xp += 75 * len(state["proven"])          # the lesson, not the artifact
    st = streak(state)
    xp += min(25 * st, 200)
    week_freezes = 2 - len([f for f in state["freezes"]
                            if (date.today() - date.fromisoformat(f["date"])).days < 7])
    return xp, rows, st, max(0, week_freezes)


def level(xp):
    name, nxt = LEVELS[0][1], None
    for i, (thr, nm) in enumerate(LEVELS):
        if xp >= thr:
            name = nm
            nxt = LEVELS[i + 1] if i + 1 < len(LEVELS) else None
    return name, nxt


def bar(done, total, width=28):
    f = int(width * done / total) if total else 0
    return f"{C['g']}{'#' * f}{C['d']}{'.' * (width - f)}{C['x']}"


def unproven(rows, state):
    """Built, but the lesson has not been said back. This blocks the next build."""
    for q, ok in rows:
        if ok and q.get("prove") and q["id"] not in state["proven"]:
            return q
    return None


def next_action(rows, state):
    """Exactly one action. Never a list - a list is a decision."""
    done_ids = {q["id"] for q, ok in rows if ok}
    for q, ok in rows:
        if ok:
            continue
        if all(n in done_ids for n in q.get("needs", [])):
            return q
    return None


def cmd_xp(state, quests, nodes):
    xp, rows, st, tokens = tally(state, quests, nodes)
    lvl, nxt = level(xp)
    qdone = sum(1 for q, ok in rows if ok)
    print(f"\n  {C['B']}WEEK {quests['week']} - {quests['title']}{C['x']}")
    print(f"  {bar(qdone, len(rows))}  {qdone}/{len(rows)} quests\n")
    print(f"  {C['B']}{C['c']}{xp} XP{C['x']}   {C['B']}{lvl}{C['x']}"
          + (f"   {C['d']}{nxt[0] - xp} to {nxt[1]}{C['x']}" if nxt else ""))
    flame = f"{C['y']}{st} day streak{C['x']}" if st else f"{C['d']}no streak{C['x']}"
    print(f"  {flame}   {C['d']}{tokens} freeze token(s) left   "
          f"{len(state['drills'])} drills   {len(state['predictions'])} predictions{C['x']}\n")
    print(f"  {C['d']}[x] built + learned   [~] built, lesson not said back{C['x']}\n")
    for q, ok in rows:
        boss = q in quests["bosses"]
        if ok and q.get("prove") and q["id"] not in state["proven"]:
            mark = f"{C['y']}[~]{C['x']}"   # built, lesson not said back
        elif ok:
            mark = f"{C['g']}[x]{C['x']}"
        else:
            mark = f"{C['r']}[ ]{C['x']}" if boss else f"{C['d']}[ ]{C['x']}"
        name = q["name"] if not boss else f"{C['B']}{C['r']}{q['name']}{C['x']}"
        dim = "" if ok or boss else C['d']
        print(f"  {mark} {dim}{name}{C['x']} {C['d']}{q['xp']}xp{C['x']}")
    print()


def cmd_day(state, quests, nodes):
    xp, rows, st, tokens = tally(state, quests, nodes)

    # shipping it is not finishing it. An unsaid lesson comes before the next build.
    u = unproven(rows, state)
    if u:
        print(f"\n  {C['y']}{C['B']}SAY IT BACK{C['x']}  {C['d']}{u['name']}{C['x']}  {C['d']}75xp{C['x']}")
        print(f"\n  {C['B']}Lesson:{C['x']} {u['lesson']}")
        print(f"\n  {C['B']}Prove it:{C['x']} {u['prove']}")
        print(f"\n  {C['d']}Out loud or to Claude, no notes. Then: make proven Q={u['id']}{C['x']}")
        print(f"  {C['d']}Building the next thing does not count while this is open.{C['x']}\n")
        return

    q = next_action(rows, state)
    print(f"\n  {C['d']}Minimum viable day: 25 minutes. One block. Then you are done.{C['x']}")
    if q is None:
        print(f"\n  {C['g']}{C['B']}Week {quests['week']} is clear. {xp} XP.{C['x']}\n")
        return
    boss = q in quests["bosses"]
    head = f"{C['r']}{C['B']}BOSS{C['x']}" if boss else f"{C['c']}{C['B']}NEXT{C['x']}"
    print(f"\n  {head}  {C['B']}{q['name']}{C['x']}  {C['d']}{q['xp']}xp{C['x']}")
    print(f"        {q.get('do') or q.get('fight')}")
    if q.get("lesson"):
        print(f"\n  {C['d']}The lesson you are here for:{C['x']} {q['lesson']}")
    if boss:
        print(f"\n  {C['d']}Bosses must be seen to die. Commit the evidence.{C['x']}")
    print(f"\n  {C['d']}Predict first:  make predict{C['x']}")
    if random.randint(1, 6) == 1:
        print(f"\n  {C['y']}{C['B']}! AMBUSH ROLLED !{C['x']} {C['d']}Ask Claude for interviewer mode "
              f"before you build. Cold, two minutes, scored 0/1/2. A 2 pays 150.{C['x']}")
    print()


def cmd_drill(state):
    topic = " ".join(sys.argv[2:]) or input("  drill topic: ").strip()
    print(f"\n  {C['B']}AI OFF. Notes closed. 25 minutes.{C['x']}  {C['d']}{topic}{C['x']}")
    print(f"  {C['d']}Ctrl-C to abandon (no XP). Enter when done.{C['x']}\n")
    t0 = time.time()
    try:
        input("  [running] press Enter the moment you stop... ")
    except KeyboardInterrupt:
        print(f"\n  {C['r']}abandoned{C['x']}\n")
        return
    mins = round((time.time() - t0) / 60, 1)
    prev = [d["minutes"] for d in state["drills"] if d["topic"] == topic and d["minutes"] >= MIN_DRILL]
    state["drills"].append({"date": date.today().isoformat(), "topic": topic, "minutes": mins})
    save_state(state)
    if mins < MIN_DRILL:
        print(f"\n  {C['d']}{mins} min - under {MIN_DRILL}, so no XP. Logged, and it still")
        print(f"  keeps the streak alive. Come back and do it properly.{C['x']}\n")
        return
    print(f"\n  {C['g']}+100 XP{C['x']}  {mins} min")
    if prev:
        best = min(prev)
        if mins < best:
            print(f"  {C['y']}{C['B']}personal best{C['x']} - beat {best} min")
        else:
            print(f"  {C['d']}your best on this: {best} min{C['x']}")
    print()


def cmd_predict(state):
    missed_flag = "--missed" in sys.argv
    args = [a for a in sys.argv[2:] if a != "--missed"]
    text = " ".join(args) or input("  prediction (row count, shape, which test trips): ").strip()
    if not text:
        return
    if not missed_flag:
        ans = input("  did it match? [y/n, blank to log and settle later]: ").strip().lower()
        missed_flag = ans == "n"
        if ans not in ("y", "n"):
            missed_flag = False
    state["predictions"].append({"date": date.today().isoformat(), "text": text, "missed": missed_flag})
    save_state(state)
    if missed_flag:
        print(f"\n  {C['y']}{C['B']}+40 XP - wrong, and paid double.{C['x']}")
        print(f"  {C['d']}A located flaw in your model of the system. Go straight at it.{C['x']}\n")
    else:
        print(f"\n  {C['g']}+20 XP{C['x']}\n")


def cmd_freeze(state):
    used = [f for f in state["freezes"] if (date.today() - date.fromisoformat(f["date"])).days < 7]
    if len(used) >= 2:
        print(f"\n  {C['r']}Both tokens spent this week. The streak breaks if today is empty.{C['x']}")
        print(f"  {C['d']}25 minutes still saves it.{C['x']}\n")
        return
    d = (date.today()).isoformat()
    state["freezes"].append({"date": d})
    save_state(state)
    print(f"\n  {C['b']}Token spent for {d}. Streak holds. No story required.{C['x']}")
    print(f"  {C['d']}{1 - len(used)} left this week.{C['x']}\n")


def cmd_done(state):
    if len(sys.argv) < 3:
        print("usage: game.py done <quest-id>")
        return
    qid = sys.argv[2]
    if qid not in state["done"]:
        state["done"].append(qid)
        save_state(state)
    print(f"  {C['g']}{qid} marked done{C['x']}")


def cmd_proven(state, quests, nodes):
    if len(sys.argv) < 3:
        print("usage: game.py proven <quest-id>")
        return
    qid = sys.argv[2]
    if qid not in state["proven"]:
        state["proven"].append(qid)
        save_state(state)
    print(f"\n  {C['g']}+75 XP{C['x']} {C['d']}lesson logged for {qid}{C['x']}\n")


def cmd_ambush(state):
    score = sys.argv[2] if len(sys.argv) > 2 else input("  score 0/1/2: ").strip()
    if score == "2":
        state["ambush"].append({"date": date.today().isoformat()})
        save_state(state)
        print(f"\n  {C['y']}{C['B']}+150 XP{C['x']}\n")
    else:
        print(f"\n  {C['d']}Scored {score}. No XP. Into the retest queue for next week's drill slice.{C['x']}\n")


def main():
    state = load_state()
    state.setdefault("proven", [])
    quests = json.loads(QUESTS.read_text())
    nodes = manifest_nodes()
    cmd = sys.argv[1] if len(sys.argv) > 1 else "xp"
    {"xp": lambda: cmd_xp(state, quests, nodes),
     "day": lambda: cmd_day(state, quests, nodes),
     "drill": lambda: cmd_drill(state),
     "predict": lambda: cmd_predict(state),
     "freeze": lambda: cmd_freeze(state),
     "done": lambda: cmd_done(state),
     "proven": lambda: cmd_proven(state, quests, nodes),
     "ambush": lambda: cmd_ambush(state),
     }.get(cmd, lambda: print(f"unknown: {cmd}"))()


if __name__ == "__main__":
    main()

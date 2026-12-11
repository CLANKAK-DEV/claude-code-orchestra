"""Pairwise originality check for agent definitions (5-word shingles, Jaccard similarity).

Usage: python Test-Originality.py [--fail 0.6] [--warn 0.4] [--json]
Scans agent-library/packs/*/agents/*.md plus ~/.claude/agents/*.md (core). Exit code 1 if any pair >= --fail.
Frontmatter, the provenance comment and the shared boilerplate lines (template rules) are excluded.
"""
import argparse, itertools, json, re, sys
from pathlib import Path

LIB = Path(__file__).resolve().parent.parent
CORE = LIB.parent / "agents"
BOILERPLATE = [
    "load skills with the skill tool; reading this list does not load them",
    "bug fix or feature: run or write the check and show it failing before your first edit",
    "shell hygiene: command output goes to stdout or your scratchpad only",
]

def body(path: Path) -> str:
    t = path.read_text(encoding="utf-8")
    t = re.sub(r"\A---.*?\n---\s*\n", "", t, flags=re.S)
    t = re.sub(r"<!--.*?-->", "", t, flags=re.S)
    t = t.lower()
    for b in BOILERPLATE:
        t = t.replace(b, " ")
    return t

def shingles(text: str, k: int = 5) -> set:
    words = re.findall(r"[a-z0-9_]+", text)
    return {" ".join(words[i:i + k]) for i in range(max(0, len(words) - k + 1))}

def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--fail", type=float, default=0.6)
    ap.add_argument("--warn", type=float, default=0.4)
    ap.add_argument("--json", action="store_true")
    a = ap.parse_args()
    files = sorted(LIB.glob("packs/*/agents/*.md")) + sorted(CORE.glob("*.md"))
    sh = {f: shingles(body(f)) for f in files}
    pairs = []
    for x, y in itertools.combinations(files, 2):
        sx, sy = sh[x], sh[y]
        if not sx or not sy:
            continue
        j = len(sx & sy) / len(sx | sy)
        if j >= a.warn:
            pairs.append({"a": f"{x.parent.parent.name}/{x.stem}", "b": f"{y.parent.parent.name}/{y.stem}", "jaccard": round(j, 3)})
    pairs.sort(key=lambda p: -p["jaccard"])
    fails = [p for p in pairs if p["jaccard"] >= a.fail]
    out = {"files": len(files), "warn_pairs": len(pairs) - len(fails), "fail_pairs": len(fails), "pairs": pairs}
    if a.json:
        print(json.dumps(out, indent=2))
    else:
        print(f"files={out['files']} warn(>={a.warn})={out['warn_pairs']} fail(>={a.fail})={out['fail_pairs']}")
        for p in pairs[:15]:
            print(f"  {p['jaccard']:.3f}  {p['a']}  <->  {p['b']}")
    return 1 if fails else 0

if __name__ == "__main__":
    sys.exit(main())

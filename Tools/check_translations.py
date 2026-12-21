# Vérifie que chaque texte affiché par l'app a une traduction (en et es) dans Tools/translations.py.
import re, glob, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from translations import T
root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
pat = re.compile(r'(?<!verbatim: )(?:\bText|\bButton|\bToggle|\bLabel|\bPicker|\bSectionTitle|\bTextField|confirmationDialog|String)\(\s*(?:localized:\s*)?"((?:[^"\\]|\\.)*)"')
def norm(s):
    # Remplace chaque interpolation Swift \( … ) (parenthèses imbriquées comprises) et chaque %@ / %lld par §.
    out, i = "", 0
    while i < len(s):
        if s.startswith("\\(", i):
            depth, i = 1, i + 2
            while i < len(s) and depth:
                depth += {"(": 1, ")": -1}.get(s[i], 0); i += 1
            out += "§"
        elif s.startswith("%lld", i): out += "§"; i += 4
        elif s.startswith("%@", i): out += "§"; i += 2
        else: out += s[i]; i += 1
    return out
known = {norm(k) for k in T}
missing = []
for f in sorted(glob.glob(os.path.join(root, "Sources/Rebranche/*.swift"))):
    for m in pat.finditer(open(f, encoding="utf-8").read()):
        if norm(m.group(1)) not in known and m.group(1) not in missing:
            missing.append(m.group(1))
for k in missing: print("MANQUANT :", k)
print("OK : toutes les traductions sont présentes." if not missing else f"{len(missing)} texte(s) sans traduction.")
sys.exit(1 if missing else 0)

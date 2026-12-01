#!/usr/bin/env python3
"""Lance tous les tests purs de BIG HIT (tests/bighit/*_spec.luau) et résume. Code de sortie 1 s'il y a un échec."""
import glob, os, subprocess, sys, re
HERE = os.path.dirname(os.path.abspath(__file__)); total = ko = 0
for f in sorted(glob.glob(os.path.join(HERE, "*_spec.luau"))):
    r = subprocess.run([sys.executable, os.path.join(HERE, "run.py"), os.path.basename(f)], capture_output=True, text=True, errors="replace")
    ligne = next((l for l in reversed((r.stdout + r.stderr).splitlines()) if re.search(r"réussis", l)), "(pas de résumé)")
    n = re.search(r"(\d+) réussis", ligne); total += int(n.group(1)) if n else 0
    mauvais = r.returncode != 0; ko += mauvais
    print(("ÉCHEC " if mauvais else "OK    ") + os.path.basename(f).ljust(26) + ligne.strip())
print(f"\n{total} tests réussis ; {ko} fichier(s) en échec"); sys.exit(1 if ko else 0)

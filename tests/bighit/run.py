#!/usr/bin/env python3
"""Exécute les tests purs de BIG HIT avec le vrai `luau`. Usage : python3 tests/bighit/run.py [spec.luau]"""
import os, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__))
CORE = os.path.join(HERE, "..", "..", "src", "BigHit", "Shared", "Core")
LUAU = os.environ.get("LUAU") or os.path.join(os.path.expanduser("~"), ".cache", "jeux_outils", "bin", "luau")
ORDRE = ["Events", "Contribution", "Hatch", "CoupTimeline", "Rng", "Nombres", "Zones", "Force", "Renaissance", "Chance", "Lancer", "Profil", "Migrations", "Achats", "Politique", "Incubation", "Fusion", "Butin", "Flags", "ArretDoux", "Perfect", "AntiTriche", "Tutoriel", "Quetes", "Admin", "Analytics", "Serveur", "Simu"]
DATA = ["Techniques", "Coups", "TutorielDonnees", "QuetesDonnees", "ButinMonstres"]
def bundle(spec):
    parts = ["--!nonstrict", "local LOADED = {}", "local PARENT = setmetatable({}, { __index = function(_, k) return LOADED[k] end })",
             "local script = { Parent = PARENT }", "local function require(x) return x end"]
    for nom in ORDRE:
        if not os.path.exists(os.path.join(CORE, nom + ".luau")): continue
        src = open(os.path.join(CORE, nom + ".luau"), encoding="utf-8").read().replace("--!nonstrict", "")
        parts.append(f"LOADED.{nom} = (function()\nlocal script = {{ Parent = PARENT }}\n{src}\nend)()")
    for nom in DATA:
        base = os.path.join(HERE, "..", "..", "src", "BigHit", "Shared", "Data")
        if os.path.isdir(os.path.join(base, nom)):          # module-dossier (init.luau + enfants), comme Rojo
            kids = sorted(f[:-5] for f in os.listdir(os.path.join(base, nom)) if f.endswith(".luau") and f != "init.luau")
            for k in kids:
                code = open(os.path.join(base, nom, k + ".luau"), encoding="utf-8").read().replace("--!nonstrict", "")
                parts.append(f"LOADED.{nom}_{k} = (function()\n{code}\nend)()")
            enfants = ", ".join(f"{k} = LOADED.{nom}_{k}" for k in kids)
            code = open(os.path.join(base, nom, "init.luau"), encoding="utf-8").read().replace("--!nonstrict", "")
            parts.append(f"LOADED.{nom} = (function()\nlocal script = {{ Parent = PARENT, {enfants} }}\n{code}\nend)()")
        elif os.path.exists(os.path.join(base, nom + ".luau")):
            code = open(os.path.join(base, nom + ".luau"), encoding="utf-8").read().replace("--!nonstrict", "")
            parts.append(f"LOADED.{nom} = (function()\n{code}\nend)()")
    parts.append(open(os.path.join(HERE, spec), encoding="utf-8").read())
    out = os.path.join(os.environ.get("TMPDIR", "/tmp"), "bundle_bighit_" + spec); open(out, "w", encoding="utf-8").write("\n".join(parts)); return out
if __name__ == "__main__":
    spec = sys.argv[1] if len(sys.argv) > 1 else "events_spec.luau"
    r = subprocess.run([LUAU, bundle(spec)], capture_output=True, text=True, errors="replace")
    sys.stdout.write(r.stdout); sys.stderr.write(r.stderr); sys.exit(r.returncode)

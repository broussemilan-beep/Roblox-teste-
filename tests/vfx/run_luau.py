#!/usr/bin/env python3
"""Exécute tests/vfx/vfx_spec.luau avec le vrai `luau` (modules purs SlashTimeline + ArcMath assemblés)."""
import os, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "..", "..", "src", "VFX", "SlashEvolution")
LUAU = os.environ.get("LUAU") or os.path.join(os.path.expanduser("~"), ".cache", "jeux_outils", "bin", "luau")
parts = ["--!nonstrict"]
for nom in ("SlashTimeline", "ArcMath"):
    code = open(os.path.join(SRC, nom + ".luau"), encoding="utf-8").read().replace("--!strict", "")
    parts.append(f"local {nom} = (function()\n{code}\nend)()")
parts.append(open(os.path.join(HERE, "vfx_spec.luau"), encoding="utf-8").read())
out = os.path.join(os.environ.get("TMPDIR", "/tmp"), "bundle_vfx_spec.luau")
open(out, "w", encoding="utf-8").write("\n".join(parts))
if not os.path.exists(LUAU):
    sys.exit(f"luau introuvable ({LUAU}) : installe-le (src/Combat/README.md) ou définis LUAU=/chemin/luau")
r = subprocess.run([LUAU, out], capture_output=True, text=True)
sys.stdout.write(r.stdout); sys.stderr.write(r.stderr); sys.exit(r.returncode)

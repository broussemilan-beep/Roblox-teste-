#!/usr/bin/env python3
"""Recolle les morceaux produits par decouper_pour_claude.ipynb et vérifie l'empreinte SHA-256.

    python3 vfx/tools/recoller.py <dossier contenant nom.part00, nom.part01, ..., nom.sha256> [--out fichier]
"""
import argparse, glob, hashlib, os, sys

ap = argparse.ArgumentParser()
ap.add_argument("dossier")
ap.add_argument("--out")
a = ap.parse_args()
sha_files = glob.glob(os.path.join(a.dossier, "*.sha256"))
assert sha_files, "Pas de fichier .sha256 dans le dossier"
attendu, nom, taille, n = open(sha_files[0]).read().split()
parts = sorted(glob.glob(os.path.join(a.dossier, f"{nom}.part*")))
assert len(parts) == int(n), f"{len(parts)} morceaux trouvés, {n} attendus"
out = a.out or os.path.join(a.dossier, nom)
h = hashlib.sha256()
with open(out, "wb") as f:
    for p in parts:
        b = open(p, "rb").read(); h.update(b); f.write(b)
ok = h.hexdigest() == attendu and os.path.getsize(out) == int(taille)
print(("OK" if ok else "ÉCHEC") + f" : {out} ({os.path.getsize(out) / 1e6:.1f} Mo), sha256 {'identique' if ok else 'DIFFÉRENT'}")
sys.exit(0 if ok else 1)

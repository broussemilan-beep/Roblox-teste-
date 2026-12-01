# src/Combat : la brique combat d'INK FIGHTERS

- `Shared/Core/` : le CŒUR, du Luau pur (aucun service Roblox), testé hors Studio.
  - `Rules.luau` : règles figées (v24 + décisions de Milan 14-18/11).
  - `Roster.luau` : les 6 persos (GÉNÉRÉ par `systeme_combat/tools/gen_roster.py` depuis `contrat_systeme/durees_reference.json` et l'annexe).
  - `LockOn.luau` : verrouillage de cible (choix, validation, rotation limitée).
  - `Sim.luau` : simulation déterministe à 60 Hz (actions, contacts datés, défense, statuts, films, contres, ultime, 2v2).
- À venir : `Server/` (habillage Roblox : remotes, Bridge, PV), `Client/` (animations, caméra, HUD, verrouillage).

## Tester
```
python3 experiments/_shared/animator_brain/outils/outils_roblox.py installer      # une fois (luau, lune, rojo épinglés)
export PATH=$HOME/.cache/jeux_outils/bin:$PATH
python3 systeme_combat/tests/run_core.py core_spec.luau                           # les tests du cœur
```
Les dégâts marqués `provisional = true` dans `Roster.luau` sont des budgets provisoires (prises, ultimes, Barbare, Patch) : à régler à l'équilibrage.

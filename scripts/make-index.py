#!/usr/bin/env python3
"""Régénère library/index.json (empreinte de chaque fichier de la bibliothèque)."""
import hashlib, json, pathlib

root = pathlib.Path(__file__).resolve().parent.parent / "library"
commands = []
for folder in sorted(p for p in root.iterdir() if p.is_dir()):
    manifest = json.loads((folder / "command.json").read_text())
    assert manifest["id"] == folder.name, f"{folder.name} : l'identifiant doit être le nom du dossier"
    names = ["command.json", "run.sh" if manifest["kind"] == "script" else "prompt.md"]
    commands.append({"id": folder.name, "files": {n: hashlib.sha256((folder / n).read_bytes()).hexdigest() for n in names}})
(root / "index.json").write_text(json.dumps({"schema": 1, "commands": commands}, indent=2) + "\n")
print(f"{len(commands)} commandes")

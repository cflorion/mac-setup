#!/usr/bin/env python3
"""Build the single-file Pulse page from src/."""
from pathlib import Path
src = Path(__file__).parent / "src"
out = Path(__file__).parent / "app" / "index.html"
html = f"""<!DOCTYPE html>
<html lang="fr">
<head>
<meta charset="utf-8">
<title>Pulse</title>
<meta name="claude:search" content="Tableau de bord personnel qui prend le pouls de projets confiés à des agents de développement. Il montre ce qui attend une décision, ce qui a changé, les tâches prévues, les builds et la charge des Macs.">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<script type="application/json" id="claude-artifacts-manifest">{{"permissions": ["full-access", "menu-bar"]}}</script>
<style>
{(src / 'style.css').read_text()}</style>
</head>
<body>
{(src / 'body.html').read_text()}<script>
{(src / 'app.js').read_text()}</script>
</body>
</html>
"""
assert "</script>" not in (src / "app.js").read_text()
out.parent.mkdir(exist_ok=True)
out.write_text(html)
print(out, len(html), "bytes")

#!/usr/bin/env python3
"""Télécharge DSW (DeepSeeWeb) et MDX2JSON depuis GitHub (sans git) dans deux dossiers neufs.
Usage : python3 -I dsw-fetch.py <dossier DSW> <dossier source MDX2JSON>
  - DSW dist/         -> <dossier DSW>
  - MDX2JSON/MDX2JSON -> <dossier source MDX2JSON>/MDX2JSON  (le sous-dossier doit garder ce nom : le .inc en dépend)"""
import io, os, shutil, sys, urllib.request, zipfile

dsw_dir, mdx_dir = sys.argv[1], sys.argv[2]


def fetch(repo):
    with urllib.request.urlopen(f"https://github.com/intersystems-community/{repo}/archive/HEAD.zip", timeout=120) as r:
        return zipfile.ZipFile(io.BytesIO(r.read()))


def extract(z, subdir, dest):
    """Extrait <racine>/<subdir>/* du zip dans dest."""
    root = z.namelist()[0].split("/")[0]
    prefix = f"{root}/{subdir}/"
    for m in z.namelist():
        if m.startswith(prefix) and not m.endswith("/"):
            target = os.path.realpath(os.path.join(dest, m[len(prefix):]))
            if not target.startswith(os.path.realpath(dest) + os.sep):
                raise SystemExit(f"chemin suspect dans l'archive : {m}")
            os.makedirs(os.path.dirname(target), exist_ok=True)
            with z.open(m) as src, open(target, "wb") as out:
                shutil.copyfileobj(src, out)


extract(fetch("DeepSeeWeb"), "dist", dsw_dir)
extract(fetch("Cache-MDX2JSON"), "MDX2JSON", os.path.join(mdx_dir, "MDX2JSON"))
print("DSW et MDX2JSON téléchargés")

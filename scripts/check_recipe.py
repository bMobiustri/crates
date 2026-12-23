#!/usr/bin/env python3
"""Check a crate recipe against Apple's public iTunes Search API before shipping it.

Usage: python3 scripts/check_recipe.py Crates/Recipes/atlanta-hip-hop.json
Prints albums that Apple doesn't seem to have. The app does the real matching.
"""
import json, re, sys, time, unicodedata, urllib.parse, urllib.request


def norm(text):
    text = unicodedata.normalize("NFKD", text.replace("’", "'")).encode("ascii", "ignore").decode()
    text = re.sub(r"['`.]", "", text.lower().replace("&", " and "))
    return " ".join(re.findall(r"[a-z0-9]+", text))


def base(text):
    return norm(re.sub(r"\s*[(\[][^)\]]*[)\]]", "", text) or text)


recipe = json.load(open(sys.argv[1]))
missing = 0
for album in recipe["albums"]:
    query = urllib.parse.urlencode({"term": f"{album['artist']} {album['title']}", "entity": "album", "country": "US", "limit": 25})
    with urllib.request.urlopen("https://itunes.apple.com/search?" + query, timeout=30) as reply:
        results = json.load(reply)["results"]
    names = [norm(n) for n in [album["artist"], *album.get("aliases", [])]]
    hits = [r for r in results if base(r["collectionName"]) == base(album["title"])
            and any(n in norm(r["artistName"]) or norm(r["artistName"]) in n for n in names) and r["trackCount"] >= 6]
    if not hits:
        missing += 1
        near = "; ".join(f"{r['artistName']} - {r['collectionName']} ({r['trackCount']})" for r in results[:4])
        print(f"MISSING {album['year']} {album['artist']} - {album['title']}   nearest: {near or 'nothing'}", flush=True)
    time.sleep(3.2)  # Apple asks for roughly 20 requests a minute.
print(f"{len(recipe['albums']) - missing} of {len(recipe['albums'])} found")

#!/usr/bin/env python3
"""Reads the app logs collected by the CI (screenshots/logs-*, logs/ui-app-logs) after the v1.3 changes.

v1.3: the log keeps the server, the user name and the password (asked by the user). The CI only ever talks to the
local fake server, so the check is now:
- the test profile line is there: « Profil actif : Xtream — serveur http://127.0.0.1:8099, utilisateur demo,
  mot de passe demo »;
- no address other than the local fake server appears (127.0.0.1 / localhost), apart from the documentation
  markers written by the unit tests (example.invalid, 192.0.2.x) and the YouTube page of a trailer.
Then it prints the v1.3 evidence lines (gestures, downloads, guide, timer, categories…) for the report.
Exit code 1 when the profile line is missing or a foreign address shows up.
"""
import glob
import os
import re
import sys

PROFILE = "Profil actif : Xtream — serveur http://127.0.0.1:8099, utilisateur demo, mot de passe demo"
ALLOWED_HOSTS = {"127.0.0.1", "localhost", "example.invalid", "www.youtube.com"}
URL_RE = re.compile(r"\b[a-zA-Z][a-zA-Z0-9+.-]*://([^/\s:\"'»),;]+)")
IP_RE = re.compile(r"(?<![\d.])(\d{1,3}(?:\.\d{1,3}){3})(?![\d.])")
EVIDENCE = [
    ("Geste", r"\[Geste\]"),
    ("Téléchargement", r"\[Téléchargement\]"),
    ("Reconnexion", r"reconnexion \d/5|Reconnexion réussie|après 5 essais"),
    ("Guide", r"\[Guide\]"),
    ("Minuterie", r"\[Minuterie\]"),
    ("Catégories", r"\[Catégories\]"),
    ("Séries (badge)", r"Nouveaux épisodes|Badge « Nouveau »"),
    ("Bande-annonce", r"\[Bande-annonce\]|bande-annonce disponible"),
    ("Format / cadenas / décalage", r"Format d'image|Écran (dé)?verrouillé|Décalage des sous-titres"),
    ("Lecture dans la page (v1.5)", r"\[Intégré\]|vidéo intégrée"),
]


def ip_ok(ip: str) -> bool:
    return ip in ("127.0.0.1", "0.0.0.0") or ip.startswith("192.0.2.")


def main(dirs):
    files = []
    for d in dirs:
        files += sorted(glob.glob(os.path.join(d, "*.log")))
    if not files:
        print("::error::aucun journal de l'appli trouvé dans", dirs)
        return 1
    bad, profile_seen = [], 0
    hits = {name: [] for name, _ in EVIDENCE}
    for f in files:
        with open(f, encoding="utf-8", errors="replace") as fh:
            for n, line in enumerate(fh, 1):
                if PROFILE in line:
                    profile_seen += 1
                for host in URL_RE.findall(line):
                    if host.lower() not in ALLOWED_HOSTS:
                        bad.append(f"{f}:{n}: adresse {host}")
                for ip in IP_RE.findall(line):
                    if not ip_ok(ip):
                        bad.append(f"{f}:{n}: IP {ip}")
                for name, rx in EVIDENCE:
                    if re.search(rx, line):
                        hits[name].append(f"{os.path.basename(f)}: {line.rstrip()}")
    print(f"{len(files)} journaux lus")
    print(f"Ligne du profil de test trouvée {profile_seen} fois : {PROFILE}")
    for name, lines in hits.items():
        print(f"--- {name} : {len(lines)} ligne(s)")
        for l in lines[:40]:
            print("   ", l[:300])
    ok = True
    if profile_seen == 0:
        print("::error::la ligne « Profil actif » du profil de test manque dans le journal")
        ok = False
    if bad:
        for b in bad[:30]:
            print("::error::adresse autre que le faux serveur local :", b)
        ok = False
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:] or ["screenshots"]))

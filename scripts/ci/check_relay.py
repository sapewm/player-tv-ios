#!/usr/bin/env python3
"""v1.4: proof of the remote activation in the app logs and in the local relay's log.

Usage: check_relay.py <relay e2e app logs> <relay.log> <other app log folders…>
- the relay end-to-end UI test (RelayUITests) left in its app log: the start line with the code and the relay, the
  profile received then the usual « Profil actif » line, the box emptied, the unreadable body (HMAC), the form filled
  in after a refusal, Oui and Non in Réglages; each body handled once (2 « profil reçu … Maison » for 2 bodies);
- the screenshots (other folders): « Activation à distance désactivée » for the build without relay address, and the
  polling stopped after the (shortened) hour;
- relay.log: the time between two GETs of the same box (every 10 s while waiting).
Exit code 1 when a required line is missing.
"""
import glob
import os
import re
import statistics
import sys

PROFILE = "Profil actif : Xtream — serveur http://127.0.0.1:8099, utilisateur demo, mot de passe demo (nom « Maison »)"


def lines_of(dirs):
    out = []
    for d in dirs:
        for f in sorted(glob.glob(os.path.join(d, "*.log"))):
            with open(f, encoding="utf-8", errors="replace") as fh:
                out += [(os.path.basename(f), l.rstrip("\n")) for l in fh]
    return out


def main(e2e, relay_log, others):
    ok = True
    e2e_lines = lines_of([e2e])
    other_lines = lines_of(others)
    if not e2e_lines:
        print("::error::aucun journal de l'appli pour le test de bout en bout :", e2e)
        return 1

    def need(name, rx, lines, at_least=1, exactly=None):
        nonlocal ok
        hits = [f"{f}: {l}" for f, l in lines if re.search(rx, l)]
        good = len(hits) == exactly if exactly is not None else len(hits) >= at_least
        print(f"--- {name} : {len(hits)} ligne(s){'' if good else '  <-- ATTENDU ' + (str(exactly) if exactly is not None else '>= ' + str(at_least))}")
        for h in hits[:12]:
            print("   ", h[:260])
        if not good:
            print(f"::error::journal : {name}")
            ok = False
        return hits

    need("code et relais au démarrage", r"Activation à distance : code de l'appareil [0-9A-Z]{4}-[0-9A-Z]{4}, relais 127\.0\.0\.1:8787", e2e_lines)
    need("attente (une ligne au début)", r"Relais : attente d'un profil \(toutes les 10 s\)", e2e_lines)
    need("profil reçu (xtream, Maison) : un par corps envoyé (bon, puis identifiants faux)",
         r"Relais : profil reçu \(xtream, nom « Maison »\)", e2e_lines, exactly=2)
    need("profil actif après la réception", re.escape(PROFILE), e2e_lines)
    need("boîte vidée", r"Relais : boîte vidée", e2e_lines, at_least=3)
    need("identifiants faux : formulaire pré-rempli", r"Relais : vérification refusée, formulaire pré-rempli", e2e_lines)
    need("corps d'un autre code : illisible", r"Relais : profil illisible \(HMAC\)", e2e_lines, exactly=1)
    need("Réglages : Oui", r"Relais : profil accepté \(Oui\)", e2e_lines)
    need("Réglages : profil M3U ajouté", re.escape("Profil actif : M3U — adresse http://127.0.0.1:8099/get.php") + r".*\(nom « Liste Bureau »\)", e2e_lines)
    need("Réglages : Non", r"Relais : profil refusé \(Non\), rien ne change", e2e_lines)
    errs = [l for _, l in e2e_lines if "Relais : erreur réseau" in l]
    print(f"--- erreurs réseau vers le relais : {len(errs)}")
    for l in errs[:5]:
        print("   ", l[:200])

    # The « profil reçu » line is followed by the usual « Profil actif » line.
    for i, (f, l) in enumerate(e2e_lines):
        if "Relais : profil reçu (xtream, nom « Maison »)" in l:
            following = [x for _, x in e2e_lines[i + 1:i + 8]]
            if any(PROFILE in x for x in following):
                print("Ordre vérifié : « profil reçu » puis « Profil actif » :")
                print("   ", l[:200])
                print("   ", next(x for x in following if PROFILE in x)[:200])
                break
    else:
        print("::error::la ligne « Profil actif » ne suit pas « profil reçu »")
        ok = False

    if other_lines:
        need("build sans adresse de relais", r"Activation à distance désactivée \(pas d'adresse de relais\)", other_lines)
        need("attente arrêtée (heure raccourcie pour la capture)", r"Relais : attente arrêtée au bout de", other_lines)
        need("captures : profil reçu puis boîte vidée", r"Relais : boîte vidée", other_lines)

    # Polling rhythm, from the relay's own log: « 12:00:01 GET /v1/box/59d798e13eb62da1… → 404 ».
    gets = {}
    if os.path.exists(relay_log):
        with open(relay_log, encoding="utf-8", errors="replace") as fh:
            for l in fh:
                m = re.match(r"(\d\d):(\d\d):(\d\d) GET /v1/box/([0-9a-f]+)", l)
                if m:
                    t = int(m.group(1)) * 3600 + int(m.group(2)) * 60 + int(m.group(3))
                    gets.setdefault(m.group(4), []).append(t)
    gaps = []
    for box, ts in gets.items():
        gaps += [b - a for a, b in zip(ts, ts[1:]) if 0 < b - a < 120]
    if gaps:
        print(f"--- relais : {sum(len(v) for v in gets.values())} GET sur {len(gets)} boîte(s) ; écart médian entre deux GET "
              f"d'une même boîte : {statistics.median(gaps)} s (min {min(gaps)}, max {max(gaps)})")
    else:
        print("::warning::relay.log : aucun GET relevé")
    return 0 if ok else 1


if __name__ == "__main__":
    if len(sys.argv) < 3:
        print(__doc__)
        sys.exit(2)
    sys.exit(main(sys.argv[1], sys.argv[2], sys.argv[3:]))

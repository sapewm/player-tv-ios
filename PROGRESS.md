ÉTAT : EN COURS

# Player TV iOS — suivi de la nuit du 4 au 5 décembre 2026

## Étape en cours
Étape 1 : squelette du projet (XcodeGen, workflow GitHub Actions, appli minimale) et premier build sur le runner macOS.

## Prochaine action
Écrire project.yml, le workflow `ios.yml` et l'appli minimale ; pousser ; `gh run watch`.

## Plan
1. Squelette + workflow vert (build simulateur, tests, IPA non signée).
2. v0.1 : connexion Xtream / M3U, listes Live / Films / Séries, lecture AVPlayer (HLS, MP4 ; live Xtream en .m3u8). Release v0.1.
3. v0.2 : favoris, historique, reprise, épisode suivant, ⏮ / ⏭, recherche, Réglages, FR / EN / AR, ambiances.
4. v0.3 : lecteur VLCKit en repli pour les formats qu'AVPlayer ne lit pas (.ts brut, .mkv, .avi).
5. Captures iPhone / iPad avec un faux serveur Xtream, vérifiées.
6. v1.0 : Release avec l'IPA, LIVRAISON-IOS.md, ligne dans RECAP.md. Puis v1.1… si le temps le permet.

## Décisions
- Tablette mise en pause : commit « WIP v1.5 tablette — pause pour iOS » (80c4aca) dans `C:\TV\iptv-tablette`.

## Problèmes
(aucun pour l'instant)

ÉTAT : EN COURS

# Player TV iOS — suivi de la nuit du 4 au 5 décembre 2026

## Étape en cours
Étape 2 : premier build de l'appli complète (v0.1 → toutes les fonctions écrites d'un coup) sur le runner macOS.

## Prochaine action
Suivre le run CI du commit « Appli complète » (`gh run watch`), corriger les erreurs de compilation,
puis vérifier les captures et publier la Release v0.1 avec l'IPA.

## Plan
1. ✅ Squelette + workflow vert (build simulateur, tests, IPA non signée) — run du 4 déc. 23:2x.
2. v0.1 : connexion Xtream / M3U, listes Live / Films / Séries, lecture. Release v0.1.
3. v0.2 : corrections après lecture des captures (mise en page iPhone / iPad, arabe).
4. ✅ (avancé) VLCKit validé sur une branche d'essai : lecture .ts et .mkv en test sur simulateur.
5. Captures iPhone / iPad avec un faux serveur Xtream (`tools/fake_xtream.py`), vérifiées.
6. v1.0 : Release avec l'IPA, LIVRAISON-IOS.md, ligne dans RECAP.md. Puis v1.1… si le temps le permet.

## Décisions
- Tablette mise en pause : commit « WIP v1.5 tablette — pause pour iOS » (80c4aca) dans `C:\TV\iptv-tablette`.
- Lecteur : AVPlayer pour HLS / MP4 (PiP, AirPlay), MobileVLCKit 3.7.5 (build officiel VideoLAN, téléchargé
  et vérifié par empreinte sha256 dans la CI) pour .ts, .mkv, .avi… ; repli automatique d'un moteur à l'autre,
  et pour le direct Xtream : .m3u8 d'abord, puis .ts avec VLC si refusé.
- MobileVLCKit est une librairie **dynamique** : elle doit être embarquée dans l'IPA (sinon l'appli se ferme
  au lancement sur iPhone). La CI vérifie maintenant que chaque librairie @rpath est bien dans `Frameworks/`.
- Toutes les fonctions (favoris, reprise, épisode suivant, recherche, Réglages, FR/EN/AR, ambiances) écrites
  avant le premier build complet, plutôt qu'en trois versions : un seul aller-retour CI de ~15 min au lieu de trois.
- Captures : faux serveur Xtream local, données inventées, vidéos de test générées (aucun accès au vrai serveur).
- IP de test dans les tests unitaires : plage de documentation RFC 5737 (192.0.2.x), autorisée par le scan.

## Problèmes
(aucun bloquant)

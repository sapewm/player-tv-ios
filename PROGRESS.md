ÉTAT : EN COURS

# Player TV iOS — suivi de la nuit du 4 au 5 décembre 2026

## Étape en cours
Étape 3 : v0.2 (corrections vues sur les captures + zapping ⏮ / ⏭ en direct).

## Prochaine action
Suivre le run CI de la v0.2 (`gh run watch`), revoir les captures iPhone / iPad, publier la Release v0.2,
puis préparer la v1.0 (copie des captures dans `captures/`, LIVRAISON-IOS.md, ligne RECAP.md).

## Plan
1. ✅ Squelette + workflow vert (build simulateur, tests, IPA non signée) — run du 4 déc. 23:2x.
2. ✅ v0.1 publiée (Release GitHub, run 47443083302 vert, 15 tests OK, IPA 51 Mo avec VLCKit embarqué,
   copie dans `dist/`). Captures vérifiées : connexion, listes, recherche, fiches, lecture AVPlayer et VLC,
   favoris, Réglages, arabe, gros catalogue (70 000 films chargés en 3,4 s).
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

- Captures gardées sur le PC (`captures/`, ignoré par git) : le dépôt public ne grossit pas de 50 Mo d'images.
- v0.2 : logo retiré des barres du haut (iOS 26 le tronquait), filtre des catégories en simple champ (la
  recherche de la barre latérale chevauchait le titre sur iPad), dates et état du compte dans la langue choisie,
  affiches sur 3 colonnes en iPad portrait, texte d'aide des favoris adapté au tactile, liste chargée une seule
  fois au démarrage, ⏮ / ⏭ changent de chaîne en direct.

## Problèmes
(aucun bloquant)

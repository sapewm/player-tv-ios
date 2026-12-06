ÉTAT : v1.5 PRÊTE SUR LA BRANCHE v15 (pas de tag ni de Release ; IPA dans out-v15\)

# v1.5 (6 déc. 2026) — lecteur dans la fiche film / épisode
- Demande : pause, barre de progression, options sans plein écran ; plein écran = double toucher.
  (Android fait la même chose à part.)
- Branche `v15` (depuis `v14`). Version 1.5.0 (8). Pas de tag, pas de Release, main non touché.
- Code : `App/Sources/Player/InlinePlayer.swift` (vue, couche toucher simple / double, démo -PTInline /
  -PTInlineDemo), `AppModel.inline` + `playInline` / `stopInline` / `showFullscreen` / `leaveFullscreen`,
  `PlayRequest.shared` (le plein écran reprend le même PlayerController : même flux, même position),
  `EngineHost(active:)` (une seule vue tient la vidéo), menus audio / sous-titres / vitesse partagés
  (`TrackSections`, `SpeedOptions`), `Strings15.swift`. Fiches : `CatalogTab.swift` (film), `SeriesTab.swift`.
- Choix : direct, favoris et téléchargés restent en plein écran direct ; double toucher en plein écran inchangé
  (±10 s / pause) ; pas d'épisode suivant automatique tant que la vidéo est en pause (changement).
- Faux serveur : film 5038 « Horizon Lointain (6 min) » en HLS. Tests : `UITests/InlineUITests.swift` (film,
  épisode), étape CI « Inline player » (résultat à la fin du job pour garder IPA et captures), captures 60-65.
- Run 47662016773 : compilation et tests unitaires OK, film vert ; épisode rouge (barre à 3:00 = générique,
  épisode suivant parti en pause) ; bandes noires au-dessus et au-dessous de la vidéo. Corrigé dans 3279c57.
- Run 47669024881 **vert** sur 3279c57 : 48 tests unitaires, InlineUITests (2/2), testFilmGestures,
  testLiveZapping, smoke, relais ; IPA 1.5.0 (8) sha256 36a1be45…bee3a, PTRelayURL = vars.RELAY_URL (contrôle
  OK). Captures (41) regardées, copiées dans `captures/v1.5/` ; IPA dans `out-v15/`.
- Reste : essai sur un vrai iPhone ; publication (tag / Release) quand l'utilisateur le demande.


# v1.4 (5 déc. 2026) — activation à distance par code
- Référence : C:\TV\iptv-relay\SPEC-RELAY.md (relais, cryptographie, comportement, journal, tests).
- Branche `v14` (depuis main = v1.3). Version 1.4.0 (7). Pas de Release ni de tag v1.4 tant que l'adresse du
  relais n'existe pas ; pas de fusion dans main.
- Code : `App/Sources/Core/Relay.swift` (code, clés, ouverture, interrogation, empreintes), écran de connexion
  (code, aide, état, copie au toucher, formulaire pré-rempli), Réglages (code, « Recevoir un profil », Oui / Non),
  `Strings14.swift`. Adresse : Info.plist `PTRelayURL` = `$(RELAY_URL)`, vide par défaut.
- Tests : `Tests/RelayTests.swift` (vecteurs), `UITests/RelayUITests.swift` (bout en bout), captures 50-57,
  `scripts/ci/check_relay.py`. Relais local : copies dans `tools/relay/` (le dossier `tools/` existait déjà en
  minuscules : `Tools/relay` et `tools/relay` seraient le même dossier sous Windows et macOS).
- Run 47547388441 : compilation, 11 tests RelayTests et 4 tests RelayUITests réussis (profil actif 10,4 s après
  l'envoi, /__boxes vide), captures revues ; seule l'étape « Remote activation in the logs » a échoué : journal
  de l'appli non copié (simulateur éteint par xcodebuild, get_app_container impossible). Corrigé (boot avant copie).
- Run 47554136110 **vert** sur b1fc02d : 48 tests unitaires, 4 tests RelayUITests (profil actif
  11,5 s après l'envoi, /__boxes vide), check_relay.py OK, IPA 1.4.0 (7) avec PTRelayURL vide. testFilmGestures
  (v1.3, étape non bloquante) a échoué une fois sur le cadenas, réussi au run précédent : instable, sans lien.
- Captures v1.4 (28) toutes ouvertes et regardées, copiées dans `captures/v1.4/`. LIVRAISON-IOS.md à jour
  (mot de passe vide sur la capture XCUITest relais-3, titre de section sous la barre, cas limite « dernier
  profil supprimé pendant la réception » non corrigé).
- Reste : créer le relais (Cloudflare), puis la variable du dépôt RELAY_URL, tag v1.4 et Release.


# v1.3 (5 déc. 2026) — livrée
- Étape : lecture du SPEC v1.6 et du code faite ; plan : journal + téléchargements + gestes d'abord, puis reconnexion, zapping, guide, minuterie, catégories/PIN, badge, format, sous-titres, cadenas, bande-annonce.
- Branche de travail : `v13` (fusion dans main à la fin, sans force).
- Code écrit (non compilé) : journal (profil en clair), téléchargements (Downloads.swift, DownloadsUI.swift),
  gestes (Gestures.swift), lecteur (reconnexion, zapping, guide, minuterie, format, cadenas, décalage VLC),
  catégories + PIN, badge Nouveau, bande-annonce, Réglages. Faux serveur : down=1, catégorie adulte de test.
  Tests unitaires V13Tests, tests UI des gestes, contrôle CI des journaux (check_logs.py), captures 20 à 48.
- Runs : 47506139297, 47506389192, 47511787467, 47513770092 en échec (compilation, débit, VLC qui bloquait la
  fin des tests) ; 47515724130 vert (37 tests, 1 Mo/s mesuré à 1,11 Mo/s, reprise 206) mais captures v1.3 restées
  sur le profil M3U (films vides) et test UI des gestes fait sur le film de 6 s (fini trop tôt).
- af2d1d1 : run 47519693226 vert ; 3 tests UI réussis (x2, recul, bord, cadenas, zapping, chaîne précédente
  vus dans le journal ; glisser luminosité / volume et pincer non reçus par XCUITest en paysage). Captures revues :
  alerte Photos (photos-add après photos) sur 43-48, session d'arrière-plan en échec -1 sur le simulateur,
  reconnexion trop lente avec VLC (25 s) pour la capture 29.
- Runs suivants : 47523694829 annulé (remplacé), 47524213273 vert (commandes restées affichées après un
  démarrage lent : corrigé), 47528692675 vert (glisser vertical pris pour horizontal : corrigé ; tous les gestes
  vus ensuite), 47532755106 vert (test du débit sauté : serveur lent à répondre ; 416 sur un fichier déjà complet :
  corrigé).
- Run final 47536825750 vert sur 1f76b66 (37 tests, 1 Mo/s mesuré à 1,11 Mo/s, 3 tests UI : tous les gestes
  vus dans le journal ; captures 20-48 revues). main avancé en fast-forward, tag v1.3 (runs en double
  47541017009 et 47541020377 annulés), Release v1.3 (IPA 1.3.0 (6), MobileVLCKit dans Frameworks/,
  sha256 3f5b9427…f9b2), copie dans dist/, captures dans captures/ (76), LIVRAISON-IOS.md à jour.
- Reste à essayer sur un vrai iPhone : voir LIVRAISON-IOS.md, « Ce qui n'a pas pu être vérifié ».


# Player TV iOS — suivi de la nuit du 4 au 5 décembre 2026

## Étape en cours
Aucune : v1.2 livrée le 5 déc. vers 8 h 40 (Release v1.2, IPA sha256 991d5ec1…, `dist/PlayerTV-unsigned.ipa`).

## Prochaine action
Attendre les essais de l'utilisateur sur un vrai iPhone (Sideloadly) et son journal (LIVRAISON-IOS.md, « Journal »).

## Plan
1. ✅ Squelette + workflow vert (build simulateur, tests, IPA non signée) — run du 4 déc. 23:2x.
2. ✅ v0.1 publiée (Release GitHub, run 47443083302 vert, 15 tests OK, IPA 51 Mo avec VLCKit embarqué,
   copie dans `dist/`). Captures vérifiées : connexion, listes, recherche, fiches, lecture AVPlayer et VLC,
   favoris, Réglages, arabe, gros catalogue (70 000 films chargés en 3,4 s).
3. ✅ v0.2 publiée (run 47446041255 vert, captures revues : dates FR/AR, grille iPad, barres corrigées).
4. ✅ (avancé) VLCKit validé sur une branche d'essai : lecture .ts et .mkv en test sur simulateur.
5. ✅ Captures iPhone / iPad avec un faux serveur Xtream (`tools/fake_xtream.py`), vérifiées, copiées dans `captures/` (28).
6. ✅ v1.0 publiée vers 1 h 10 (run 47449415194 vert, commit cfc375c, IPA sha256 2f46caa0…, version 1.0.0 vérifiée
   dans l'Info.plist), copiée dans `dist/`, LIVRAISON-IOS.md écrit, ligne iOS ajoutée dans `C:\TV\iptv\RECAP.md`.
7. ✅ v1.1 publiée le 5 déc. vers 8 h (run 47452452808 vert, terminé après le redémarrage du PC par Windows Update à
   1 h 29) : écran toujours allumé pendant la lecture, double-tap −10 / +10 s, commandes de l'écran verrouillé.
8. ✅ v1.2 publiée (run 47492365007 vert, commit d758697, 22 tests unitaires + test UI au doigt réussis, IPA
   1.2.0 (5) avec UIFileSharingEnabled vérifié) : journal complet (plantages écrits sur-le-champ, fin de
   l'exécution précédente, vie de l'appli, mémoire, réseau, coupures du lecteur, MetricKit), dossier Journal
   visible dans Fichiers / iTunes. Plantages de test vus dans le journal (iPhone : exception + SIGTRAP ; iPad :
   exception, le 2e essai trop court sur iPad, attente portée à 11 s). Captures (38) dans `captures/`.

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
- v1.0 publiée tôt (vers 1 h) plutôt qu'à 4 h 30 : la livraison est assurée, la suite se fait en v1.1.
- Captures gardées sur le PC (`captures/`, ignoré par git) : le dépôt public ne grossit pas de 50 Mo d'images.
- v0.2 : logo retiré des barres du haut (iOS 26 le tronquait), filtre des catégories en simple champ (la
  recherche de la barre latérale chevauchait le titre sur iPad), dates et état du compte dans la langue choisie,
  affiches sur 3 colonnes en iPad portrait, texte d'aide des favoris adapté au tactile, liste chargée une seule
  fois au démarrage, ⏮ / ⏭ changent de chaîne en direct.

## Problèmes
- M3U : tout va dans Live (pas de films ni séries pour ce type de profil), comme prévu.
- Le PC a redémarré à 1 h 29 (mise à jour Windows 11 26H2) : session de nuit arrêtée, reprise le matin.

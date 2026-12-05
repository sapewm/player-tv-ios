# Player TV pour iPhone et iPad — livraison

**Version : v1.2** (iOS 16 ou plus, iPhone et iPad).

- Fichier à installer : `C:\TV\iptv-ios\dist\PlayerTV-unsigned.ipa` (≈ 51 Mo, même fichier que
  `PlayerTV-v1.2-unsigned.ipa`). Empreinte SHA-256 (aussi dans `dist\PlayerTV-unsigned.ipa.sha256`) :
  `991d5ec19f2f12f4b583e8a324c7acd3ad3a5271418ea9cbb46245ef778a60b9`
- Les versions précédentes restent à côté, pour un retour arrière :
  - `PlayerTV-v1.1-unsigned.ipa` (SHA-256 `8a907bf24fedf550d7cd1b9c67e5499fcec992c0ee5bb2c11b6d74b864a65a59`) ;
  - `PlayerTV-v1.0-unsigned.ipa` (SHA-256 `2f46caa0136bb21d5e6460de5fc627b480d1aaf15962ad911603ac7fa9885741`).
- Les mêmes fichiers sont sur les pages des versions :
  https://github.com/sapewm/player-tv-ios/releases/tag/v1.2 (et `v1.1`, `v1.0`).
- Les captures d'écran vérifiées (iPhone et iPad) sont dans `C:\TV\iptv-ios\captures\`.
- Une nouvelle version s'installe **par-dessus** l'ancienne avec Sideloadly (étape 3) : profils, favoris,
  reprises et réglages sont gardés.

## Nouveautés

**v1.1**
- L'écran reste allumé pendant la lecture, y compris avec le lecteur VLC (.ts, .mkv).
- **Double-tap** à gauche de la vidéo : recule de 10 s ; à droite : avance de 10 s ; au milieu : pause.
- Titre et commandes (lecture, pause, précédent, suivant) sur **l'écran verrouillé** et dans le centre de contrôle.

**v1.2**
- **Journal beaucoup plus complet**, pour comprendre une panne après coup (voir « Journal » plus bas) :
  - les **plantages** sont écrits au moment même (avec l'endroit du code) ;
  - au démarrage suivant, le journal dit **comment s'est terminée l'exécution précédente** : normalement, en
    arrière-plan, par un plantage, ou brutalement à l'écran (mémoire saturée, appli bloquée) et quelle vidéo
    était ouverte ;
  - la vie de l'appli : arrière-plan, retour, écran verrouillé, manque de mémoire, chaleur, économie d'énergie,
    type de réseau (Wi-Fi, données mobiles, aucune connexion), son interrompu (appel), casque ou AirPlay ;
  - le lecteur : moteur utilisé, temps de démarrage, **coupures** (quand, combien de temps), fin de la vidéo,
    suivant / précédent, pistes choisies, débit mesuré, erreurs du flux ;
  - les **rapports d'iOS** (plantage, blocage, démarrage lent) quand iOS les fournit.
- Le journal est visible dans l'app **Fichiers** et depuis le PC ; « Partager le journal » envoie tous les jours
  gardés (3 jours) et les rapports d'iOS.
- Le modèle exact de l'appareil et sa mémoire sont notés au démarrage.

## Installer l'appli sur ton iPhone (ou iPad), pas à pas

Il te faut un PC Windows, le câble de l'iPhone et ton identifiant Apple habituel. Il est gratuit et ne
demande aucun abonnement développeur. Compte environ 15 minutes la première fois.

1. **Télécharge Sideloadly** depuis le site officiel **sideloadly.io** (bouton *Download*, version Windows)
   et installe-le. Ne passe pas par winget : son paquet a une empreinte de fichier fausse.
   Sideloadly a besoin d'iTunes et d'iCloud « version site Apple » (pas ceux du Microsoft Store). S'il te le
   signale, installe-les depuis les liens qu'il affiche.
2. **Branche l'iPhone** au PC avec le câble et déverrouille-le. Quand il demande s'il doit faire confiance à cet
   ordinateur, touche **« Faire confiance »** puis tape ton code.
3. **Installe l'appli avec Sideloadly.**
   - Ouvre Sideloadly : ton iPhone apparaît en haut à gauche.
   - Dans **Apple account**, tape ton identifiant Apple.
   - **Glisse le fichier** `C:\TV\iptv-ios\dist\PlayerTV-unsigned.ipa` sur le grand logo IPA, puis clique
     **Start**.
   - Tape le mot de passe de ton identifiant Apple quand il le demande. Si tu as la double authentification,
     tape aussi le code reçu.
   - Attends le message « Done ».
4. **Active le mode développeur** sur l'iPhone (iOS 16 et plus) : *Réglages > Confidentialité et sécurité >
   Mode développeur*, puis activer.
   - L'iPhone redémarre ; confirme ensuite « Activer ».
   - Si la ligne n'apparaît pas, touche une fois l'icône Player TV : iOS ajoute alors la ligne.
5. **Fais confiance au profil** : *Réglages > Général > VPN et gestion de l'appareil*, touche ton identifiant
   Apple sous « App de développeur », puis **« Faire confiance »**.
6. **Saisis ton profil Xtream** : ouvre **Player TV**, choisis **Xtream Codes**, puis tape l'adresse du serveur
   avec son port (par exemple `http://adresse:port`), l'utilisateur et le mot de passe. Touche **Connecter**.
   - L'appli vérifie le compte, puis charge Live, Films et Séries.
   - La première fois, un gros catalogue peut prendre un moment.
   - Ensuite, les listes sont gardées sur l'iPhone : l'ouverture est immédiate, et elles sont remises à jour
     toutes les 6 h.

### Les limites de l'installation gratuite
- **7 jours.** Avec un identifiant Apple gratuit, l'appli ne s'ouvre plus au bout de 7 jours.
  - Il suffit de **refaire l'étape 3** (rebrancher, Start) : l'appli est réinstallée par-dessus et **garde
    tes profils, favoris, reprises et réglages**.
  - Sideloadly peut aussi le faire tout seul en Wi-Fi s'il reste ouvert sur le PC (option *Automatic refresh*).
- **3 applis au maximum** installées de cette façon en même temps sur un même iPhone, et 10 « App ID »
  nouveaux par semaine.
- Ça ne coûte rien et ne crée aucun compte.

### Si quelque chose coince
- **L'appli se ferme dès qu'on l'ouvre** : le mode développeur (étape 4) ou la confiance du profil (étape 5)
  manque, ou les 7 jours sont passés (refais l'étape 3).
- **Sideloadly affiche une erreur de connexion Apple** : retape le mot de passe. Avec la double authentification,
  attends le code sur l'iPhone.
- **Une vidéo ne se lance pas** : *Réglages > Redémarrer la connexion*, puis réessaie.
  - Si ça ne passe toujours pas, envoie-moi le journal (voir ci-dessous).
- **L'appli se ferme toute seule, se fige ou coupe la vidéo** : rouvre-la une fois (c'est ce redémarrage qui
  écrit dans le journal comment elle s'est arrêtée), puis envoie-moi le journal.

### Journal : comment me le transmettre
Le journal ne contient ni adresse de serveur, ni IP, ni identifiant : tu peux me le donner tel quel. Il garde
les 3 derniers jours. Trois façons de le récupérer :
1. **Depuis l'appli** : *Réglages > Partager le journal*, puis AirDrop, Mail, WhatsApp, « Enregistrer dans
   Fichiers »… On peut aussi le lire directement : *Réglages > Journal de l'appli*.
2. **App Fichiers** de l'iPhone : *Parcourir > Sur mon iPhone* (ou *Sur mon iPad*) *> Player TV > Journal*. Un
   fichier par jour (`ptv-AAAA-MM-JJ.log`), plus les rapports d'iOS (`diagnostic-ios-….json`) s'il y en a.
3. **Sur le PC, avec iTunes** (déjà installé) : brancher l'iPhone, cliquer sur l'icône de l'iPhone en haut à
   gauche, puis *Partage de fichiers > Player TV*, sélectionner le dossier **Journal** et cliquer *Enregistrer*
   (par exemple dans `C:\TV\iptv-ios\journal-iphone`). Je peux ensuite le lire directement.
- Si ton abonnement n'autorise **qu'une connexion à la fois**, ne regarde pas sur deux appareils en même temps
  et ferme les autres lecteurs IPTV qui pourraient tourner.

## Ce qui marche (vérifié sur les simulateurs iPhone et iPad d'Apple)

Tout a été construit et testé automatiquement sur les Mac de GitHub (Xcode 26.6, iOS 26.5). J'ai utilisé
un **faux serveur Xtream** monté pour l'occasion : chaînes, films et séries inventés, vidéos de test. Le vrai
serveur n'a jamais été contacté.

- **Connexion** Xtream Codes ou playlist M3U, plusieurs serveurs possibles (Réglages > Mes serveurs : choisir,
  modifier, supprimer, ajouter). Le compte est vérifié avant d'être enregistré. Les identifiants sont gardés
  dans le trousseau de l'iPhone.
- **Live, Films, Séries.** Chaque onglet a ses catégories (barre latérale sur iPad, écran précédent sur iPhone).
  On y trouve aussi « Récemment regardés », « Récemment ajoutés » et « Favoris », plus une **recherche**
  (accents et majuscules ignorés, lettres arabes unifiées).
- **Gros catalogues.** J'ai fait un essai avec **70 000 films** : ils sont téléchargés et affichés en 3 à 5 s.
  Les listes sont gardées sur l'appareil et rouvertes en quelques millisecondes. Le tri et la recherche se
  font hors de l'affichage, donc l'écran ne gèle pas.
- **Fiche film** : synopsis, « Reprendre à … » ou « Lire depuis le début », bouton favori.
- **Fiche série** : synopsis, saisons, épisodes avec barre de progression, bouton « Reprendre » sur le bon
  épisode.
- **Lecteur** plein écran, en paysage sur iPhone.
  - Deux moteurs : **AVPlayer**, pour le HLS .m3u8 et le MP4, avec image dans l'image et AirPlay ; et **VLC**,
    pour le .ts, le .mkv et l'.avi.
  - Essai réussi : un direct HLS lu par AVPlayer, et un film .mkv lu par VLC (vidéo prête en 0,5 à 3 s).
  - Si un moteur échoue, l'autre prend le relais. En direct Xtream, le .m3u8 est essayé d'abord, puis le .ts
    avec VLC.
  - Commandes : lecture et pause, −10 / +10 s, barre de progression, ⏮ / ⏭ (épisode précédent ou suivant, et
    chaîne précédente ou suivante en direct), choix de la piste audio et des sous-titres, vitesse.
  - « Passer l'intro », et **épisode suivant automatique** pendant le générique de fin (durée réglable).
- **Favoris** : ajout et retrait par appui long sur une chaîne, un film ou une série, ou depuis les fiches.
  Dans l'onglet Favoris, on retire en glissant la ligne vers la gauche ou avec « Modifier ».
  **Reprise** de lecture et **historique**, que l'on peut effacer par section.
- **Réglages** :
  - compte (état, date d'expiration, connexions) ;
  - « Actualiser les listes » et « Redémarrer la connexion » ;
  - ordre des listes ;
  - langue audio et sous-titres par défaut ;
  - générique de fin ;
  - vitesse ;
  - langue ;
  - ambiance ;
  - journal.
- **Français, anglais, arabe.** En arabe, tout passe de droite à gauche.
- **Ambiances** Jour, Soirée et Nuit, ou Auto selon l'heure. L'appli reprend le logo et les couleurs Player TV
  (Encre et Lagon).
- **Journal** sans URL, ni IP, ni identifiant (vérifié par un test automatique), gardé 3 jours, visible dans
  l'app Fichiers. Essai fait sur les simulateurs : l'appli a été **plantée exprès deux fois** (une exception,
  puis une erreur fatale Swift) ; à chaque redémarrage, le journal a bien noté le plantage précédent. Une exécution arrêtée de force pendant
  qu'elle était à l'écran est elle aussi signalée au démarrage suivant (« arrêtée BRUTALEMENT »).
- **Playlist M3U** : les chaînes et leurs catégories s'affichent dans Live (essai fait). Une playlist M3U ne
  dit pas ce qui est film ou série : tout va dans Live, Films et Séries restent vides avec ce type de profil.
- **Reprise et épisode suivant** (essai v1.2) : un épisode repris à 2:50 passe tout seul à l'épisode suivant
  au début du générique de fin.
- **Un test « au doigt »** sur le simulateur iPhone (v1.2) : connexion, ouverture d'une chaîne, un toucher
  cache puis affiche les commandes, bouton Retour, retour à la liste. Réussi.
- **22 tests automatiques** au vert (15 en v1.0). Ils couvrent :
  - les lecteurs M3U et Xtream, y compris les réponses « bancales » des serveurs ;
  - les identifiants uniques dans une playlist M3U (le bug des doublons de la version Android est évité) ;
  - l'ordre naturel des épisodes ;
  - le nettoyage du journal ;
  - la règle de reprise ;
  - les favoris ;
  - la lecture .ts et .mkv par VLC ;
  - le journal (v1.2) : écriture immédiate en cas de plantage, dossier visible dans Fichiers, diagnostic de
    la fin de l'exécution précédente.

## Ce qui n'a pas pu être vérifié sans iPhone

- **L'installation réelle avec Sideloadly.** L'IPA est construite comme il faut (non signée, VLC embarqué et
  vérifié), mais seul un vrai iPhone le confirmera.
- **Ton vrai serveur Xtream**, que je n'ai pas contacté, comme demandé. À vérifier demain :
  - que la connexion passe ;
  - que tout ton catalogue (des dizaines de milliers de chaînes, films et séries) se charge ;
  - que le direct démarre en .m3u8, ou bascule bien en .ts.
- **Les vitesses réelles.** Le premier chargement dépend du serveur et de la connexion de l'iPhone ; les
  mesures de cette nuit viennent d'un Mac.
- **L'image dans l'image, AirPlay, le son écran verrouillé, les commandes de l'écran verrouillé, le
  double-tap ±10 s** : le code est là, mais le simulateur ne permet pas de les tester vraiment.
- **Le journal sur un vrai iPhone** :
  - le dossier dans l'app Fichiers et dans iTunes (réglage présent dans l'IPA, vérifié, mais pas affiché sur
    un vrai appareil) ;
  - les rapports d'iOS (MetricKit) : iOS ne les fournit pas au simulateur, et peut-être pas à une appli
    installée par Sideloadly. Les plantages restent notés par l'appli elle-même dans tous les cas.
- **Le choix des pistes audio et des sous-titres** sur de vrais films à plusieurs langues : les vidéos de test
  n'ont qu'une piste.

## Décisions prises cette nuit

- **Appli SwiftUI native** universelle iPhone et iPad, iOS 16 minimum. Le projet est généré par XcodeGen et
  compilé par GitHub Actions (runners macOS standard).
- **VLC (MobileVLCKit 3.7.5)** est le build officiel de VideoLAN, vérifié par son empreinte.
  - C'est une librairie dynamique : elle est **embarquée dans l'IPA**. Sans elle, l'appli se fermerait au
    lancement.
  - Une vérification automatique empêche désormais ce piège.
  - Elle fait passer l'IPA de 0,1 à 51 Mo. Le prix est acceptable : sans VLC, les .ts et .mkv ne seraient pas
    lus.
- **Toutes les fonctions écrites avant le premier build complet** au lieu de trois versions successives.
  Chaque aller-retour de build dure 15 à 25 min.
- **Captures prises avec un faux serveur** aux données inventées. Elles sont gardées sur le PC, pas dans le
  dépôt public.
- **Rien de personnel dans le dépôt public.** Chaque envoi est vérifié automatiquement : pas d'adresse de
  serveur, ni d'IP, ni d'identifiant.
- **v1.0 publiée vers 1 h du matin**, plutôt qu'au dernier moment, pour que la livraison soit assurée. La suite
  se fait en v1.1 sans casser la v1.0.

## Détails techniques (pour plus tard)

- Dépôt : https://github.com/sapewm/player-tv-ios (copie locale `C:\TV\iptv-ios`).
- Chaque envoi sur `main` lance le workflow `.github/workflows/ios.yml`. Il enchaîne XcodeGen, les tests sur
  simulateur, l'IPA non signée et les captures iPhone et iPad. L'IPA et les captures sont téléchargeables en
  artefacts.
- `tools/fake_xtream.py` est le faux serveur Xtream (utilisateur et mot de passe `demo`). L'option `BIG=1`
  sert à l'essai à 70 000 films.
- `tools/gen_strings.py` régénère les textes FR, EN et AR à partir de ceux de la version Android.

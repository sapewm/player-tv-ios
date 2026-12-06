# Player TV pour iPhone et iPad — livraison

**Version installable : v1.3** (iOS 16 ou plus, iPhone et iPad).

> **v1.5 (lecteur dans la fiche du film ou de l'épisode) : prête sur la branche `v15`, pas publiée** (pas de
> tag ni de Release). IPA 1.5.0 (build 8) : `C:\TV\iptv-ios\out-v15\PlayerTV-unsigned.ipa`, SHA-256
> `36a1be455a1c0d1ca52003986601dee27882b886498721a54b93ea22acbbee3a` (run CI 47669024881, vert). Elle contient
> aussi la v1.4 ; l'adresse du relais (variable du dépôt `RELAY_URL`) est maintenant dans l'IPA. Voir « v1.5 ».
>
> **v1.4 (activation à distance par code) : prête sur la branche `v14`, pas encore publiée.** Elle attend
> l'adresse du relais (compte Cloudflare à créer). Tant que cette adresse n'existe pas, une IPA v1.4 serait
> identique à la v1.3 pour l'utilisateur : la fonction est entièrement cachée. Voir « v1.4 » plus bas.

- Fichier à installer : `C:\TV\iptv-ios\dist\PlayerTV-unsigned.ipa` (≈ 52 Mo, même fichier que
  `PlayerTV-v1.3-unsigned.ipa`). Empreinte SHA-256 (aussi dans `dist\PlayerTV-unsigned.ipa.sha256`) :
  `3f5b94270269e08905d451df9f779b95d5712f56cece4340f34222a814c4f9b2`
- Les versions précédentes restent à côté, pour un retour arrière :
  - `PlayerTV-v1.2-unsigned.ipa` (SHA-256 `991d5ec19f2f12f4b583e8a324c7acd3ad3a5271418ea9cbb46245ef778a60b9`) ;
  - `PlayerTV-v1.1-unsigned.ipa` (SHA-256 `8a907bf24fedf550d7cd1b9c67e5499fcec992c0ee5bb2c11b6d74b864a65a59`) ;
  - `PlayerTV-v1.0-unsigned.ipa` (SHA-256 `2f46caa0136bb21d5e6460de5fc627b480d1aaf15962ad911603ac7fa9885741`).
- Les mêmes fichiers sont sur les pages des versions :
  https://github.com/sapewm/player-tv-ios/releases/tag/v1.3 (et `v1.2`, `v1.1`, `v1.0`).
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

**v1.3**
- **Téléchargements** (films et épisodes, bouton ⬇ sur les fiches, « Télécharger la saison » sur une série) :
  - un seul à la fois ; une fenêtre dit la taille, le temps estimé et la place libre avant de commencer ;
  - *Réglages > Téléchargements* : **vitesse maximale** 1 Mo/s (par défaut), 3, 5 Mo/s ou Illimitée, et
    **Wi-Fi seulement** (oui par défaut) ;
  - **avec une vitesse limitée, l'appli doit rester ouverte** : le téléchargement se fait au premier plan et
    l'écran reste allumé (un bandeau le rappelle). En **« Illimitée »**, iOS continue même appli fermée ;
  - il se met **en pause pendant que tu regardes une vidéo** (une seule connexion sur le compte), puis reprend
    là où il en était ; s'il est refusé ou coupé, il réessaie toutes les 5 min (nombre d'essais limité) ;
  - **où vont les fichiers** : les **.mp4 / .m4v / .mov vont dans Photos**, album « Player TV » (iOS demande
    l'accès à Photos la première fois). Les **autres formats (.mkv, .ts, .avi…) vont dans Fichiers > Sur mon
    iPhone > Player TV > Téléchargements** : ceux-là **disparaissent si tu supprimes l'appli** ;
  - un .mp4 à plusieurs langues est réécrit pour ne garder que la langue audio par défaut (moins lourd) ;
  - onglet **Favoris > Téléchargés** : progression, lecture **hors connexion**, annuler, réessayer, supprimer
    (supprimer ici supprime aussi le fichier ou la vidéo de Photos).
- **Gestes dans le lecteur** :
  - doigt maintenu **à droite** : lecture **x2** tant que le doigt reste ; **à gauche** : recul rapide (l'image
    change toutes les 2 s en streaming) ; pas en direct ;
  - glisser vertical **à droite : luminosité** (remise comme avant en sortant du lecteur), **à gauche : volume** ;
  - en direct, glisser **horizontal** : chaîne suivante / précédente, avec un bandeau ; bouton
    **« Chaîne précédente »** pour revenir à la dernière chaîne regardée ;
  - **pincer** : remplir l'écran / ajuster ; menu ⋯ > **Format d'image** : Ajuster, Remplir, Zoom, 16:9, 4:3 ;
  - **cadenas** : bloque l'écran (les touchers ne font plus rien) ; appui long sur le cadenas pour débloquer ;
  - aucun geste ne démarre sur les bords de l'écran (pour ne pas gêner ceux d'iOS) ; toucher court et
    double-tap ±10 s inchangés.
- **Reconnexion automatique** si le flux coupe : 5 essais au plus (2, 5, 10, 30, 30 s), « Reconnexion… (n/5) »
  à l'écran, puis le message d'erreur avec « Réessayer ».
- **Guide des programmes** en direct : programme en cours et suivant sur la ligne de la chaîne et dans le
  lecteur (demandé au serveur seulement à l'affichage, gardé 30 min).
- **Minuterie** (menu ⋯ du lecteur) : 30, 60, 90 min ou fin de l'épisode / du film ; une minute avant, un
  bandeau « Arrêt dans 1 min » avec **« Continuer »**.
- **Catégories masquées ou verrouillées** (*Réglages > Catégories*) : une catégorie masquée disparaît des
  listes et de la recherche ; une catégorie verrouillée demande un **code PIN** (4 chiffres, demandé une fois
  par ouverture de l'appli). L'appli propose de verrouiller les catégories « adultes » (XXX, Adult, +18…).
- **Badge « Nouveau »** sur une série favorite quand le serveur y a ajouté des épisodes ; il part quand on
  ouvre la série.
- **Sous-titres** (*Réglages > Sous-titres*) : taille et fond. Décalage ±0,5 s dans le lecteur, seulement pour
  les vidéos lues par VLC (.mkv, .ts…).
- **Bande-annonce** : bouton « ▶ Bande-annonce » sur la fiche d'un film ou d'une série quand le serveur en
  donne une. Il ouvre YouTube (l'appli, sinon le navigateur) ; rien ne se lance tout seul.
- **Journal** : il contient désormais **l'adresse du serveur, ton identifiant et ton mot de passe** (pour que
  je puisse reproduire un problème). Un avertissement l'indique dans les Réglages (FR, EN, AR).
- **Nouveau dans les Réglages** : *Sous-titres* (taille, fond), *Téléchargements* (vitesse maximale, Wi-Fi
  seulement, où vont les fichiers), *Catégories* (masquer, verrouiller, code PIN), et l'avertissement du journal.
  Dans le lecteur, menu ⋯ : format d'image, minuterie, décalage des sous-titres (VLC).
- Pas fait : le **mode nuit** (compression du son) — VLCKit ne permet pas de l'activer proprement en cours de
  lecture et AVPlayer n'a pas de compresseur simple.

**v1.4** (branche `v14`, pas encore publiée — version 1.4.0, build 7)
- **Activation à distance par code.** Sur l'écran de connexion (aucun profil), sous le titre :
  « **Code de cet appareil : K7P2-9XQM** », avec l'aide « Donne ce code à la personne qui gère ton abonnement :
  le profil arrivera tout seul ici. » et l'état « En attente d'un profil… ».
  - Le gestionnaire tape ce code dans l'appli PC avec le serveur, l'utilisateur et le mot de passe, puis
    « Envoyer ». En **10 à 20 s**, le profil est vérifié, enregistré et actif, comme une saisie manuelle.
  - **Toucher le code le copie** (pour l'envoyer par message).
  - Si le serveur refuse les identifiants reçus, le **formulaire est pré-rempli** avec ce qui a été reçu et
    l'erreur habituelle s'affiche : on peut corriger à la main.
  - L'appli interroge le relais toutes les 10 s pendant 10 min, puis toutes les 60 s, et **s'arrête au bout
    d'1 h** (« Attente arrêtée. Touche ici pour relancer. ») ; seulement quand l'écran est visible et l'appli
    au premier plan. Le serveur IPTV n'est jamais contacté pour ça.
- **Réglages > Activation à distance** (quand un profil existe déjà) : le code et le bouton **« Recevoir un
  profil »** (3 min au plus, compte à rebours, « Arrêter »). À la réception : « Ajouter le profil « Nom »
  (serveur …) et l'utiliser ? » **Oui** / **Non**. Un profil existant n'est jamais remplacé sans ce Oui.
- **Sécurité** : le relais ne voit ni le code, ni le serveur, ni l'utilisateur, ni le mot de passe (seulement
  un identifiant de boîte et un contenu chiffré AES-256 + HMAC, clés tirées du code). Chaque profil reçu n'est
  traité qu'une fois ; la boîte est vidée dès que le profil est enregistré (ou refusé).
- **Journal** : « Activation à distance : code de l'appareil …, relais … » au démarrage (ou « Activation à
  distance désactivée (pas d'adresse de relais) »), puis « Relais : attente d'un profil (toutes les 10 s) »,
  « Relais : profil reçu (xtream, nom « … ») » suivi de la ligne « Profil actif » habituelle, « Relais : boîte
  vidée », « Relais : profil illisible (HMAC) », « Relais : erreur réseau … (nouvel essai dans N s) ».
- **Adresse du relais** : fixée à la compilation (Info.plist `PTRelayURL`, réglage `RELAY_URL`), jamais écrite
  dans le dépôt. Pour publier la v1.4 : créer le relais (Cloudflare), puis la **variable du dépôt `RELAY_URL`**
  (Settings > Secrets and variables > Actions > Variables) ; la CI la met dans l'IPA et vérifie qu'elle y est.
  Le code de l'appareil est gardé tant que l'appli n'est pas désinstallée.

**v1.5** (branche `v15`, pas encore publiée — version 1.5.0, build 8)
- **Lecture dans la fiche** d'un film ou d'une série, sans passer en plein écran. Rien ne démarre tout seul à
  l'ouverture de la fiche : la vidéo se lance avec **▶ Lecture** (ou « Reprendre à … », « Lire depuis le début »)
  sur un film, avec le bouton de lecture ou **la ligne d'un épisode** sur une série. Elle s'affiche en haut de
  la fiche (16:9, toute la largeur ; la fiche défile dessous).
- **Un toucher sur la vidéo** : affiche ou cache les commandes (elles se cachent seules 4,5 s après pendant la
  lecture) :
  - ⏯ pause / lecture, −10 s et +10 s, ⏮ / ⏭ (épisode précédent / suivant) pour une série ;
  - la **barre de progression** : toucher un endroit ou glisser le rond ; position / durée affichées ;
  - le bouton **options** (bulle) : **piste audio**, **sous-titres** et **vitesse**, les mêmes menus qu'en
    plein écran ;
  - **⛶ plein écran** et **✕** (arrête la vidéo ; la fiche propose ensuite « Reprendre à … »).
- **Double toucher sur la vidéo** : **plein écran**, à la même position et dans le même état (en pause reste en
  pause). C'est la même lecture (une seule connexion sur le compte), pas une nouvelle. En plein écran, rien ne
  change (double toucher à gauche / au milieu / à droite : −10 s / pause / +10 s, gestes, cadenas…). Le bouton
  **Retour** du plein écran ramène à la fiche, **à la nouvelle position**. Un double toucher ne compte jamais
  aussi comme un toucher simple. Sur la fiche d'un film en lecture, le gros bouton devient « ⛶ Plein écran ».
- **Une seule vidéo à la fois** : quitter la fiche (retour, autre onglet, autre catégorie), changer de profil
  ou lancer une autre vidéo arrête la lecture dans la fiche. Les **téléchargements se mettent en pause** pendant
  cette lecture, comme en plein écran.
- **Séries** : l'épisode en cours a une petite icône de son dans la liste ; au générique de fin, l'épisode
  suivant démarre **dans la fiche** ; la reprise et « Reprendre à … » marchent comme avant. **Changement** :
  quand la vidéo est **en pause**, glisser la barre dans le générique ne lance plus l'épisode suivant ; il part
  au ▶ (avant, il partait même en pause).
- **Direct (chaînes)**, **Favoris** et **Téléchargés** : la lecture s'ouvre toujours directement en plein
  écran, comme avant (pas de fiche pour une chaîne).
- Textes en français, anglais et arabe (« Touche la vidéo pour les commandes · double toucher : plein écran »).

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
**Attention (depuis la v1.3) : le journal contient l'adresse de ton serveur, ton identifiant et ton mot de
passe.** Ne l'envoie qu'à quelqu'un de confiance (moi). Il garde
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

**Vérifié en v1.5** (run CI 47669024881 vert sur la branche `v15`, commit 3279c57 ; faux serveur Xtream ;
captures dans `C:\TV\iptv-ios\captures\v1.5\`, 41 images, toutes regardées) :
- **Tests « au doigt »** `InlineUITests` sur le simulateur iPhone, film « Horizon Lointain (6 min) » (HLS ajouté
  au faux serveur) et épisode 1 de « Brigade du Lagon » (6 min), **les deux réussis** :
  - rien ne se lance à l'ouverture de la fiche ; ▶ lance la vidéo **dans la fiche**, pas en plein écran ;
  - les commandes se cachent seules, **un toucher** les affiche, un deuxième les cache ;
  - **⏯** : le bouton passe de « Pause » à « Lecture » et le **temps ne bouge plus** (0:21 puis 0:21 4 s après) ;
  - **barre** : toucher au milieu 0:21 → **3:00**, glisser jusqu'aux 3/4 3:00 → **4:30** (épisode : 0:15 → 1:48,
    puis → 2:42), toujours en pause ;
  - **options** : le menu montre Audio (« Aucune piste disponible » : vidéo de test à une piste), Sous-titres
    (Désactivé) et Vitesse ;
  - **double toucher** : plein écran **à la même position** (4:30 → 4:30), **toujours en pause**, commandes
    toujours affichées (le toucher simple n'a pas été pris ; le journal n'a aucune ligne « Toucher » entre le
    double toucher et « Plein écran ») ;
  - en plein écran, barre au quart → 1:30, **Retour** : la fiche reprend **à 1:30**, en pause ; ▶ : la lecture
    repart dans la fiche (1:30 → 1:34) ;
  - film : **✕** arrête, la fiche propose « Reprendre à 1:35 » ;
  - épisode : en pause dans le générique (4:11), **pas** d'épisode suivant ; ▶ : **l'épisode 2 démarre tout
    seul dans la fiche** ; puis ⏭ : épisode 3.
- **Captures iPhone et iPad** (FR, AR, EN en ambiance jour) : fiche film et fiche épisode avec la vidéo et ses
  commandes, pause + barre déplacée (2:30), plein écran ouvert depuis la fiche, retour à la fiche (image bien
  revenue dans la fiche), **film .mkv lu par VLC** : pause, plein écran puis retour, image toujours là. Sur
  iPad, la fiche à droite de la liste des catégories, icône de son sur l'épisode en cours.
- **Non-régression** : 48 tests unitaires, `testConnectPlayAndLeave`, `testLiveZapping` et `testFilmGestures`
  (réussi cette fois ; connu pour être instable) ; tests du relais v1.4 ; captures v1.0 à v1.4 refaites
  (lecture plein écran AVPlayer et VLC, reprise et épisode suivant automatique en plein écran) ; contrôle des
  journaux (« Lecture dans la page » : 90 lignes, aucune adresse autre que le faux serveur).
- **IPA** : version 1.5.0 (8), MobileVLCKit embarqué, `PTRelayURL` = variable du dépôt `RELAY_URL` (contrôle de
  la CI réussi ; l'adresse n'est pas recopiée ici).
- Premier run 47662016773 : film vert, épisode en échec : la barre à 3:00 tombait dans le générique (les 3
  dernières minutes) et l'épisode suivant partait alors que la vidéo était en pause. Corrigé (voir v1.5).

**Vérifié en v1.4** (run CI 47554136110 vert sur la branche `v14` ; relais local `tools/relay/local.mjs` qui
exécute le vrai code du Worker, faux serveur Xtream ; captures dans `C:\TV\iptv-ios\captures\v1.4\`) :
- **Cryptographie** : 11 tests unitaires `RelayTests` réussis. Clés, identifiant de boîte et corps scellé
  identiques **octet pour octet** aux vecteurs de `tools/relay/vectors.json` (régénérés par `relay.mjs` dans la
  CI et comparés) ; ouverture ; code faux et corps modifié refusés par le HMAC ; normalisation de la saisie ;
  cadence 10 s / 60 s / arrêt à 1 h ; empreintes gardées (12 au plus).
- **De bout en bout** (test UI `RelayUITests`, vrais touchers sur le simulateur iPhone) : appli neuve, **code lu
  à l'écran**, `send.mjs` envoie le profil pour ce code, **profil actif et chaînes affichées 11,5 s après
  l'envoi** (10,4 s au run précédent), puis `/__boxes` = `[]` (boîte vidée). Journal : « Relais : profil reçu
  (xtream, nom « Maison ») » suivi de « Profil actif : Xtream — serveur …, utilisateur demo, mot de passe demo
  (nom « Maison ») », puis « Relais : boîte vidée ».
- **Identifiants faux** : formulaire pré-rempli (nom, serveur, utilisateur) avec « Identifiants refusés ou
  playlist vide. », code toujours affiché ; le mot de passe pré-rempli se voit (••••) sur les captures simctl
  `iphone-52…` et `ipad-52…`, mais le champ paraît vide sur la capture XCUITest `relais-3…` (cause non
  vérifiée, aucun test ne lit ce champ) ; le même corps n'est pas
  retraité aux interrogations suivantes (2 « profil reçu » pour 2 corps envoyés).
- **Corps scellé avec un autre code** : ignoré, une seule ligne « Relais : profil illisible (HMAC), ignoré ».
- **Réglages** : « Recevoir un profil » avec compte à rebours et « Arrêter » ; question « Ajouter le profil
  « Liste Bureau » (serveur 127.0.0.1:8099) et l'utiliser ? » ; **Oui** : profil M3U ajouté et actif, boîte
  vidée ; **Non** : rien ne change, boîte vidée (« Relais : profil refusé (Non), rien ne change »).
- **Attente arrêtée** (heure raccourcie à 12 s pour la capture) : « Attente arrêtée. Touche ici pour relancer. ».
- **Sans adresse de relais** (même appli, `PTRelayURL` vidé) : écran de connexion et Réglages identiques à la
  v1.3, journal « Activation à distance désactivée (pas d'adresse de relais) ». L'IPA de la CI contient
  `PTRelayURL` vide (version 1.4.0 (7)), vérifié par la CI.
- Rythme mesuré dans le journal du relais : **10 s** d'écart médian entre deux GET d'une même boîte.
- Captures toutes ouvertes et regardées (28) : iPhone en français, arabe (`50b`, `55b`) et anglais jour (`50c`) ;
  iPad en français seulement. Défaut visible : dans les Réglages ouverts sur la section « Activation à
  distance », son titre passe en partie sous la barre de navigation (iPhone `54`, `54b`, `55`, `relais-5/6` ;
  iPad `54`, `54b`, `55`), cosmétique.

**Vérifié en v1.3** (journaux de l'appli et captures des simulateurs, faux serveur local) :
- **Téléchargements** : fenêtre de confirmation (taille, temps estimé, place libre) ; **1 Mo/s mesuré à
  1,07–1,11 Mo/s** sur 5 s (test automatique) ; reprise après arrêt de l'appli par **HTTP Range** (« reprise à
  8,0 Mo ») ; **pause pendant une lecture** puis reprise ; refus du serveur (403, une seule connexion) puis
  **nouvel essai** réussi ; .mkv rangé dans Fichiers et **lu hors connexion** ; mp4 à deux langues **réécrit
  sans réencodage** avec la seule langue audio des Réglages (« fr » gardé sur « fra, eng ») ; en « Auto »,
  le fichier est gardé entier.
  La limite est une moyenne par blocs de 2 s : sur les petits fichiers de test (12 Mo), 3 et 5 Mo/s ont
  donné 5,6 Mo/s, car le dernier bloc n'attend pas ; seul 1 Mo/s a été mesuré sur la durée.
- **Gestes « au doigt »** (test automatique sur le simulateur iPhone) : maintien à droite = x2, à gauche =
  recul, maintien sur le bord = rien, pincer = remplir / ajuster, cadenas puis appui long pour débloquer,
  glisser en direct = chaîne suivante, maintien en direct = rien, bouton « Chaîne précédente ».
- **Reconnexion** : flux coupé par le faux serveur → « Reconnexion… (2/5) » à l'écran, essais espacés, puis
  lecture qui repart quand le serveur revient.
- **Guide** (en cours / ensuite) sur les lignes et dans le lecteur, **minuterie** (bandeau « Arrêt dans 1 min »
  avec « Continuer »), **formats** Remplir et 4:3, **catégorie verrouillée** et **code PIN**, catégorie
  adulte repérée, **badge « Nouveau »** (grille, Favoris et onglet), **bouton Bande-annonce** (films et séries
  qui en ont une), Réglages Sous-titres / Téléchargements / Catégories, avertissement du journal en arabe.
- **37 tests automatiques** au vert (22 en v1.2).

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
- **Journal** gardé 3 jours, visible dans l'app Fichiers. Depuis la v1.3 il note le serveur, l'identifiant et
  le mot de passe du profil actif (vérifié par un test automatique et sur les journaux des simulateurs, qui ne
  contiennent que le faux serveur local). Essai fait sur les simulateurs : l'appli a été **plantée exprès deux fois** (une exception,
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

**v1.5 :**
- **Sur un vrai iPhone / iPad** : rien n'a été installé. Le double toucher au doigt, la fluidité du passage en
  plein écran et retour (la vidéo change de cadre, sans nouvelle connexion) restent à essayer.
- **Ton vrai serveur** : pas contacté ; les films réels (.mkv longs, plusieurs pistes audio / sous-titres) n'ont
  pas été lus dans la fiche. Les menus audio / sous-titres sont ceux du plein écran, mais n'ont été vus qu'avec
  des vidéos de test à une seule piste.
- **Glisser la barre avec VLC** (.mkv) dans la fiche : seuls la pause, le plein écran et le retour ont été vus
  (vidéo de test de 6 s). Le déplacement a été testé avec AVPlayer (HLS).
- **iPad au doigt** : seulement des captures (les tests au doigt tournent sur l'iPhone). **iPhone en paysage**
  sur une fiche : la vidéo prend au plus la moitié de la hauteur (codé, pas de capture).
- **Image dans l'image / AirPlay** depuis la fiche : pas de bouton dans la fiche (ils sont en plein écran).
- **Minuterie** réglée en plein écran puis retour à la fiche : codé (la fiche s'arrête à l'échéance), pas testé.
- Une capture de démonstration (iphone-61) montre le plein écran en lecture au lieu de pause : l'étape « pause »
  de la démo est passée pendant le chargement. Le test au doigt prouve, lui, que la pause est gardée.

**v1.4 :**
- **Le vrai relais Cloudflare** : il n'existe pas encore. Tout a été testé avec `local.mjs`, qui exécute le code
  du Worker avec une mémoire en RAM (pas les vrais Durable Objects, ni l'expiration à 24 h).
- **L'appli PC** qui envoie le profil : remplacée dans les tests par `send.mjs` (implémentation de référence).
- **La copie du code au toucher** (presse-papiers) : codée, pas touchée par les tests.
- **« Arrêter »**, le relancement après « Attente arrêtée » par un toucher, l'arrêt quand l'appli passe en
  arrière-plan, le passage à 60 s après 10 min réelles : codés, pas vus en vrai (la cadence est vérifiée par
  un test unitaire, l'arrêt par la capture à heure raccourcie).
- **Oui suivi d'un refus du serveur** (formulaire pré-rempli depuis les Réglages) : codé, pas testé.
- **Erreurs réseau vers le relais** (10, 20, 40, 60 s) : jamais provoquées par un test. Vues par hasard au
  démarrage du simulateur : run 47547388441 (« -1001 … nouvel essai dans 10 s » puis « joignable à nouveau ») et
  run 47554136110, journal des captures iPad (« nouvel essai dans 10 s », puis « dans 20 s », puis « joignable
  à nouveau »). Le 40 s et le 60 s n'ont pas été vus.
- **Bout en bout sur iPad** : seulement des captures (les tests UI du relais tournent sur l'iPhone). Le profil
  M3U reçu sur l'écran de connexion n'est pas testé (seulement depuis les Réglages).
- **Cas limite repéré à la relecture du code, non corrigé ni testé** : si l'on supprime le dernier profil pendant « Recevoir un profil »,
  l'écran de connexion ne commence à interroger qu'après la fin des 3 min de réception, et un profil reçu
  pendant ce temps attend une question qui ne s'affiche pas sur cet écran.

**v1.3, à essayer sur ton iPhone :**
- **Photos** : l'accès complet (album « Player TV », suppression depuis l'appli). Sur le simulateur, seul
  l'accès « ajout seul » a pu être donné : la vidéo y est ajoutée sans l'album. Pas vus non plus : la
  **lecture hors connexion d'un .mp4 rangé dans Photos** (elle demande l'accès complet) et la suppression d'une
  vidéo de Photos depuis l'appli (iOS demande de confirmer).
- **Jamais touchés par les tests** (le code est là) : boutons Supprimer, Annuler et Réessayer de Téléchargés,
  saisie du code PIN, arrêt par la minuterie et « Continuer », minuterie « fin de l'épisode », Wi-Fi seulement,
  luminosité remise en sortant du lecteur, reprise à la position après une coupure d'un film, « Lecture
  impossible » après 5 essais.
- **« Illimitée » appli fermée** (session d'arrière-plan d'iOS) : sur le simulateur elle échoue tout de suite
  (« unknown error ») ; l'appli repart alors au premier plan, sans limite. Sur l'iPhone : lancer un
  téléchargement en Illimitée, fermer l'appli, vérifier qu'il avance.
- **Luminosité et volume** au glisser : le simulateur n'a ni vraie luminosité ni vrai volume.
- **La vitesse réelle** sur ton serveur, et qu'il accepte les demandes par morceaux (HTTP Range).
- **YouTube** (bande-annonce), **taille et fond des sous-titres avec VLC** (option passée à VLC, effet non vu :
  les vidéos de test n'ont pas de sous-titres), **décalage des sous-titres** (VLC seulement), rapports MetricKit.
- **Pas fait** : le mode nuit (voir Nouveautés).

**Versions précédentes :**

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

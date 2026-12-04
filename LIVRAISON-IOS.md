# Player TV pour iPhone et iPad — livraison

**Version : v1.0** · fichier à installer : `dist\PlayerTV-unsigned.ipa` (empreinte SHA-256 dans
`dist\PlayerTV-unsigned.ipa.sha256`) · aussi en téléchargement sur la page *Releases* du dépôt
https://github.com/sapewm/player-tv-ios

## Installer l'appli sur ton iPhone (ou iPad), pas à pas

Il te faut : un PC Windows, le câble de l'iPhone, ton identifiant Apple habituel (gratuit, aucun abonnement
développeur). Compte 15 minutes la première fois.

1. **Télécharge Sideloadly** depuis le site officiel **sideloadly.io** (bouton *Download* → version Windows)
   et installe-le. (Le paquet winget ne marche pas : son empreinte de fichier est fausse.)
   Sideloadly demande iTunes et iCloud « version site Apple » (pas celle du Microsoft Store) : s'il le
   signale, installe-les depuis les liens qu'il affiche.
2. **Branche l'iPhone** au PC avec le câble, déverrouille-le et touche **« Faire confiance »** quand il demande
   s'il doit faire confiance à cet ordinateur (tape ton code).
3. Ouvre **Sideloadly** : ton iPhone apparaît en haut à gauche. Dans **Apple account**, tape ton identifiant
   Apple. **Glisse le fichier** `C:\TV\iptv-ios\dist\PlayerTV-unsigned.ipa` sur le grand logo IPA, puis
   clique **Start**. Tape le mot de passe de ton identifiant Apple quand il le demande (et le code reçu
   si la double authentification est active). Attends « Done ».
4. Sur l'iPhone, **active le mode développeur** (iOS 16 et plus) : *Réglages > Confidentialité et sécurité >
   Mode développeur* → activer → l'iPhone redémarre → confirme « Activer ».
   (Si la ligne n'apparaît pas, lance une fois l'appli Player TV : iOS ajoute alors la ligne.)
5. **Fais confiance au profil** : *Réglages > Général > VPN et gestion de l'appareil* → touche ton identifiant
   Apple sous « App de développeur » → **« Faire confiance »**.
6. Ouvre **Player TV** et saisis ton profil **Xtream** : adresse du serveur (avec le port), utilisateur,
   mot de passe → **Connecter**. Les listes se chargent (la première fois ça peut prendre un moment pour
   les gros catalogues ; ensuite elles sont gardées sur l'iPhone et l'ouverture est immédiate).

### Les limites de l'installation gratuite
- **7 jours** : avec un identifiant Apple gratuit, l'appli cesse de s'ouvrir au bout de 7 jours. Il suffit
  de **refaire l'étape 3** (rebrancher, Start) : l'appli est réinstallée par-dessus, **tes réglages, favoris
  et profils sont gardés**. Sideloadly peut le faire tout seul en Wi-Fi s'il reste ouvert sur le PC
  (option *Automatic refresh*).
- **3 applis maximum** installées de cette façon en même temps sur un même iPhone, et 10 « App ID » par
  semaine.
- Ça ne coûte rien et ne crée aucun compte ; aucune autre manipulation n'est nécessaire.

## Ce qui marche

*(rempli à la livraison, voir plus bas)*

## Ce qui n'a pas pu être vérifié sans iPhone

*(rempli à la livraison)*

## Décisions prises cette nuit

*(rempli à la livraison)*

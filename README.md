# Rapporteur pour iPhone

La coquille iPhone de [lerapporteur.com](https://lerapporteur.com) — le pendant
de l'application Android (`rapporteur-mobile`) et de l'application Windows,
avec la même philosophie : **aucune logique du service dans l'application**.
Elle charge le site et lui ajoute la seule chose qu'une page web ne sait pas
faire sur un iPhone : continuer d'enregistrer **écran éteint**.

Il n'y a pas de Mac ici. Le projet Xcode est **généré** (XcodeGen, `project.yml`)
et **compilé par GitHub Actions** sur une machine macOS : chaque poussée compile
pour le simulateur (`Construire`), et le workflow `Publier sur App Store Connect`
archive, signe et téléverse le build — sans TestFlight, directement attachable
à la version soumise à l'examen. Le mode d'emploi complet est dans
[GUIDE-APPLE.md](GUIDE-APPLE.md).

## Architecture

### Version 1.1.19 — la réunion ouverte dans Rapporteur est lue

Le propriétaire, 05/12/2026 : « lance le travail des applications android et iphone », puis
« uniquement pour des réunions en ligne ouvertes dans l'application Rapporteur, et non en salle
ni relecture ». Les noms et les chiffres ne sont pas dans le son : ils sont écrits sur les
diapositives que la réunion montre. Le site les lit déjà au navigateur et dans l'application de
bureau ; sur iPhone, une page ne voit ni onglet ni écran.

- Le pont offre deux gestes de plus, les mêmes que sur Android 1.1.20 : `regarderReunion(jeton)`
  et `imageReunion(jeton)` (`pont.js`). La salle du site (`js/ecran-lu.js`, `suivreParPrises`)
  demande un regard toutes les deux secondes ; le panneau se photographie lui-même
  (`PanneauReunion.prendre` : `takeSnapshot` de la vue web de la réunion), garde l'image, et rend
  une grille de 96 × 54 luminances (`LectureReunion.grille`). La salle juge si l'écran a changé
  puis tenu, et ne redemande l'image entière (JPEG, 1 280 points au plus) que de l'écran qu'elle
  garde.
- Ce n'est PAS un enregistrement de l'écran (ni ReplayKit, ni autorisation de plus) : seul le
  panneau de la réunion est pris — rien d'autre de l'iPhone, aucune autre application.
- Les serrures, dans l'application : notre page seule ; la salle des réunions EN LIGNE
  (`…/enregistrer?mode=ligne`, `LectureReunion.salleEnLigne` — jamais en salle ni en relecture) ;
  pendant un enregistrement (`enregistreur.enCours`) ; panneau ouvert sur un service de réunion
  connu. Hors de là, la grille rendue est vide et l'image gardée est oubliée.
- Une application d'avant n'offre pas ces gestes : le site ne propose alors rien et ne lit rien.

Bancs : `tests/main.swift` (la salle en ligne, la taille de la prise, la grille — dans
`Construire`) ; `node tests/essai-pont-lecture.mjs` (le pont côté page, application simulée — dans
`Circuit audio Zoom`) ; et, dans l'iPhone simulé de `Construire`, l'application lancée avec
`-essaiLecture 1` (`EssaiLecture`, débogage seulement) photographie une vue web d'essai dont la
diapositive est jouée EN VIDÉO, comme l'écran partagé de Teams, Zoom ou Meet : le workflow échoue
si la vidéo n'est pas dans la photo. Non essayé : un vrai iPhone, une vraie réunion.

### Correction Zoom préparée le 21 octobre 2026

La prise fournit à Zoom le micro mélangé à la traduction dès `getUserMedia`,
y compris lorsque Zoom clone cette piste. L'interprète continue à recevoir le
micro brut ; la voix originale envoyée reste à 15 % pendant la traduction.
Le dernier arrêt d'une piste ou de ses clones libère le micro physique.
Teams conserve sa piste d'origine. L'injection au début du document existait
déjà sur iPhone et reste inchangée.

`tests/essai-zoom.mjs` reproduit la perte de traduction de la 1.1.16, puis vérifie
la traduction, le micro brut sans retour, le bouton muet, les clones et l'arrêt.
Ce test utilise Chromium et Web Audio avec le pont iPhone simulé : il ne remplace
pas un essai dans une vraie réunion Zoom sur iPhone. Le workflow `Construire`
vérifie séparément la compilation et le lancement iPhone/iPad.
La 1.1.16 en examen chez Apple n'est pas modifiée par ces changements de sources.

| Pièce | Rôle |
|---|---|
| `ControleurPrincipal` | Un WKWebView plein écran qui charge `lerapporteur.com/mobile`. Marque → accueil de l'application ; `/api/connexion` → fenêtre système d'authentification (ASWebAuthenticationSession) et retour par `rapporteur://connexion?billet=…` ; tarifs, caisses → jamais (version App Store) ; autres sites → Safari ; hors connexion → écran local. |
| `Pont` + `Ressources/pont.js` | Le seul pont page ↔ application. `pont.js` pose `window.rapporteurIOS` **et son alias `window.rapporteurAndroid`** : pour le site, ce nom veut dire « application mobile », ses branches Android valent, et il lit `rapporteurIOS` là où l'iPhone diffère. Appels asynchrones (`{id, action}` → `_repondre`), binaire par morceaux base64. |
| `Enregistreur` | **La capture native.** WebKit coupe le micro d'une page dès que l'écran s'éteint : l'application capte elle-même (AVAudioEngine, mode audio en arrière-plan), écrit un `.m4a` AAC 32 kbit/s mono, pousse le niveau du vu-mètre, garde les trois dernières minutes pour la sonde de parole, et rend le fichier à la page à l'arrêt — repris par la file d'attente du site comme n'importe quelle piste. |
| `ReunionsGardees` | **L'original de chaque séance, gardé jusqu'à l'envoi (1.1.16).** À l'arrêt, le fichier n'est plus effacé quand la page l'a reçu : il est rangé dans Application Support (hors sauvegardes iCloud) avec ce que l'application en sait, puis ce que la page en note (`noterReunion`). La page le redemande si sa propre copie ne se lit plus (`reunionGardee`), le liste (`reunionsGardees`) pour reprendre une réunion qu'elle a perdue, et le fait oublier une fois la réunion envoyée ou supprimée (`oublierReunion`). Ménage : plus de dix jours, puis au-delà de 2 Go, jamais la dernière. |
| `Notifications` | Notification locale quand la salle alerte d'un silence (écran éteint, c'est le seul moyen). |

Côté site (`rapporteur-web`) : la salle `/enregistrer` reconnaît `DANS_IOS`
(démarrage, pause, niveau, extrait et fichier délégués à `rapporteurIOS.capture`),
les envois partent marqués `origine: "ios"`, la boutique `appstore` masque les
achats comme `play`, et `/api/connexion?application=ios` rend le même billet
que pour Android.

## Ce qui diffère d'Android, et pourquoi

- **La réunion tenue sur l'iPhone s'ouvre DANS l'application**
  (`ouvrirReunion`, `PanneauReunion`), comme sur Android : tenue dans
  l'application Teams ou Zoom, elle garderait le micro (iOS le donne à
  l'appel) ; ouverte ici en version web, dans le panneau du haut, elle partage
  le micro avec l'enregistreur. Le panneau se présente comme Safari sur Mac :
  à un téléphone, Teams et Zoom ne proposent que leur application.
- **Pas d'achat** : règle 3.1.1 de l'App Store, comme la règle Paiements de
  Google Play. Le solde reste jugé par le serveur.
- **Fichier `.m4a`** (AAC) et non WebM/Opus : c'est ce qu'iOS encode ; le site
  le nomme `.mp4` et le serveur le transcrit comme les autres.

## Construire et publier

```
# à chaque poussée : GitHub Actions → « Construire » (simulateur, sans signature)
# publier : GitHub Actions → « Publier sur App Store Connect » → Run workflow → version
```

Secrets attendus par la publication : `APPLE_EQUIPE`, `ASC_CLE_ID`,
`ASC_EMETTEUR_ID`, `ASC_CLE_P8` — voir le guide. Identifiant du paquet :
`com.lerapporteur.mobile` (le même que sur Android : un identifiant par
plateforme, ils ne se croisent pas).

## Sécurité — ce qui est verrouillé

- Le pont n'écoute que les messages venant de `lerapporteur.com` ; une caisse
  de paiement embarquée n'obtient rien.
- `NSAppTransportSecurity` sans exception : HTTPS seulement.
- Le défi de connexion vit en mémoire : une application qui écouterait
  `rapporteur://` aurait le billet, jamais le défi.
- L'application ne lit aucun fichier de l'appareil ; le fichier de la séance
  est temporaire et supprimé dès que la page l'a repris.

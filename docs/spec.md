# Builder de commandes pour Mac - Spec V1

Nom : `ctrlclick`, validé par Ouassim.

## 1. Le produit

**Promesse : décris ta commande, elle est dans ton clic droit.**

App macOS open source. L'utilisateur dicte ou écrit ce qu'il veut automatiser. L'IA fabrique la commande, il la teste, il l'active. Il peut aussi piocher des commandes prêtes dans une bibliothèque partagée.

Trois façons d'obtenir une commande :

1. **La dicter** (micro dans l'app)
2. **L'écrire** (même champ)
3. **L'ajouter depuis la bibliothèque** (un clic)

Principes non négociables :

- Le fichier original n'est jamais modifié, écrasé ni supprimé
- Rien ne s'active sans aperçu et accord de l'utilisateur
- Chacun met sa clé API, ou un modèle local. Aucun serveur à nous, aucun compte, aucune télémétrie
- Une commande sur fichiers, une fois créée, tourne en local sans IA

### Ce qui nous distingue

Dans macOS 27, l'app Raccourcis d'Apple crée déjà un raccourci à partir d'une phrase, utilisable en action rapide dans le Finder. Substage exécute des demandes en langage courant sous la fenêtre du Finder. L'app doit donc être nettement meilleure sur quatre points :

- Fonctionne sans Apple Intelligence, avec le modèle choisi par l'utilisateur
- Test avant / après sur une copie, avant toute activation
- Commandes lisibles, modifiables et partagées dans une bibliothèque ouverte
- Outils spécialisés comme ffmpeg, pour des résultats prêts pour le web

### Hors périmètre V1

Enchaînement de commandes, déclencheurs automatiques (dossier surveillé, horaire), synchronisation entre Macs, version Windows, App Store, notes et commentaires dans la bibliothèque.

## 2. Parcours principal

1. L'utilisateur ouvre l'app et clique sur le micro : « compresse mes vidéos sous 50 Mo pour Framer »
2. La transcription s'affiche en direct et reste modifiable
3. L'IA renvoie la commande : nom, icône, phrase d'explication, types de fichiers acceptés, script. S'il manque une information qui change le résultat, elle pose **une seule** question courte
4. L'utilisateur dépose un fichier de test. L'app montre avant / après : nom, poids, dimensions, durée
5. Il peut corriger à la voix ou à l'écrit : « plutôt 20 Mo, et sans le son »
6. Il clique sur « Ajouter au clic droit »
7. Dans le Finder : clic droit sur une vidéo, la commande est là. Le résultat arrive à côté de l'original, avec une notification discrète

## 3. Interface

Direction : une vraie app Mac, minimaliste. Elle doit sembler livrée par Apple, pas être un site dans une fenêtre.

- **SwiftUI natif**, composants et matériaux système, mode clair et sombre automatiques
- **Police système**, couleur d'accent de l'utilisateur, aucune couleur de marque imposée
- **Fenêtre compacte** d'environ 720 x 520, redimensionnable, plus une icône dans la barre de menus
- Beaucoup d'air, pas de cartes encadrées partout, pas de dégradé, pas d'étincelles « IA »
- Animations courtes et système, réduites si l'option d'accessibilité est active
- Tout est faisable au clavier et lisible par VoiceOver
- Interface en français et en anglais selon la langue du système

Icônes : Lucide, intégrées en SVG (licence ISC à citer).

### Références

Avant de dessiner, ouvrir les captures officielles de chaque app. Reprendre le principe indiqué, jamais l'habillage, les icônes ou les textes.

| Référence | Ce qu'on reprend | Ce qu'on laisse | Pour quel écran |
|---|---|---|---|
| [Things 3](https://apps.apple.com/app/things-3/id904280696) | Le calme, l'espace, la ligne qui s'ouvre sur place pour montrer le détail | Les niveaux de projets et de listes | Mes commandes |
| [Raycast](https://manual.raycast.com/extensions.md) | Un champ au centre de tout, l'usage au clavier, la fiche claire avant l'ajout | La densité et l'aspect outil de développeur | Champ principal, Bibliothèque |
| [Clop](https://lowtechguys.com/clop/) | Le résultat en miniature flottante, à glisser où on veut | Le nombre de réglages | Résultat d'une commande |
| [Substage](https://www.producthunt.com/products/substage) | La sensation de faire partie du Finder | La barre toujours visible | Création, test |
| Raccourcis d'Apple | Les conventions système, le parcours « décrire puis obtenir » | L'éditeur de blocs | Création |
| [Ice](https://github.com/jordanbaird/Ice) | La présentation d'un projet open source Mac : README, captures, installation en une ligne | Rien | Dépôt GitHub |

Hiérarchie en cas de doute : conventions macOS d'abord, Things 3 ensuite, le reste après.

Test simple : si une capture d'écran peut passer pour un site web ou un tableau de bord, elle est à refaire.

### Écran 1 - Mes commandes

- En haut, un grand champ : « Que veux-tu automatiser ? », avec le micro (`mic`) à droite
- En dessous, la liste des commandes : icône, nom, types acceptés, interrupteur actif / inactif
- Au clic droit sur une ligne : modifier (`pencil`), voir le script (`code`), partager (`share`), supprimer (`trash-2`)
- État vide : le champ, plus trois exemples cliquables

### Écran 2 - Création

- Une seule colonne : demande, explication en une phrase, zone de test, résultat
- Le script est replié sous « Voir le code » (`code`)
- Ce que la commande a le droit de faire est écrit en clair, par exemple « Lit tes vidéos. Crée un nouveau fichier. Pas d'accès à Internet. »
- Bouton principal unique : « Tester », puis « Ajouter au clic droit » une fois le test réussi

### Écran 3 - Bibliothèque

- Recherche (`search`) et filtres simples : Vidéo, Images, Texte, Fichiers
- Chaque ligne : icône, nom, une phrase, auteur, bouton « Ajouter » (`plus`)
- La fiche montre le script et les permissions avant l'ajout

### Réglages (`settings`)

Fournisseur d'IA, clé, modèle, langue de dictée, raccourci global, fichier `moi.md`, lancement au démarrage. Rien d'autre.

## 4. Technique

- Swift et SwiftUI, app non sandboxée, distribuée hors App Store
- Construction avec Swift Package Manager et un script qui assemble le `.app`, pour éviter d'imposer Xcode si possible
- Cible : macOS 15 et plus. À ajuster si une API l'exige, en expliquant pourquoi

### Dictée

Reconnaissance vocale d'Apple, traitée sur l'appareil. Si la langue n'est pas disponible en local, le dire et proposer l'écrit, ne pas basculer en ligne en silence. Demander le micro uniquement au premier clic sur le micro.

### Clic droit

Piste recommandée : pour chaque commande active, l'app génère une action rapide dans `~/Library/Services`. Cette action contient toujours le même appel minimal vers l'outil interne de l'app, avec l'identifiant de la commande. La logique reste dans le dossier de la commande, jamais dans l'action rapide.

- **Fichiers** : l'action n'apparaît que sur les types acceptés
- **Texte** : l'action reçoit le texte sélectionné et le remplace
- Certaines apps ne gèrent pas bien les services sur du texte. Secours : raccourci global, copie, transformation, collage, puis restauration du presse-papiers. L'autorisation Accessibilité n'est demandée que si l'utilisateur active ce raccourci

### Format d'une commande

Un dossier par commande, dans `~/Library/Application Support/<app>/commands/<id>/` :

```json
{
  "schema": 1,
  "id": "video-framer",
  "name": { "fr": "Vidéo pour Framer", "en": "Video for Framer" },
  "description": { "fr": "MP4 léger, sous 50 Mo", "en": "Light MP4, under 50 MB" },
  "icon": "film",
  "kind": "script",
  "accepts": ["public.movie"],
  "permissions": { "network": false },
  "dependencies": ["ffmpeg"],
  "author": "clickway",
  "version": "1.0.0"
}
```

- `kind: "script"` : un fichier `run.sh`. Entrées en arguments, sorties dans `$OUT_DIR`
- `kind: "prompt"` : un fichier `prompt.md`, pour les commandes de texte. L'IA est appelée à chaque usage
- Les dépendances absentes sont détectées. L'app explique à quoi elles servent et propose l'installation, jamais sans accord

### IA

- Fournisseurs : Anthropic, tout service compatible OpenAI, Ollama en local
- Clé stockée dans le trousseau macOS. Jamais dans un fichier, un log ou un message d'erreur
- Liste des modèles lue auprès du fournisseur, aucun nom de modèle figé dans le code
- Réponse demandée en JSON structuré et validée avant affichage. En cas d'échec, une seule nouvelle tentative, puis un message clair
- Avant le premier appel, dire quel texte part et chez quel fournisseur. Pour créer une commande sur fichiers, seule la description est envoyée, jamais le contenu des fichiers

`moi.md` : contexte personnel facultatif (métier, ton, règles), utilisé uniquement par les commandes de texte. Il reste local et n'est jamais inclus dans un partage.

## 5. Sécurité

L'IA écrit du code qui s'exécute sur le Mac, et la bibliothèque contient du code écrit par des inconnus. La protection doit venir de l'exécution elle-même, pas seulement d'une liste de mots interdits.

1. L'app copie les fichiers d'entrée dans un dossier temporaire
2. Le script tourne sur ces copies, sans accès en écriture ailleurs et sans réseau par défaut
3. L'app, et non le script, déplace le résultat à côté de l'original
4. Si le nom existe déjà, elle ajoute un numéro. Elle n'écrase jamais
5. Délai maximal, bouton d'arrêt, nettoyage du dossier temporaire

En complément :

- Arguments passés séparément, jamais collés dans une chaîne shell. Tester espaces, accents, apostrophes et noms commençant par `-`
- Refus de `sudo`, du téléchargement suivi d'une exécution, et de tout accès au trousseau
- Une commande de la bibliothèque arrive inactive. Sa mise à jour redemande l'accord si le script ou les permissions changent

Limite à écrire dans le README : une commande ajoutée reste du code. L'isolation réduit le risque, elle ne remplace pas la relecture.

## 6. Bibliothèque partagée

- Un dossier `library/` dans le dépôt GitHub, un sous-dossier par commande
- Un index généré automatiquement, avec l'empreinte de chaque fichier. L'app vérifie l'empreinte avant l'ajout
- « Partager » prépare le dossier de la commande et ouvre la page de contribution GitHub. Rien n'est envoyé automatiquement
- Chaque contribution est vérifiée par des tests automatiques, puis relue par un humain
- La bibliothèque fonctionne hors ligne avec la dernière version connue

### Commandes livrées

| Commande | Icône | Type | Comportement |
|---|---|---|---|
| MOV vers MP4 | `file-video` | script | H.264 et AAC, lisible partout |
| Vidéo pour Framer | `film` | script | Vise une qualité, avec 50 Mo comme plafond. Si le résultat est plus lourd que l'original, le signaler et ne pas le garder |
| Miniature | `image` | script | Première image de la vidéo en JPG |
| Images en WebP | `images` | script | Convertit, largeur maximale de 2400 px, n'agrandit jamais |
| Reprompt | `pen-line` | prompt | Transforme un brouillon en prompt clair |

Prompt de départ pour Reprompt :

```text
Tu réécris la demande de l'utilisateur en un prompt clair pour une IA.

- Garde son intention, sa langue et toutes ses contraintes.
- Repère le domaine et emploie le vocabulaire précis d'un professionnel de ce domaine.
- Structure seulement si la demande est assez longue pour en profiter.
- N'invente aucun fait, chiffre, préférence ou contrainte.
- S'il manque une information importante, ajoute à la fin « À préciser : » suivi des points manquants.
- Utilise le contexte personnel uniquement s'il est utile à cette demande.
- Ne réponds pas à la demande. Renvoie uniquement le prompt réécrit.
```

## 7. Étapes

1. **Vérifier les points risqués** avec de petits prototypes : action rapide générée par l'app visible dans le Finder, texte remplacé dans au moins trois apps, dictée française sur l'appareil, exécution isolée avec ffmpeg. Si une piste échoue, choisir une alternative et l'expliquer
2. **Moteur** : format, exécution isolée, commandes livrées, tests
3. **Interface** : les trois écrans avec de vraies données. **Pause : captures à valider par Ouassim**
4. **Création par IA et dictée**
5. **Bibliothèque et partage**
6. **Finition** : README en anglais avec démonstration, licence MIT, guide de contribution, version installable. **Pause : accord d'Ouassim avant de rendre le dépôt public**

## 8. La V1 est finie quand

- Une commande dictée en français arrive dans le clic droit sans ouvrir le Terminal, dépendances déjà installées
- Les cinq commandes livrées fonctionnent sur de vrais fichiers, y compris plusieurs à la fois
- Une vidéo courte et légère ne ressort jamais plus lourde
- Un script de test malveillant n'arrive ni à modifier un fichier personnel, ni à joindre Internet
- Aucun original n'est modifié dans l'ensemble des tests, même après un arrêt en cours de route
- Aucune clé n'apparaît dans le dépôt, les logs ou les fichiers de l'app
- L'app est propre en clair, en sombre, en français et en anglais

## 9. Distribution

- V1 pour Ouassim : version construite et installée directement sur son Mac
- Version publique : sans compte développeur Apple payant, macOS affiche un avertissement à l'ouverture. Décision reportée après la phase d'usage personnel

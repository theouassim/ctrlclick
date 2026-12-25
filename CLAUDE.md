# ctrlclick

App macOS (SwiftUI, Swift Package Manager) qui fabrique des commandes pour le clic droit. La spec complète est dans `docs/spec.md`.

## Règles non négociables
- L'original n'est jamais modifié, écrasé ni supprimé. Le script travaille sur une copie, l'app dépose le résultat.
- Rien ne s'active sans l'accord de l'utilisateur. L'accord porte sur l'empreinte de la commande.
- Aucun serveur, aucun compte, aucune télémétrie. Les clés vont dans le trousseau, jamais dans un fichier ou un log.
- Toute modification de `Sandbox.swift` demande un essai d'attaque dans `testIsolation`.

## Commandes
- Construire : `scripts/build-app.sh debug` (résultat dans `dist/`)
- Tester : `swift test`
- Après un changement dans `library/` : `python3 scripts/make-index.py`

## Essais sans toucher aux vraies données
`CTRLCLICK_HOME` et `CTRLCLICK_SERVICES` déplacent les données et les actions rapides.
`CTRLCLICK_DIST` construit l'app ailleurs que dans `dist/`, qui peut être en cours d'utilisation.
Une IA d'essai : fournisseur « Compatible OpenAI » avec une adresse `http://localhost:…`, sans clé.

## À savoir
- Les appels d'IA sont en HTTP direct : pas de SDK Swift officiel. La liste des modèles vient du fournisseur, aucun nom n'est écrit dans le code.
- Une action de texte ne doit jamais finir en erreur : macOS bloquerait l'app appelante. En cas d'échec, sortir avec 0 sans rien écrire.
- Dictée : `DictationTranscriber` (macOS 26). La langue doit être réservée par l'app même si elle est déjà installée.
- `input: "all"` dans `command.json` : une seule exécution avec tous les fichiers, pour les réunir.
- Partage (`Sharing.swift`) : un fichier `.ctrlclick` (JSON). `Sharing.check` est plus strict que `Validator.validate`, qui relit aussi les commandes déjà enregistrées : le durcir ferait disparaître celles de l'utilisateur.
- `AppInfo.publicRepository` est vide tant que le projet n'est pas public. Le remplir fait apparaître « Proposer à la bibliothèque ».
- Un second exemplaire de l'app lancé sans `CTRLCLICK_HOME` ferait viser ses actions rapides par les vraies commandes.

## Avancement
Faits : prototypes, moteur, trois écrans, création par IA et dictée, commandes de texte, réglages, partage par fichier, README, licence, guide.
Reste, une fois le projet public : l'adresse dans `AppInfo.publicRepository`, la mise à jour de la bibliothèque en ligne (elle suit aujourd'hui les versions de l'app), une version à télécharger. Ne rien publier sans l'accord d'Ouassim.
Jamais essayés pour de vrai : un vrai fournisseur d'IA, le micro, le raccourci global (demande l'autorisation Accessibilité), le remplacement de texte dans plusieurs apps, l'envoi par AirDrop ou Mail, les tests automatiques sur GitHub.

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

## Avancement
Faits : prototypes, moteur, trois écrans. Reste : création par IA et dictée, commandes de texte, réglages, partage, README, licence.

# ChargeWatts

Une petite app de barre des menus pour macOS : clique sur la batterie et vois à combien de watts ton Mac charge.

*A tiny native macOS menu bar app showing live charging power, consumption and battery health. The interface is in French.*

https://github.com/user-attachments/assets/1ae26243-0546-47b4-87d6-890168d0b188

*Voix de synthèse. Les apps montrées et leurs chiffres sont fictifs.*

## Ce qu'elle affiche

- la puissance de charge de la batterie, en direct ;
- la puissance reçue du chargeur, et son maximum ;
- la consommation du Mac ;
- l'autonomie ou le temps avant la charge complète ;
- la santé de la batterie, ses cycles et sa température ;
- la consommation du processeur par application.

Options : pourcentage, puissance, les deux ou icône seule dans la barre des menus, masquage de l'icône batterie d'Apple, ouverture au démarrage.

## Installation

Il faut un Mac Apple Silicon, macOS 14 ou plus récent et les outils de développement d'Apple (`xcode-select --install`).

```sh
sh build.sh
open ChargeWatts.app
```

Pour l'ouverture au démarrage, déplace d'abord l'app dans le dossier Applications.

Testée uniquement sur macOS 26.

## Fonctionnement

Du Swift natif, sans dépendance ni accès au réseau. Les données viennent du registre `AppleSmartBattery` et, pour les mesures en direct, de la puce SMC, en lecture seule. Les capteurs sont lus toutes les 2 secondes quand le menu est ouvert, et toutes les 5 secondes si la puissance est affichée dans la barre.

L'autonomie est celle de macOS. Quand il n'en donne pas, l'app l'estime (signe ≈) avec la charge réellement disponible, donc usure comprise.

La consommation par application vient du compteur d'énergie de chaque processus, moyenné sur dix secondes environ. Elle couvre le processeur, pas l'écran ni la puce graphique, et seulement les processus de l'utilisateur. Tout le reste est regroupé sur la ligne « Écran, système et reste ».

La santé est le rapport entre la capacité actuelle et celle d'origine. Elle peut différer de quelques points de celle des Réglages Système.

Les clés SMC, le rattachement des processus à leur app et le réglage qui masque l'icône d'Apple ne sont pas documentés : une mise à jour de macOS peut les casser. Pour réafficher l'icône d'Apple sans l'app :

```sh
defaults -currentHost delete com.apple.controlcenter Battery
```

## Licence

[MIT](LICENSE)

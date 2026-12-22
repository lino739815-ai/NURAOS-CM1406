# Audit du projet de référence Raye Linux / CM1406

**Référence consultée :** <https://github.com/codebutnotnerd/boot-raye-linux-on-cm1406>
**Périmètre retenu :** conserver Alpine/OpenRC et le démarrage ChromeOS existant. Ce document évalue des idées d’intégration ; il ne propose pas de migration Ubuntu ni de modification noyau/FIT.

## Ce que fait le projet Raye

Le dépôt décrit une image Ubuntu 26.04 ARM64 avec KDE Plasma et systemd, construite en CI à partir de paquets `.deb`, puis installée sur USB. Les modules du noyau ChromeOS et des éléments de firmware proviennent de la machine utilisée pour l’installation. Le premier démarrage complète l’installation du bureau quand le réseau est disponible. Le projet se déclare expérimental, indique n’avoir été testé que sur un appareil et précise que l’image préconstruite et `gpuapp` ne sont pas encore validés sur le matériel.

## Idées compatibles déjà présentes ici

| Besoin | Approche retenue dans ce dépôt |
| --- | --- |
| Distinguer eMMC, disque système et clés USB | Détecteur partagé `scripts/lib-target.sh` / `scripts/lib-usb-select.sh`, testé avec un sysfs simulé au format réel `MAJOR:MINOR`. |
| Éviter d’effacer le mauvais disque | Aucune sélection automatique : une cible ambiguë arrête l’installation ; le périphérique doit être confirmé explicitement. `/dev/mmcblk0` et le disque système sont refusés. |
| Réutiliser la détection dans les outils historiques | `tarkin_usb_disks` délègue à `tarkin_usb_candidates` au lieu de parcourir `/sys/block/sd*`. |
| Séparer préparation et écriture | Les vérifications et le parcours dry-run précèdent la confirmation et les opérations destructrices ; les suites d’installation sont exercées avec des périphériques simulés. |
| Garder une trace des erreurs et permettre la reprise | Les fonctions de rapport d’erreur et l’état de l’installateur existant restent le mécanisme de référence ; le modèle de premier démarrage Raye n’est pas copié tel quel. |

## Éléments volontairement non repris

- **Le choix automatique de l’unique clé détectée.** Le script Raye sélectionne directement le seul candidat et ne demande ensuite qu’une confirmation d’effacement. La politique de ce dépôt est plus stricte : aucun périphérique n’est choisi automatiquement.
- **Les contournements de vérification.** Le script de référence expose `UBUNTU_SKIP_GPG=1`, accepte une URL `--rootfs` sans authentification de signature et propose `FORCE_BOARD=1`. Ces modes ne deviennent pas des valeurs par défaut ici.
- **Le remplacement Alpine/OpenRC par Ubuntu/systemd.** Les unités systemd, les paquets `.deb`, le dépôt APT local et l’installation Raye de premier démarrage ne sont pas interchangeables avec le rootfs Alpine/OpenRC et son manifeste APK.
- **Les affirmations GPU ou boot.** Le README de référence décrit des limites expérimentales ; aucune réussite de démarrage ou d’accélération ne peut être extrapolée à cette image ou à un autre CM1406.
- **Les chemins de firmware propriétaires ou téléchargement de firmware.** Aucun firmware propriétaire n’est intégré ni téléchargé par cet audit.

## Correctif d’intégration relevé pendant l’audit

Le staging Alpine créait `etc/tarkin/console.env` sans y transmettre le nom d’utilisateur sélectionné. Le script de démarrage du bureau lit ce paramètre ; la valeur de `--user` pouvait donc ne pas atteindre la session. `scripts/build/rootfs-stage.sh` l’écrit désormais explicitement, et `tests/test-phase9-build.sh` vérifie sa présence dans un rootfs synthétique. Cette correction n’ajoute ni paquet, ni service systemd, ni changement de rootfs suivi dans `rootfs/`.

## Vérification réalisée

- Suite complète offline `tests/run-all.sh` : **49 suites passées** ; seule `mainline-patch-apply` est explicitement ignorée car aucun arbre source Linux n’est fourni. Aucun test matériel n’est impliqué.
- `tests/test-phase9-build.sh` : **45 réussis, 0 échec, 2 skips** ; le staging est exercé avec une archive Alpine synthétique.
- `tests/test-phase29-10b.sh` : **10/10** ; les scénarios de compatibilité sont vérifiés hors ligne, sans mesure sur l’appareil.
- `tests/test-target-detection.sh` : **14/14** ; `tests/test-phase13-installer.sh` : **37/37**.
- ShellCheck 0.9 et le lint statique couvrent **147 fichiers** dans l’arbre réconcilié.
- L’e2e s’exécute avec sysfs et commandes simulés : ce n’est ni une écriture sur une clé réelle, ni un démarrage physique.

## Limite de publication / CI

La tête publiée de la PR avait un échec du job `shellcheck`. En reproduisant ShellCheck 0.9 sur l’arbre publié, l’erreur a été identifiée dans le vérificateur de compatibilité GPU (`rootfs/usr/local/bin/tarkin-gpu-mali-compat`) : `SC2144`, test `-e` appliqué directement à un motif glob. Le fichier, absent du checkout local au début de cet audit, a été restauré depuis la tête de PR puis corrigé en testant les entrées du glob une par une. Cela conserve le même résultat attendu et évite le test unaire invalide. La passe statique locale couvre maintenant ce fichier. La CI GitHub devra être relancée sur le prochain commit pour confirmer le résultat distant.

Aucun test n’a été lancé sur le CM1406 physique. Aucune écriture matérielle n’a été effectuée.

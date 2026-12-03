# ADI-2 Volume

App de barre de menus macOS pour le RME ADI-2 DAC fs. Quand le DAC est la sortie audio par défaut, les touches volume du clavier règlent le volume du DAC lui-même, par MIDI USB.

## Fonctions

- **Touches volume** : 1 dB par appui, 0,5 dB en répétition, sur la sortie active du DAC (Line Out, Phones ou IEM).
- **Touche muet** : coupe ou rétablit le son de la sortie active. Une touche volume pendant le muet rétablit d'abord le son.
- **Barre de menus** : volume de la sortie active en dB, ou « Muet ».
- **Choix de la sortie** : Line Out, Phones ou IEM. Les sorties sans prise branchée sont grisées.
- **EQ paramétrique** : Désactivé, Manuel ou l'un des 20 presets du DAC, avec leurs noms.
- **Loudness** : activé ou coupé.

Les réglages faits sur le DAC ou dans ADI-2 Remote sont relus à chaque ouverture du menu.

## Prérequis

- Mac Apple silicon, macOS 14 ou plus récent.
- Outils en ligne de commande Xcode (`xcode-select --install`).
- RME ADI-2 DAC fs relié en USB et choisi comme sortie audio par défaut.

Testé uniquement sur l'ADI-2 DAC fs. L'interface est en français.

## Installation

```bash
git clone https://github.com/carbonimax/ADI-2-DAC-Volume.git
cd ADI-2-DAC-Volume
./build.sh
mv "build/ADI-2 Volume.app" /Applications/
open "/Applications/ADI-2 Volume.app"
```

1. Au premier lancement, accorder l'autorisation dans Réglages Système > Confidentialité et sécurité > Surveillance de l'entrée. L'app la détecte d'elle-même dans les 2 secondes.
2. Pour lancer l'app à l'ouverture de session, l'ajouter aux éléments d'ouverture dans Réglages Système > Général.

`build.sh` vérifie d'abord le protocole (`Tests/main.swift`), puis compile et signe l'app dans `build/`.

### Signature

macOS lie l'autorisation Surveillance de l'entrée à la signature de l'app. Avec une signature ad hoc, l'autorisation est perdue à chaque build. Pour signer avec votre propre identité :

```bash
SIGN_ID="<empreinte SHA-1 ou nom de l'identité>" ./build.sh
```

`security find-identity -v -p codesigning` liste les identités disponibles. Sans identité valide, `build.sh` signe en ad hoc.

## Choix de la sortie : réglage du DAC

Le DAC ne propose qu'une bascule vers la sortie branchée suivante. L'app bascule jusqu'à atteindre la sortie choisie dans le menu.

Sur le DAC, dans Device Mode, régler **Mute Line** sur **Toggle plugged**. Le réglage « Toggle Ph/Line » marche aussi, mais l'IEM n'est alors pas joignable quand une prise Phones est branchée. Avec un autre réglage, les sorties du menu restent grisées.

## Fonctionnement

- Les touches volume sont écoutées au niveau HID, en lecture seule. L'app marche donc aussi avec les apps qui interceptent ces touches, comme Lunar.
- L'app parle au DAC en SysEx sur son port MIDI USB, selon le protocole publié par RME : [adi2remote_midi_protocol.zip](https://www.rme-audio.de/downloads/adi2remote_midi_protocol.zip).
- Elle n'envoie jamais les commandes qui enregistrent ou effacent des données dans le DAC (setups, presets EQ, noms).

| Fichier | Rôle |
|---|---|
| `Sources/Protocol.swift` | Format des messages SysEx |
| `Sources/main.swift` | App de barre de menus |
| `Tests/main.swift` | Vérification du protocole, avec des octets relevés sur le DAC |
| `Icon/make-icon.swift` | Dessin de l'icône |

Journal de l'app :

```bash
/usr/bin/log show --last 10m --predicate 'subsystem == "com.millerbros.adi2volume"'
```

## Limites

- Seule la sortie active est réglée.
- Un preset renommé dans ADI-2 Remote garde son ancien nom dans le menu jusqu'à la reconnexion du DAC.
- Un preset modifié sur le DAC (état Temp) n'a pas d'entrée dans le menu : rien n'y est coché.

## Avertissement

Projet indépendant, ni affilié à RME ni approuvé par RME. RME et ADI-2 DAC sont des marques de leurs propriétaires. L'app modifie des réglages du DAC : utilisation à vos risques.

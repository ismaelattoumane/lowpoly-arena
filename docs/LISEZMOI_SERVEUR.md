# Jouer à distance avec Low Poly Arena (5 à 10 joueurs)

**Règle n°1 : tout le monde doit avoir exactement la même version du jeu** (voir le numéro sous le bouton
« REJOINDRE » du menu). Si ce n'est pas le cas, la connexion est refusée avec un message qui indique les deux versions.

Il y a trois façons de jouer à distance. Choisis selon ton cas.

| | A. Un ami héberge | B. VPN (Tailscale) | C. Serveur dédié 24 h/24 |
|---|---|---|---|
| Machine toujours allumée | non | non | **oui (à fournir)** |
| Ouvrir un port | oui (box) | **non** | oui (chez l'hébergeur) |
| Difficulté | moyenne | **facile** | moyenne |
| Coût | 0 | 0 (offre perso, à vérifier sur leur site) | 0 à quelques €/mois |

## A. Un ami héberge — le plus simple (aucune installation, aucun compte)
1. L'hôte clique **CRÉER LA PARTIE**. Le jeu ouvre tout seul le port UDP 2456 sur sa box (UPnP) et **copie un code
   d'invitation** (du type `CT9JB-TCCN2`) dans le presse-papiers. Le code reste visible pendant l'attente et dans le menu pause (Échap).
2. L'hôte envoie le code à ses amis (messagerie, Discord…).
3. Chaque ami clique **REJOINDRE → COLLER LE CODE → REJOINDRE**.

Le code contient simplement l'adresse IP publique de l'hôte et le port : pas de serveur intermédiaire. Si l'hôte relance
sa box, son IP peut changer : il envoie alors le nouveau code.
Au premier lancement, **Windows demande d'autoriser le jeu dans le pare-feu : accepter**, sinon personne ne peut entrer.

**Ça ne marche pas partout** (non testé sur une vraie box ici) :
- si l'UPnP est désactivé sur la box (à activer dans ses réglages) ;
- si le fournisseur d'accès partage une adresse IP entre plusieurs clients (cas fréquent en 4G/5G, parfois en fibre) :
  le jeu le détecte et le dit à l'hôte. Dans ces deux cas, passer par l'option B (Tailscale), ou par un hôte qui n'est pas concerné.
Il est aussi toujours possible de saisir directement une IP ou un nom de domaine à la place du code (`adresse:port` si le port change).
L'hôte joue lui aussi : 10 joueurs en tout (lui compris).

## B. VPN privé (le plus simple sans serveur)
Tailscale (ou ZeroTier) crée un réseau privé entre vos PC : **aucun port à ouvrir**.
1. Chacun installe Tailscale et rejoint le même réseau (invitation de l'hôte).
2. L'hôte lance le jeu et clique **CRÉER LA PARTIE**.
3. Les autres saisissent dans **REJOINDRE** l'adresse Tailscale de l'hôte (du type `100.x.y.z`).

## C. Serveur dédié permanent
Le serveur tourne sur une machine Linux sans écran, sans joueur : la partie existe tant que la machine est allumée,
chacun entre et sort quand il veut. Mesuré en test : **~85 Mo de mémoire, ~4 % d'un cœur** au repos, donc la plus petite
machine suffit. Le binaire Linux ne dépend d'aucune bibliothèque particulière.

### 1. Obtenir une machine
Il te faut une VM Linux (Ubuntu 22.04/24.04 conviennent) avec une **adresse IP publique** et la possibilité d'ouvrir
un port **UDP**. Choisis une région proche de vos joueurs (le ping dépend de la distance, il n'y a pas de compensation de latence).

- **Oracle Cloud « Always Free »** : offre gratuite d'une VM AMD « Micro » (x86_64) et de VM ARM (Ampere A1).
  **Attention, vérifié en décembre 2026** : Oracle a réduit l'allocation ARM gratuite (limite à 2 cœurs / 12 Go à partir
  du 18 août 2026), certaines instances ont été désactivées, et la capacité ARM est souvent indisponible dans plusieurs régions.
  Compte nécessaire (carte bancaire demandée à l'inscription). C'est gratuit mais **pas garanti dans la durée** : prévois
  une solution de secours (option A ou B).
- **N'importe quel VPS** payant : le moins cher suffit largement.
- **Un vieux PC ou Raspberry Pi chez toi**, avec redirection du port UDP 2456 (ou Tailscale installé dessus).

Quel binaire ? **Processeur Intel/AMD → `LowPolyServeur.x86_64`** ; **processeur ARM (Ampere, Raspberry Pi 4/5) → `LowPolyServeur.arm64`**.

### 2. Ouvrir le port UDP 2456 chez le fournisseur
C'est l'étape qui oublie le plus de monde. Il y a **deux** pare-feux : celui du fournisseur (site web) et celui de la machine
(géré par le script d'installation).
- **Oracle** : Réseau → ton VCN → Listes de sécurité → *Règle d'entrée* : source `0.0.0.0/0`, protocole **UDP**, port de destination **2456**.
- Autres : cherche « firewall », « security group » ou « règles réseau » dans l'interface et autorise **UDP 2456 en entrée**.

### 3. Installer (une fois)
Décompresse `LowPolyServeur_Linux.zip` sur ton PC, ouvre un terminal dans ce dossier, puis (remplace `ubuntu` et `IP` ; `scp` existe sous Windows 10/11) :
```
scp LowPolyServeur.x86_64 installer_serveur.sh lowpoly-serveur.service ubuntu@IP:~
ssh ubuntu@IP
sudo ./installer_serveur.sh ./LowPolyServeur.x86_64
```
Le script crée un utilisateur dédié, installe le service (démarrage automatique, redémarrage en cas de plantage),
ouvre le port dans le pare-feu de la machine et démarre le serveur.

### 4. Vérifier
```
sudo journalctl -u lowpoly-serveur -f        # journal en direct
```
Tu dois voir « Serveur dédié … prêt : port UDP 2456 ». Dans le jeu : **REJOINDRE** → l'IP du serveur.
Un test depuis l'extérieur (pas depuis le réseau du serveur) est le seul vrai test du pare-feu.

### Options du serveur
Fichier `/etc/lowpoly-serveur.conf`, puis `sudo systemctl restart lowpoly-serveur`. Pas d'espace dans une valeur (`_` = espace dans le nom).

| Option | Rôle | Exemple |
|---|---|---|
| `--rotation=a,b,c` | cartes jouées à tour de rôle, une par match | `--rotation=arena,warehouse,ruins` |
| `--map=id` | une seule carte | `--map=ruins` |
| `--mode=` | `elimination`, `tdm` (match à mort) ou `gungame` | `--mode=tdm` |
| `--max=N` | joueurs maximum (2 à 10) | `--max=8` |
| `--name=` | nom (visible dans le journal) | `--name=Les_copains` |
| `--port=N` | port UDP (1024–65535) ; ouvre-le aussi dans les pare-feux | `--port=2500` |

Avec un autre port, les joueurs écrivent `adresse:port` dans le menu.
Les cartes ajoutées dans `mods/maps` doivent être présentes **chez le serveur et chez tous les joueurs**.

### Nom de domaine (facultatif)
Le menu accepte un nom (`jeu.exemple.org`) à la place de l'IP. Un service de DNS dynamique gratuit (ex. DuckDNS) permet
d'en avoir un si l'IP change.


## D. Salon en ligne (école, travail, 4G : réseaux qui bloquent le UDP ou les ports entrants)
Dans ces réseaux, ni le code d'invitation (A) ni un serveur UDP ne passent. Le jeu sait aussi se connecter en **WebSocket
(TCP, port 443)** à un serveur dédié lancé avec `--transport=ws`. Le bouton **SALON EN LIGNE** du menu apparaît quand un fichier
`serveur_en_ligne.txt` (une ligne : l'adresse du salon) est placé à côté de l'exécutable.
- **Render (gratuit)** : kit prêt à l'emploi dans `LowPolyRender_kit.zip` (voir `LISEZMOI_RENDER.md`). Limites : 0,1 CPU, donc
  peu de joueurs ; endormi après 15 min d'inactivité ; non testé sur Render lui-même.
- **Ton propre serveur Linux** (section C) : ajoute `--transport=ws --port=10000` aux options, puis place un proxy TLS devant
  (par exemple Caddy avec un nom de domaine, qui obtient le certificat tout seul et transmet `wss://ton-domaine` vers
  `localhost:10000`). Les joueurs saisissent `wss://ton-domaine`. Non testé ici.

### Mise à jour du jeu
Nouvelle version = nouveau binaire pour **tout le monde** : `scp` du nouveau fichier puis
`sudo ./installer_serveur.sh ./LowPolyServeur.x86_64` (la configuration est conservée).

### Fonctionnement de la partie
- Le serveur reste en **échauffement** tant qu'il n'y a pas au moins un joueur dans chaque équipe ; quand tout le monde part, il y retourne seul.
- Les équipes sont équilibrées automatiquement. On peut rejoindre en cours de partie.
- Entre deux matchs : carte suivante de la rotation, puis nouvel échauffement.
- Un pair connecté qui ne s'inscrit pas dans les 10 s est déconnecté.

### Limites à connaître
- **Pas de mot de passe** : quiconque connaît l'adresse peut entrer. Ne diffuse l'adresse qu'à tes amis.
- Pas de commandes d'administration (exclure, changer de carte à la main) ; pour changer le mode ou les cartes, modifie le fichier de configuration et redémarre.
- Pas de compensation de latence : à fort ping, les tirs sont moins précis.
- Le serveur Windows (`serveur_windows.bat`) est fourni mais **n'a pas pu être testé** ici (test réalisé sous Linux).

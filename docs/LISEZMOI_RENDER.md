# Salon en ligne sur Render (gratuit) — pour jouer depuis l'école, le travail, la 4G

Le salon en ligne utilise une connexion **WebSocket sur le port 443** (comme un site web) : aucun port à ouvrir, aucune box
à régler, pas de UDP. C'est ce qui peut passer là où le jeu « normal » est bloqué.
Une seule personne fait cette installation, **une fois**. Les autres n'ont rien à installer en plus du jeu.

## À savoir avant de commencer (honnêteté)
- **Puissance** : le plan gratuit de Render donne **0,1 CPU et 512 Mo**. Mon serveur, mesuré dans mon environnement de test,
  consomme environ **5 % d'un cœur à vide** et **~37 % d'un cœur avec 4 joueurs qui bougent** (après optimisation ; ces chiffres
  sont gonflés par mon bac à sable à un seul cœur, mais l'ordre de grandeur est clair). Sur le plan gratuit, **attends-toi à
  des saccades dès 2-4 joueurs, et à ne pas tenir 10 joueurs**. Teste avec tes amis avant de compter dessus.
  Un plan payant de Render offre plus de CPU (voir leur page de prix) ; je ne l'ai pas testé.
- **Endormissement** : sans aucun joueur pendant 15 minutes, le service s'endort. Le premier joueur qui revient attend environ
  **1 minute** (le jeu réessaie tout seul et affiche « Réveil du salon en ligne… »). Une partie en cours le garde éveillé.
- **Le réseau peut quand même bloquer** : certaines écoles ou entreprises filtrent les sites inconnus (y compris `onrender.com`)
  ou les WebSockets. Je ne peux pas le vérifier à ta place.
- **Non testé ici** : le Dockerfile et le déploiement sur Render lui-même (pas de Docker dans mon environnement), ni la connexion
  `wss://` (TLS). Seuls le serveur WebSocket et le client ont été testés en local (`ws://`).
- Pas de mot de passe : quiconque connaît l'adresse peut entrer.

## Installation (≈ 10 minutes)
1. Crée un compte sur **github.com** et un compte sur **render.com** (vérifie sur leur site si une carte bancaire est demandée).
2. Ce dépôt GitHub contient déjà tout ce qu'il faut (`Dockerfile`, `render.yaml`, `serveur.gz.part-*`) : rien d'autre à préparer.
3. Sur Render : **New + → Blueprint** → choisis ton dépôt GitHub → **Apply**. Attends la fin du déploiement (quelques minutes).
   Si la région « frankfurt » n'est pas proposée, choisis la plus proche de vos joueurs dans le tableau de bord.
4. Render te donne une adresse du type `https://lowpoly-arena-xxxx.onrender.com`. **Copie-la.**
5. Dans le dossier du jeu (ou demande-moi d'intégrer l'adresse au jeu pour que le bouton soit présent chez tout le monde)
   — sinon, dans le dossier du jeu (à côté de `LowPolyFPS.exe`), ouvre `serveur_en_ligne.txt` et colle l'adresse sur la première ligne.
   Renvoie le jeu à tes amis **avec ce fichier** : ils verront un bouton **SALON EN LIGNE** et n'auront qu'à cliquer.
   (Sans le fichier : ils peuvent coller l'adresse dans le champ « Rejoindre ».)

## Mettre à jour
Quand le jeu change de version, remplace les fichiers `serveur.gz.part-*` par ceux de la nouvelle livraison sur GitHub,
puis dans Render : **Manual Deploy → Deploy latest commit**. Tout le monde doit avoir la même version du jeu.

## Changer la carte, le mode, le nombre de joueurs
Modifie la ligne `CMD` du `Dockerfile` sur GitHub (`--rotation=`, `--mode=`, `--max=`), puis redéploie.

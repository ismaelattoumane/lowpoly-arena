# Low Poly Arena

FPS multijoueur par équipes, style cartoon low-poly, jusqu'à 10 joueurs (Godot 4).

## ⬇️ Télécharger

**[Télécharger la dernière version pour Windows](../../releases/latest)** — dézippe, puis lance `LowPolyFPS.exe` (aucune installation).

- Windows affichera peut-être « Windows a protégé votre ordinateur » (le jeu n'est pas signé) : *Informations complémentaires* → *Exécuter quand même*.
- Au premier lancement, accepte l'autorisation du pare-feu, sinon personne ne pourra te rejoindre.
- **Tout le monde doit avoir exactement la même version** (le numéro est affiché dans le menu).

## Jouer en ligne

| Situation | Solution |
|---|---|
| Entre amis, à la maison | **Créer la partie** : le jeu ouvre le port et copie un **code d'invitation**. Les autres : *Coller le code* → *Rejoindre*. |
| École, travail, 4G (réseaux restrictifs) | Bouton **Salon en ligne** (serveur permanent en WebSocket/443), voir [docs/LISEZMOI_RENDER.md](docs/LISEZMOI_RENDER.md). |
| Autres options (VPN Tailscale, serveur dédié 24 h/24) | [docs/LISEZMOI_SERVEUR.md](docs/LISEZMOI_SERVEUR.md) |

## Contenu du dépôt

- `jeu/` : projet Godot 4.3 complet (voir `jeu/README.md` pour l'historique et les conventions).
- `Dockerfile`, `render.yaml`, `serveur.gz.part-*` : serveur du salon en ligne, déployable sur Render.
- `docs/` : guides de mise en ligne.
- Les téléchargements du jeu sont dans l'onglet **Releases**, pas dans les fichiers du dépôt.

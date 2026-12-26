@echo off
rem Lance un serveur dedie (sans joueur) depuis Windows. Ctrl+C pour arreter.
rem Le pare-feu Windows demandera d'autoriser le jeu au premier lancement : accepte (reseau prive/public).
rem Options : voir LISEZMOI_SERVEUR.md  (pas d'espace : _ = espace dans le nom)
echo Serveur Low Poly Arena - port UDP 2456
LowPolyFPS.console.exe --headless -- --server --rotation=arena,warehouse,ruins --mode=elimination --name=Mon_serveur
pause

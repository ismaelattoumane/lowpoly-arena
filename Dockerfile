FROM debian:bookworm-slim
RUN useradd --create-home lowpoly
WORKDIR /app
# Le serveur (binaire Linux) est fourni en morceaux compressés pour pouvoir être envoyé sur GitHub depuis un navigateur.
COPY serveur.gz.part-* /tmp/
RUN cat /tmp/serveur.gz.part-* | gunzip > /app/LowPolyServeur && chmod +x /app/LowPolyServeur && rm /tmp/serveur.gz.part-*
USER lowpoly
# Render fournit la variable PORT ; le jeu l'utilise tout seul avec --transport=ws.
CMD ["/app/LowPolyServeur", "--headless", "--", "--server", "--transport=ws", "--rotation=arena,warehouse,ruins", "--mode=elimination", "--name=Salon_en_ligne", "--max=10"]

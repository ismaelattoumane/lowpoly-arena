#!/bin/bash
# Installe le serveur dédié Low Poly Arena comme service (démarre au boot, redémarre en cas de plantage).
# Usage :  sudo ./installer_serveur.sh [chemin du binaire]     (défaut : ./LowPolyServeur.x86_64)
set -e
if [ "$EUID" -ne 0 ]; then echo "Lance ce script avec sudo."; exit 1; fi
BIN="${1:-./LowPolyServeur.x86_64}"
[ -f "$BIN" ] || { echo "Binaire introuvable : $BIN"; exit 1; }
HERE="$(cd "$(dirname "$0")" && pwd)"
PORT=2456

id lowpoly >/dev/null 2>&1 || useradd --system --create-home --home-dir /var/lib/lowpoly --shell /usr/sbin/nologin lowpoly
install -d /opt/lowpoly
install -m 755 "$BIN" /opt/lowpoly/LowPolyServeur
if [ ! -f /etc/lowpoly-serveur.conf ]; then
  echo 'OPTIONS=--rotation=arena,warehouse,ruins --mode=elimination --name=Low_Poly_Arena --max=10' > /etc/lowpoly-serveur.conf
fi
install -m 644 "$HERE/lowpoly-serveur.service" /etc/systemd/system/lowpoly-serveur.service

# Pare-feu de la machine (celui du fournisseur, lui, se règle sur son site : voir LISEZMOI_SERVEUR.md)
if command -v ufw >/dev/null 2>&1 && ufw status | grep -q "Status: active"; then
  ufw allow ${PORT}/udp
elif command -v firewall-cmd >/dev/null 2>&1 && systemctl is-active --quiet firewalld; then
  firewall-cmd --permanent --add-port=${PORT}/udp && firewall-cmd --reload
elif command -v iptables >/dev/null 2>&1; then
  iptables -C INPUT -p udp --dport ${PORT} -j ACCEPT 2>/dev/null || iptables -I INPUT 1 -p udp --dport ${PORT} -j ACCEPT
  if command -v netfilter-persistent >/dev/null 2>&1; then netfilter-persistent save; fi
fi

systemctl daemon-reload
systemctl enable lowpoly-serveur
systemctl restart lowpoly-serveur
sleep 2
systemctl --no-pager --lines=5 status lowpoly-serveur || true
echo
echo "Serveur installé. Options : /etc/lowpoly-serveur.conf (puis : sudo systemctl restart lowpoly-serveur)"
echo "Journal en direct : sudo journalctl -u lowpoly-serveur -f"

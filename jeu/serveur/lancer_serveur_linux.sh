#!/bin/bash
# Lance un serveur dédié à la main (test). Pour un serveur permanent, utilise installer_serveur.sh.
cd "$(dirname "$0")"
exec ./LowPolyServeur.x86_64 --headless -- --server --rotation=arena,warehouse,ruins --mode=elimination --name=Mon_serveur "$@"

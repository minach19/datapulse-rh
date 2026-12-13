#!/bin/sh
# Exécuté par l'image postgres au PREMIER démarrage (volume de données vide).
set -e
echo "DataPulse RH : construction de la base..."
psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB" -f /sql/run_all.sql
echo "DataPulse RH : base prête."

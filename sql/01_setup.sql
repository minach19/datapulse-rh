CREATE EXTENSION IF NOT EXISTS unaccent;
CREATE EXTENSION IF NOT EXISTS pg_trgm;
CREATE EXTENSION IF NOT EXISTS btree_gist;

CREATE SCHEMA core;
CREATE SCHEMA ref;
CREATE SCHEMA staging;
CREATE SCHEMA quality;
CREATE SCHEMA audit;
CREATE SCHEMA analytics;

COMMENT ON SCHEMA core      IS 'Données RH propres et validées : la source de vérité';
COMMENT ON SCHEMA ref       IS 'Référentiel : champs canoniques, synonymes, traductions de valeurs';
COMMENT ON SCHEMA staging   IS 'Zone d''atterrissage des fichiers importés et mapping des colonnes';
COMMENT ON SCHEMA quality   IS 'Règles de qualité, anomalies détectées, corrections proposées';
COMMENT ON SCHEMA audit     IS 'Journal de toutes les modifications des tables core';
COMMENT ON SCHEMA analytics IS 'Modèle en étoile et indicateurs pour les tableaux de bord';

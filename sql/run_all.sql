

\set ON_ERROR_STOP on
\encoding UTF8

\echo '== Réinitialisation'
\ir 00_reset.sql
\echo '== Extensions et schémas'
\ir 01_setup.sql
\echo '== Schéma core'
\ir 02_core_tenant.sql
\ir 03_core_organisation.sql
\ir 04_core_employee.sql
\ir 05_core_absence.sql
\ir 06_core_recrutement.sql
\echo '== Référentiel et staging'
\ir 07_ref_mapping.sql
\ir 08_staging.sql
\ir 09_fn_transformations.sql
\echo '== Qualité et pipeline'
\ir 10_quality.sql
\ir 11_fn_pipeline.sql
\ir 12_fn_quality.sql
\echo '== Audit'
\ir 13_audit.sql
\echo '== Analytics'
\ir 14_analytics.sql
\echo '== Sécurité'
\ir 15_security.sql
\echo '== Données de référence'
\ir 20_seed_ref.sql
\echo '== Données de démonstration (quelques secondes)'
\ir 21_seed_demo_core.sql
\ir 22_seed_demo_imports.sql
\echo '== Calcul des vues matérialisées'
CALL analytics.refresh_all();
\echo '== Terminé. Lancez maintenant 30_demo_pipeline.sql'



\set ON_ERROR_STOP on
\encoding UTF8
\pset null '-'

SELECT batch_id AS lot_atlas  FROM staging.import_batch WHERE nom_fichier = 'export_paie_atlas_2026-11.csv' \gset
SELECT batch_id AS lot_boreal FROM staging.import_batch WHERE nom_fichier = 'EXTRACT_SIRH_BOREAL.xlsx' \gset
SELECT batch_id AS lot_cedre  FROM staging.import_batch WHERE nom_fichier = 'hr_export_cedre.csv' \gset


\echo
\echo '================ 1. PROFIL DES COLONNES (fichier Boréal) ================'
SELECT staging.profile_batch(:lot_atlas)  AS colonnes_atlas,
       staging.profile_batch(:lot_boreal) AS colonnes_boreal,
       staging.profile_batch(:lot_cedre)  AS colonnes_cedre;

SELECT position, nom_brut, nom_normalise, type_detecte, nb_distincts, exemples
FROM staging.source_column
WHERE batch_id = :lot_boreal
ORDER BY position;


\echo
\echo '================ 2. PROPOSITIONS DE MAPPING ================'
SELECT staging.suggest_mapping(:lot_atlas)  AS atlas,
       staging.suggest_mapping(:lot_boreal) AS boreal,
       staging.suggest_mapping(:lot_cedre)  AS cedre;

SELECT b.nom_fichier, s.nom_brut, s.field_code, s.score, s.methode, s.statut
FROM staging.mapping_suggestion s
JOIN staging.import_batch b  USING (batch_id)
JOIN staging.source_column c USING (batch_id, nom_brut)
ORDER BY b.batch_id, c.position;


\echo
\echo '================ 3. VALIDATION ================'
\echo 'Atlas et Cèdre : tout est au-dessus du seuil, validation automatique.'
CALL staging.validate_mapping(:lot_atlas);
CALL staging.validate_mapping(:lot_cedre);

\echo 'Boréal sans corrections : la procédure refuse et liste les colonnes à confirmer.'
\set ON_ERROR_STOP off
CALL staging.validate_mapping(:lot_boreal);
\set ON_ERROR_STOP on

\echo 'Boréal avec les choix de l''utilisateur :'
CALL staging.validate_mapping(:lot_boreal,
     '{"DATE_EMB": "contract.date_debut", "DT_NAISS": "employee.date_naissance", "COL_9": "employee.email"}');

\echo 'Synonymes appris (COL_9 est trop générique pour être appris) :'
SELECT field_code, synonyme_normalise, origine FROM ref.field_synonym WHERE origine = 'appris';


\echo
\echo '================ 4. CHARGEMENT DANS CORE ================'
CALL staging.load_batch(:lot_atlas);
CALL staging.load_batch(:lot_boreal);
CALL staging.load_batch(:lot_cedre);

SELECT batch_id, nom_fichier, statut, nb_lignes, nb_chargees, nb_rejetees
FROM staging.import_batch ORDER BY batch_id;

\echo 'Anomalies détectées pendant l''import :'
SELECT i.batch_id, (SELECT r.payload ->> b.entetes[1] FROM staging.raw_row r WHERE r.batch_id = i.batch_id AND r.num_ligne = i.ligne_id) AS ligne,
       d.code, d.severite,
       coalesce(i.details ->> 'message', i.details ->> 'champ', i.details ->> 'manquants', i.details ->> 'date_fin') AS detail
FROM quality.dq_issue i
JOIN quality.dq_rule d USING (rule_id)
JOIN staging.import_batch b USING (batch_id)
ORDER BY i.batch_id, i.ligne_id;

\echo 'Employés chargés pour Cèdre (départements et postes créés au passage) :'
SELECT e.matricule, e.nom, e.prenom, e.genre, c.type_contrat, c.periode, c.taux_activite, c.motif_fin,
       d.nom AS departement, j.intitule AS poste, comp.salaire_base
FROM core.employee e
JOIN core.contract c          USING (tenant_id, employee_id)
LEFT JOIN core.assignment a   USING (tenant_id, employee_id)
LEFT JOIN core.department d   ON d.department_id = a.department_id
LEFT JOIN core.job j          ON j.job_id = a.job_id
LEFT JOIN core.compensation comp ON comp.contract_id = c.contract_id
WHERE e.tenant_id = '33333333-3333-3333-3333-333333333333'
ORDER BY e.matricule;


\echo
\echo '================ 5. RÉIMPORT DU MÊME FORMAT : le mapping est reconnu ================'
WITH lot AS (
    INSERT INTO staging.import_batch (tenant_id, nom_fichier, hash_fichier, entetes)
    VALUES ('22222222-2222-2222-2222-222222222222', 'EXTRACT_SIRH_BOREAL_v2.xlsx',
            encode(sha256(convert_to('EXTRACT_SIRH_BOREAL_v2.xlsx', 'UTF8')), 'hex'),
            ARRAY['ID_EMP','NOM_COMPLET','DATE_EMB','REMUNERATION','GENRE','DEPT','FONCTION','CONTRAT','COL_9','DT_NAISS'])
    RETURNING batch_id
)
INSERT INTO staging.raw_row (batch_id, num_ligne, payload)
SELECT batch_id, 1, '{"ID_EMP":"B-9001","NOM_COMPLET":"DUPONT Jean-Marc","DATE_EMB":"2020-02-03","REMUNERATION":"2750","GENRE":"Homme","DEPT":"Support client","FONCTION":"Commercial","CONTRAT":"CDI","COL_9":"jm.dupont@boreal.example","DT_NAISS":"12/07/1985"}'
FROM lot;

SELECT batch_id AS lot_boreal2 FROM staging.import_batch WHERE nom_fichier = 'EXTRACT_SIRH_BOREAL_v2.xlsx' \gset
SELECT staging.profile_batch(:lot_boreal2), staging.suggest_mapping(:lot_boreal2);
SELECT nom_brut, field_code, score, methode FROM staging.mapping_suggestion WHERE batch_id = :lot_boreal2 ORDER BY nom_brut;

\echo 'Même fichier réimporté : refusé grâce au hash (idempotence)'
\set ON_ERROR_STOP off
INSERT INTO staging.import_batch (tenant_id, nom_fichier, hash_fichier)
VALUES ('22222222-2222-2222-2222-222222222222', 'copie.xlsx',
        encode(sha256(convert_to('EXTRACT_SIRH_BOREAL_v2.xlsx', 'UTF8')), 'hex'));
\set ON_ERROR_STOP on

\echo 'Chargement : le salaire et l''affectation de B-9001 ont changé -> historique (SCD2)'
CALL staging.validate_mapping(:lot_boreal2);
CALL staging.load_batch(:lot_boreal2);

SELECT 'salaire' AS quoi, comp.salaire_base::text AS valeur, comp.periode::text, comp.motif_changement AS motif
FROM core.compensation comp
JOIN core.contract c USING (tenant_id, contract_id)
JOIN core.employee e USING (tenant_id, employee_id)
WHERE e.matricule = 'B-9001'
UNION ALL
SELECT 'affectation', d.nom || ' / ' || j.intitule, a.periode::text, NULL
FROM core.assignment a
JOIN core.employee e   USING (tenant_id, employee_id)
JOIN core.department d ON d.department_id = a.department_id
JOIN core.job j        ON j.job_id = a.job_id
WHERE e.matricule = 'B-9001'
ORDER BY 1, 3;


\echo
\echo '================ 6. CONTRÔLES QUALITÉ ================'
SELECT * FROM quality.run_checks();

SELECT r.code, i.table_cible, i.ligne_id, i.details
FROM quality.dq_issue i JOIN quality.dq_rule r USING (rule_id)
WHERE r.code IN ('EMP_DOUBLON_PROBABLE', 'EMP_AGE_INCOHERENT', 'SAL_HORS_FOURCHETTE')
ORDER BY r.code, i.issue_id
LIMIT 8;

\echo 'Corrections proposées (en attente de validation humaine) :'
SELECT s.suggestion_id, i.table_cible, i.ligne_id, s.champ, s.valeur_actuelle, s.valeur_suggeree, s.confiance
FROM quality.dq_suggestion s JOIN quality.dq_issue i USING (issue_id)
ORDER BY s.suggestion_id
LIMIT 5;

\echo 'Un utilisateur RH accepte la première correction :'
SELECT min(s.suggestion_id) AS sugg, min(u.user_id) AS user_rh
FROM quality.dq_suggestion s
JOIN quality.dq_issue i USING (issue_id)
JOIN core.app_user u ON u.tenant_id = i.tenant_id AND u.role IN ('rh', 'admin')
WHERE s.statut = 'en_attente' \gset
CALL quality.apply_suggestion(:sugg, true, :user_rh);

\echo 'Trace dans le journal d''audit :'
SELECT table_name, row_pk, operation, champs_modifies, changed_by,
       old_data ->> 'motif_fin' AS avant, new_data ->> 'motif_fin' AS apres
FROM audit.change_log
WHERE changed_by IS NOT NULL
ORDER BY log_id DESC
LIMIT 3;


\echo
\echo '================ 7. INDICATEURS (Atlas Industrie) ================'
CALL analytics.refresh_all();
SET app.tenant_id = '11111111-1111-1111-1111-111111111111';

SELECT fin_de_mois, effectif, etp, entrees, sorties, sorties_volontaires, turnover_mensuel_pct, turnover_12m_pct
FROM analytics.v_kpi_mensuel
WHERE fin_de_mois > current_date - interval '1 year'
ORDER BY fin_de_mois;

SELECT categorie, jours_absence, taux_absenteisme_pct
FROM analytics.v_absenteisme_mensuel
WHERE annee_mois = to_char(current_date - interval '2 month', 'YYYY-MM');

SELECT famille, intitule, effectif, p25, mediane, p75, ecart_hf_pct
FROM analytics.v_remuneration_par_poste ORDER BY famille, mediane;

SELECT source, candidatures, entretiens, embauches, taux_conversion_pct, delai_moyen_jours
FROM analytics.v_recrutement_par_source;

SELECT code, severite, ouvertes, corrigees FROM analytics.v_qualite_donnees ORDER BY ouvertes DESC;


\echo
\echo '================ 8. ISOLATION DES ENTREPRISES (RLS) ================'
SET ROLE dp_analyste;

SET app.tenant_id = '11111111-1111-1111-1111-111111111111';
SELECT 'Atlas' AS session, (SELECT count(*) FROM core.employee) AS employes_visibles,
       (SELECT string_agg(DISTINCT nom, ', ') FROM core.tenant) AS entreprises_visibles;

SET app.tenant_id = '22222222-2222-2222-2222-222222222222';
SELECT 'Boréal' AS session, (SELECT count(*) FROM core.employee) AS employes_visibles,
       (SELECT string_agg(DISTINCT nom, ', ') FROM core.tenant) AS entreprises_visibles;

RESET app.tenant_id;
SELECT 'Aucune entreprise' AS session, (SELECT count(*) FROM core.employee) AS employes_visibles;

\echo 'Un analyste ne peut pas modifier les données :'
\set ON_ERROR_STOP off
UPDATE core.employee SET nom = 'X';
\set ON_ERROR_STOP on

RESET ROLE;
\echo 'Démonstration terminée.'

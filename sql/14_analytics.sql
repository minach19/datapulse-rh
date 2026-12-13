
CREATE OR REPLACE FUNCTION core.current_tenant()
RETURNS uuid
LANGUAGE sql
STABLE
RETURN nullif(current_setting('app.tenant_id', true), '')::uuid;


CREATE TABLE analytics.dim_date (
    date_id         integer  NOT NULL,     
    jour            date     NOT NULL,
    annee           smallint NOT NULL,
    trimestre       smallint NOT NULL,
    mois            smallint NOT NULL,
    nom_mois        text     NOT NULL,
    annee_mois      text     NOT NULL,     
    semaine_iso     smallint NOT NULL,
    jour_semaine    smallint NOT NULL,     
    est_weekend     boolean  NOT NULL,
    est_fin_de_mois boolean  NOT NULL,
    debut_mois      date     NOT NULL,

    CONSTRAINT dim_date_pk   PRIMARY KEY (date_id),
    CONSTRAINT dim_date_jour UNIQUE (jour)
);

INSERT INTO analytics.dim_date
SELECT to_char(d, 'YYYYMMDD')::int,
       d,
       extract(year FROM d),
       extract(quarter FROM d),
       extract(month FROM d),
       (ARRAY['janvier','février','mars','avril','mai','juin','juillet',
              'août','septembre','octobre','novembre','décembre'])[extract(month FROM d)],
       to_char(d, 'YYYY-MM'),
       extract(week FROM d),
       extract(isodow FROM d),
       extract(isodow FROM d) IN (6, 7),
       d = (date_trunc('month', d) + interval '1 month - 1 day')::date,
       date_trunc('month', d)::date
FROM generate_series(DATE '2015-01-01', DATE '2030-12-31', interval '1 day') AS g(ts),
     LATERAL (SELECT g.ts::date AS d) x;

CREATE INDEX dim_date_fin_mois_ix ON analytics.dim_date (jour) WHERE est_fin_de_mois;


CREATE MATERIALIZED VIEW analytics.dim_department AS
WITH RECURSIVE arbre AS (
    SELECT d.tenant_id, d.department_id, d.code, d.nom, d.parent_department_id, d.cost_center,
           1               AS niveau,
           d.department_id AS racine_id,
           d.nom::text     AS chemin
    FROM core.department d
    WHERE d.parent_department_id IS NULL
    UNION ALL
    SELECT d.tenant_id, d.department_id, d.code, d.nom, d.parent_department_id, d.cost_center,
           a.niveau + 1,
           a.racine_id,
           a.chemin || ' > ' || d.nom
    FROM core.department d
    JOIN arbre a ON a.tenant_id = d.tenant_id AND d.parent_department_id = a.department_id
)
SELECT a.tenant_id, a.department_id, a.code, a.nom, a.parent_department_id, a.cost_center,
       a.niveau, a.chemin,
       coalesce(nullif(split_part(a.chemin, ' > ', 2), ''), a.nom) AS direction
FROM arbre a;

CREATE UNIQUE INDEX dim_department_uix ON analytics.dim_department (department_id);


CREATE MATERIALIZED VIEW analytics.dim_job AS
SELECT j.tenant_id, j.job_id, j.code, j.intitule, j.famille, j.niveau, j.salaire_min, j.salaire_max
FROM core.job j;

CREATE UNIQUE INDEX dim_job_uix ON analytics.dim_job (job_id);



CREATE MATERIALIZED VIEW analytics.dim_employee AS
SELECT a.assignment_id                                         AS employee_version_id,
       a.tenant_id,
       e.employee_id,
       e.matricule,
       e.nom,
       e.prenom,
       e.genre,
       e.date_naissance,
       a.department_id,
       a.job_id,
       a.manager_id,
       lower(a.periode)                                        AS valide_du,
       CASE WHEN upper_inf(a.periode) THEN NULL ELSE upper(a.periode) - 1 END AS valide_au,
       a.periode @> current_date                               AS est_version_courante,
       row_number() OVER (PARTITION BY a.employee_id ORDER BY lower(a.periode)) AS num_version
FROM core.assignment a
JOIN core.employee e ON e.tenant_id = a.tenant_id AND e.employee_id = a.employee_id;

CREATE UNIQUE INDEX dim_employee_uix ON analytics.dim_employee (employee_version_id);
CREATE INDEX dim_employee_emp_ix ON analytics.dim_employee (employee_id);



CREATE MATERIALIZED VIEW analytics.fact_headcount_monthly AS
SELECT c.tenant_id,
       d.date_id,
       d.jour                 AS fin_de_mois,
       c.employee_id,
       c.contract_id,
       c.type_contrat,
       c.taux_activite,
       a.department_id,
       a.job_id,
       comp.salaire_base,
       e.genre,
       date_part('year', age(d.jour, e.date_naissance))::int AS age,
       (date_part('year', age(d.jour, lower(c.periode))) * 12
        + date_part('month', age(d.jour, lower(c.periode))))::int AS anciennete_mois
FROM analytics.dim_date d
JOIN core.contract c        ON c.periode @> d.jour
JOIN core.employee e        ON e.tenant_id = c.tenant_id AND e.employee_id = c.employee_id
LEFT JOIN core.assignment a ON a.tenant_id = c.tenant_id AND a.employee_id = c.employee_id
                           AND a.periode @> d.jour
LEFT JOIN core.compensation comp ON comp.tenant_id = c.tenant_id AND comp.contract_id = c.contract_id
                                AND comp.periode @> d.jour
WHERE d.est_fin_de_mois
  AND d.jour <= (date_trunc('month', current_date) + interval '1 month - 1 day')::date;

CREATE UNIQUE INDEX fact_headcount_uix ON analytics.fact_headcount_monthly (tenant_id, date_id, employee_id);



CREATE MATERIALIZED VIEW analytics.fact_movement AS
WITH ctr AS (
    SELECT c.*,
           lag(upper(c.periode))  OVER w AS fin_precedent,
           lead(lower(c.periode)) OVER w AS debut_suivant
    FROM core.contract c
    WINDOW w AS (PARTITION BY c.tenant_id, c.employee_id ORDER BY lower(c.periode))
),
affect AS (
    SELECT a.*,
           lag(a.department_id)  OVER w AS departement_precedent,
           lag(upper(a.periode)) OVER w AS fin_precedente
    FROM core.assignment a
    WINDOW w AS (PARTITION BY a.tenant_id, a.employee_id ORDER BY lower(a.periode))
),
mouvements AS (
    SELECT tenant_id, employee_id, lower(periode) AS date_mouvement, 'entree'::text AS type_mouvement,
           type_contrat, NULL::text AS motif, NULL::bigint AS departement_origine
    FROM ctr
    WHERE fin_precedent IS DISTINCT FROM lower(periode)
    UNION ALL
    SELECT tenant_id, employee_id, upper(periode) - 1, 'sortie', type_contrat, motif_fin, NULL
    FROM ctr
    WHERE NOT upper_inf(periode)
      AND debut_suivant IS DISTINCT FROM upper(periode)
    UNION ALL
    SELECT tenant_id, employee_id, lower(periode), 'mobilite', NULL, NULL, departement_precedent
    FROM affect
    WHERE departement_precedent IS NOT NULL
      AND departement_precedent <> department_id
      AND fin_precedente = lower(periode)
)
SELECT m.tenant_id,
       m.employee_id,
       m.date_mouvement,
       to_char(m.date_mouvement, 'YYYYMMDD')::int AS date_id,
       m.type_mouvement,
       m.type_contrat,
       m.motif,
       (m.type_mouvement = 'sortie' AND m.motif IN ('demission', 'rupture_conventionnelle')) AS sortie_volontaire,
       m.departement_origine,
       dep.department_id
FROM mouvements m
LEFT JOIN LATERAL (
    SELECT a.department_id
    FROM core.assignment a
    WHERE a.tenant_id = m.tenant_id AND a.employee_id = m.employee_id AND a.periode @> m.date_mouvement
    LIMIT 1
) dep ON true;

CREATE UNIQUE INDEX fact_movement_uix
    ON analytics.fact_movement (tenant_id, employee_id, date_mouvement, type_mouvement);



CREATE MATERIALIZED VIEW analytics.fact_absence AS
SELECT ab.tenant_id,
       ab.absence_id,
       ab.employee_id,
       ab.absence_type,
       t.categorie,
       d.date_id,
       d.jour,
       ab.nb_jours / count(*) OVER (PARTITION BY ab.absence_id) AS fraction_jour
FROM core.absence ab
JOIN ref.absence_type t   ON t.code = ab.absence_type
JOIN analytics.dim_date d ON ab.periode @> d.jour AND NOT d.est_weekend;

CREATE UNIQUE INDEX fact_absence_uix ON analytics.fact_absence (absence_id, date_id);
CREATE INDEX fact_absence_tenant_ix ON analytics.fact_absence (tenant_id, date_id);



CREATE OR REPLACE PROCEDURE analytics.refresh_all()
LANGUAGE plpgsql
AS $$
BEGIN
    REFRESH MATERIALIZED VIEW CONCURRENTLY analytics.dim_department;
    REFRESH MATERIALIZED VIEW CONCURRENTLY analytics.dim_job;
    REFRESH MATERIALIZED VIEW CONCURRENTLY analytics.dim_employee;
    REFRESH MATERIALIZED VIEW CONCURRENTLY analytics.fact_headcount_monthly;
    REFRESH MATERIALIZED VIEW CONCURRENTLY analytics.fact_movement;
    REFRESH MATERIALIZED VIEW CONCURRENTLY analytics.fact_absence;
END;
$$;



CREATE VIEW analytics.v_kpi_mensuel WITH (security_barrier) AS
WITH effectif AS (
    SELECT tenant_id, fin_de_mois,
           count(*)           AS effectif,
           sum(taux_activite) AS etp,
           avg(salaire_base)  AS salaire_moyen
    FROM analytics.fact_headcount_monthly
    GROUP BY tenant_id, fin_de_mois
),
mouvements AS (
    SELECT tenant_id,
           (date_trunc('month', date_mouvement) + interval '1 month - 1 day')::date AS fin_de_mois,
           count(*) FILTER (WHERE type_mouvement = 'entree')   AS entrees,
           count(*) FILTER (WHERE type_mouvement = 'sortie')   AS sorties,
           count(*) FILTER (WHERE sortie_volontaire)           AS sorties_volontaires,
           count(*) FILTER (WHERE type_mouvement = 'mobilite') AS mobilites
    FROM analytics.fact_movement
    GROUP BY 1, 2
),
base AS (
    SELECT e.tenant_id, e.fin_de_mois, e.effectif, e.etp, e.salaire_moyen,
           coalesce(m.entrees, 0)             AS entrees,
           coalesce(m.sorties, 0)             AS sorties,
           coalesce(m.sorties_volontaires, 0) AS sorties_volontaires,
           coalesce(m.mobilites, 0)           AS mobilites,
           lag(e.effectif) OVER (PARTITION BY e.tenant_id ORDER BY e.fin_de_mois) AS effectif_mois_precedent
    FROM effectif e
    LEFT JOIN mouvements m USING (tenant_id, fin_de_mois)
)
SELECT tenant_id,
       fin_de_mois,
       effectif,
       round(etp, 1)           AS etp,
       round(salaire_moyen, 2) AS salaire_moyen,
       entrees,
       sorties,
       sorties_volontaires,
       mobilites,
       round(100.0 * sorties
             / nullif((coalesce(effectif_mois_precedent, effectif) + effectif) / 2.0, 0), 2) AS turnover_mensuel_pct,
       -- turnover glissant 12 mois = sorties des 12 derniers mois / effectif moyen sur 12 mois
       round(100.0 * sum(sorties) OVER w12 / nullif(avg(effectif) OVER w12, 0), 2)           AS turnover_12m_pct,
       effectif - lag(effectif, 12) OVER (PARTITION BY tenant_id ORDER BY fin_de_mois)       AS variation_effectif_12m
FROM base
WHERE tenant_id = core.current_tenant()
WINDOW w12 AS (PARTITION BY tenant_id ORDER BY fin_de_mois ROWS BETWEEN 11 PRECEDING AND CURRENT ROW);


CREATE VIEW analytics.v_absenteisme_mensuel WITH (security_barrier) AS
WITH jours_ouvres AS (
    SELECT annee_mois, max(jour) AS fin_de_mois, count(*) FILTER (WHERE NOT est_weekend) AS nb_jours_ouvres
    FROM analytics.dim_date
    GROUP BY annee_mois
),
absences AS (
    SELECT fa.tenant_id, d.annee_mois,
           coalesce(fa.categorie, 'TOTAL') AS categorie,
           sum(fa.fraction_jour)           AS jours_absence
    FROM analytics.fact_absence fa
    JOIN analytics.dim_date d USING (date_id)
    GROUP BY GROUPING SETS ((fa.tenant_id, d.annee_mois, fa.categorie),
                            (fa.tenant_id, d.annee_mois))
),
effectif AS (
    SELECT tenant_id, fin_de_mois, count(*) AS effectif
    FROM analytics.fact_headcount_monthly
    GROUP BY tenant_id, fin_de_mois
)
SELECT e.tenant_id,
       jo.annee_mois,
       e.effectif,
       jo.nb_jours_ouvres,
       a.categorie,
       round(a.jours_absence, 1) AS jours_absence,
       round(100 * a.jours_absence / nullif(e.effectif * jo.nb_jours_ouvres, 0), 2) AS taux_absenteisme_pct
FROM effectif e
JOIN jours_ouvres jo ON jo.fin_de_mois = e.fin_de_mois
JOIN absences a      ON a.tenant_id = e.tenant_id AND a.annee_mois = jo.annee_mois
WHERE e.tenant_id = core.current_tenant();


CREATE VIEW analytics.v_remuneration_par_poste WITH (security_barrier) AS
SELECT h.tenant_id,
       j.famille,
       j.intitule,
       count(*)                                                              AS effectif,
       round((percentile_cont(0.25) WITHIN GROUP (ORDER BY h.salaire_base))::numeric, 2) AS p25,
       round((percentile_cont(0.50) WITHIN GROUP (ORDER BY h.salaire_base))::numeric, 2) AS mediane,
       round((percentile_cont(0.75) WITHIN GROUP (ORDER BY h.salaire_base))::numeric, 2) AS p75,
       round(avg(h.salaire_base) FILTER (WHERE h.genre = 'F'), 2)            AS moyenne_femmes,
       round(avg(h.salaire_base) FILTER (WHERE h.genre = 'M'), 2)            AS moyenne_hommes,
       round(100 * (avg(h.salaire_base) FILTER (WHERE h.genre = 'M')
                  - avg(h.salaire_base) FILTER (WHERE h.genre = 'F'))
                 / nullif(avg(h.salaire_base) FILTER (WHERE h.genre = 'M'), 0), 1) AS ecart_hf_pct
FROM analytics.fact_headcount_monthly h
JOIN analytics.dim_job j ON j.job_id = h.job_id
WHERE h.fin_de_mois = (SELECT max(fin_de_mois) FROM analytics.fact_headcount_monthly)
  AND h.salaire_base IS NOT NULL
  AND h.tenant_id = core.current_tenant()
GROUP BY h.tenant_id, j.job_id, j.famille, j.intitule;


CREATE VIEW analytics.v_recrutement_par_source WITH (security_barrier) AS
SELECT a.tenant_id,
       coalesce(c.source, 'TOTAL')                                       AS source,
       count(*)                                                          AS candidatures,
       count(*) FILTER (WHERE a.etape IN ('entretien', 'offre') OR a.resultat = 'embauche') AS entretiens,
       count(*) FILTER (WHERE a.resultat = 'embauche')                   AS embauches,
       round(100.0 * count(*) FILTER (WHERE a.resultat = 'embauche') / count(*), 1) AS taux_conversion_pct,
       round(avg(a.date_decision - r.ouverte_le) FILTER (WHERE a.resultat = 'embauche'), 1) AS delai_moyen_jours
FROM core.application a
JOIN core.requisition r ON r.tenant_id = a.tenant_id AND r.requisition_id = a.requisition_id
JOIN core.candidate c   ON c.tenant_id = a.tenant_id AND c.candidate_id = a.candidate_id
WHERE a.tenant_id = core.current_tenant()
GROUP BY a.tenant_id, ROLLUP (c.source);


CREATE VIEW analytics.v_qualite_donnees WITH (security_barrier) AS
SELECT i.tenant_id,
       r.code,
       r.severite,
       r.description,
       count(*) FILTER (WHERE i.statut = 'ouvert')  AS ouvertes,
       count(*) FILTER (WHERE i.statut = 'corrige') AS corrigees,
       count(*) FILTER (WHERE i.statut = 'ignore')  AS ignorees
FROM quality.dq_issue i
JOIN quality.dq_rule r USING (rule_id)
WHERE i.tenant_id = core.current_tenant()
GROUP BY i.tenant_id, r.code, r.severite, r.description;

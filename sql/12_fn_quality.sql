
CREATE OR REPLACE FUNCTION quality.run_checks(p_tenant_id uuid DEFAULT NULL)
RETURNS TABLE (regle text, nouvelles_anomalies bigint)
LANGUAGE plpgsql
AS $$
BEGIN
    PERFORM set_config('pg_trgm.similarity_threshold', '0.6', true);

  
    INSERT INTO quality.dq_issue (tenant_id, rule_id, table_cible, ligne_id, details)
    SELECT e2.tenant_id,
           (SELECT rule_id FROM quality.dq_rule WHERE code = 'EMP_DOUBLON_PROBABLE'),
           'core.employee',
           e2.employee_id,
           jsonb_build_object(
               'doublon_de', e1.employee_id,
               'matricules', jsonb_build_array(e1.matricule, e2.matricule),
               'noms',       jsonb_build_array(e1.nom || ' ' || e1.prenom, e2.nom || ' ' || e2.prenom),
               'similarite', round(similarity(lower(e1.nom || ' ' || e1.prenom),
                                              lower(e2.nom || ' ' || e2.prenom))::numeric, 2))
    FROM core.employee e1
    JOIN core.employee e2
      ON e2.tenant_id = e1.tenant_id
     AND e2.employee_id > e1.employee_id
     AND lower(e2.nom || ' ' || e2.prenom) % lower(e1.nom || ' ' || e1.prenom)
    WHERE (p_tenant_id IS NULL OR e1.tenant_id = p_tenant_id)
      AND (e1.date_naissance = e2.date_naissance OR e1.email = e2.email)
      AND EXISTS (SELECT 1 FROM quality.dq_rule WHERE code = 'EMP_DOUBLON_PROBABLE' AND actif)
    ON CONFLICT (rule_id, table_cible, ligne_id, batch_id) WHERE statut = 'ouvert' DO NOTHING;

    
    INSERT INTO quality.dq_issue (tenant_id, rule_id, table_cible, ligne_id, details)
    SELECT e.tenant_id,
           (SELECT rule_id FROM quality.dq_rule WHERE code = 'EMP_AGE_INCOHERENT'),
           'core.employee',
           e.employee_id,
           jsonb_build_object('date_naissance', e.date_naissance,
                              'premiere_embauche', min(lower(c.periode)),
                              'age_embauche', date_part('year', age(min(lower(c.periode)), e.date_naissance)))
    FROM core.employee e
    JOIN core.contract c USING (tenant_id, employee_id)
    WHERE e.date_naissance IS NOT NULL
      AND (p_tenant_id IS NULL OR e.tenant_id = p_tenant_id)
      AND EXISTS (SELECT 1 FROM quality.dq_rule WHERE code = 'EMP_AGE_INCOHERENT' AND actif)
    GROUP BY e.tenant_id, e.employee_id, e.date_naissance
    HAVING age(min(lower(c.periode)), e.date_naissance) NOT BETWEEN interval '15 years' AND interval '75 years'
    ON CONFLICT (rule_id, table_cible, ligne_id, batch_id) WHERE statut = 'ouvert' DO NOTHING;

  
    WITH ins AS (
        INSERT INTO quality.dq_issue (tenant_id, rule_id, table_cible, ligne_id, details)
        SELECT c.tenant_id,
               (SELECT rule_id FROM quality.dq_rule WHERE code = 'CTR_FIN_SANS_MOTIF'),
               'core.contract',
               c.contract_id,
               jsonb_build_object('type_contrat', c.type_contrat, 'dernier_jour', upper(c.periode) - 1)
        FROM core.contract c
        WHERE NOT upper_inf(c.periode)
          AND upper(c.periode) <= current_date
          AND c.motif_fin IS NULL
          AND (p_tenant_id IS NULL OR c.tenant_id = p_tenant_id)
          AND NOT EXISTS (SELECT 1 FROM core.contract n
                           WHERE n.tenant_id = c.tenant_id AND n.employee_id = c.employee_id
                             AND lower(n.periode) = upper(c.periode))
          AND EXISTS (SELECT 1 FROM quality.dq_rule WHERE code = 'CTR_FIN_SANS_MOTIF' AND actif)
        ON CONFLICT (rule_id, table_cible, ligne_id, batch_id) WHERE statut = 'ouvert' DO NOTHING
        RETURNING issue_id, details
    )
    INSERT INTO quality.dq_suggestion (issue_id, champ, valeur_actuelle, valeur_suggeree, confiance)
    SELECT issue_id, 'motif_fin', NULL, 'fin_cdd', 0.90
    FROM ins
    WHERE details ->> 'type_contrat' IN ('CDD', 'stage', 'alternance', 'interim');

    
    INSERT INTO quality.dq_issue (tenant_id, rule_id, table_cible, ligne_id, details)
    WITH actuel AS (
        SELECT comp.compensation_id, comp.tenant_id, comp.salaire_base,
               a.job_id, j.salaire_min, j.salaire_max
        FROM core.compensation comp
        JOIN core.contract c   ON c.tenant_id = comp.tenant_id AND c.contract_id = comp.contract_id
        JOIN core.assignment a ON a.tenant_id = c.tenant_id AND a.employee_id = c.employee_id
                              AND a.periode @> current_date
        JOIN core.job j        ON j.tenant_id = a.tenant_id AND j.job_id = a.job_id
        WHERE comp.periode @> current_date
          AND comp.periodicite = 'mensuel'
          AND (p_tenant_id IS NULL OR comp.tenant_id = p_tenant_id)
    ),
    stats AS (
        SELECT s.*,
               avg(s.salaire_base)         OVER w AS moyenne,
               stddev_samp(s.salaire_base) OVER w AS ecart_type,
               count(*)                    OVER w AS effectif_poste
        FROM actuel s
        WINDOW w AS (PARTITION BY s.tenant_id, s.job_id)
    )
    SELECT tenant_id,
           (SELECT rule_id FROM quality.dq_rule WHERE code = 'SAL_HORS_FOURCHETTE' AND actif),
           'core.compensation',
           compensation_id,
           jsonb_build_object('salaire', salaire_base, 'min', salaire_min, 'max', salaire_max)
    FROM stats
    WHERE salaire_min IS NOT NULL
      AND (salaire_base < salaire_min * 0.9 OR salaire_base > salaire_max * 1.1)
      AND EXISTS (SELECT 1 FROM quality.dq_rule WHERE code = 'SAL_HORS_FOURCHETTE' AND actif)
    UNION ALL
    SELECT tenant_id,
           (SELECT rule_id FROM quality.dq_rule WHERE code = 'SAL_ATYPIQUE' AND actif),
           'core.compensation',
           compensation_id,
           jsonb_build_object('salaire', salaire_base, 'moyenne_poste', round(moyenne, 2),
                              'z_score', round((salaire_base - moyenne) / ecart_type, 2))
    FROM stats
    WHERE effectif_poste >= 8
      AND ecart_type > 0
      AND abs(salaire_base - moyenne) / ecart_type > 2.5
      AND EXISTS (SELECT 1 FROM quality.dq_rule WHERE code = 'SAL_ATYPIQUE' AND actif)
    ON CONFLICT (rule_id, table_cible, ligne_id, batch_id) WHERE statut = 'ouvert' DO NOTHING;

   
    INSERT INTO quality.dq_issue (tenant_id, rule_id, table_cible, ligne_id, details)
    SELECT c.tenant_id,
           (SELECT rule_id FROM quality.dq_rule WHERE code = 'EMP_ACTIF_SANS_AFFECTATION'),
           'core.employee',
           c.employee_id,
           jsonb_build_object('contract_id', c.contract_id)
    FROM core.contract c
    WHERE c.periode @> current_date
      AND (p_tenant_id IS NULL OR c.tenant_id = p_tenant_id)
      AND NOT EXISTS (SELECT 1 FROM core.assignment a
                       WHERE a.tenant_id = c.tenant_id AND a.employee_id = c.employee_id
                         AND a.periode @> current_date)
      AND EXISTS (SELECT 1 FROM quality.dq_rule WHERE code = 'EMP_ACTIF_SANS_AFFECTATION' AND actif)
    ON CONFLICT (rule_id, table_cible, ligne_id, batch_id) WHERE statut = 'ouvert' DO NOTHING;

    
    INSERT INTO quality.dq_issue (tenant_id, rule_id, table_cible, ligne_id, details)
    SELECT a.tenant_id,
           (SELECT rule_id FROM quality.dq_rule WHERE code = 'ASG_HORS_CONTRAT'),
           'core.assignment',
           a.assignment_id,
           jsonb_build_object('periode_affectation', a.periode::text, 'contrats', cv.couverture::text)
    FROM core.assignment a
    CROSS JOIN LATERAL (
        SELECT range_agg(c.periode) AS couverture
        FROM core.contract c
        WHERE c.tenant_id = a.tenant_id AND c.employee_id = a.employee_id
    ) cv
    WHERE NOT coalesce(cv.couverture @> a.periode, false)
      AND (p_tenant_id IS NULL OR a.tenant_id = p_tenant_id)
      AND EXISTS (SELECT 1 FROM quality.dq_rule WHERE code = 'ASG_HORS_CONTRAT' AND actif)
    ON CONFLICT (rule_id, table_cible, ligne_id, batch_id) WHERE statut = 'ouvert' DO NOTHING;


    INSERT INTO quality.dq_issue (tenant_id, rule_id, table_cible, ligne_id, details)
    SELECT ab.tenant_id,
           (SELECT rule_id FROM quality.dq_rule WHERE code = 'ABS_LONGUE_DUREE'),
           'core.absence',
           ab.absence_id,
           jsonb_build_object('type', ab.absence_type, 'jours', upper(ab.periode) - lower(ab.periode))
    FROM core.absence ab
    WHERE upper(ab.periode) - lower(ab.periode) > 90
      AND (p_tenant_id IS NULL OR ab.tenant_id = p_tenant_id)
      AND EXISTS (SELECT 1 FROM quality.dq_rule WHERE code = 'ABS_LONGUE_DUREE' AND actif)
    ON CONFLICT (rule_id, table_cible, ligne_id, batch_id) WHERE statut = 'ouvert' DO NOTHING;

    
    RETURN QUERY
    SELECT r.code, count(*)
    FROM quality.dq_issue i
    JOIN quality.dq_rule r USING (rule_id)
    WHERE i.detecte_le = now()
      AND (p_tenant_id IS NULL OR i.tenant_id = p_tenant_id)
    GROUP BY r.code
    ORDER BY r.code;
END;
$$;



CREATE OR REPLACE PROCEDURE quality.apply_suggestion(
    p_suggestion_id bigint,
    p_accepter      boolean,
    p_user_id       bigint DEFAULT NULL
)
LANGUAGE plpgsql
AS $$
DECLARE
    s        record;
    v_table  regclass;
    v_schema text;
    v_pk     text;
    v_type   text;
    v_nb     integer;
BEGIN
    SELECT sg.suggestion_id, sg.issue_id, sg.champ, sg.valeur_suggeree, sg.statut,
           i.table_cible, i.ligne_id
      INTO s
      FROM quality.dq_suggestion sg
      JOIN quality.dq_issue i USING (issue_id)
     WHERE sg.suggestion_id = p_suggestion_id
       FOR UPDATE OF sg;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Suggestion % introuvable', p_suggestion_id;
    END IF;
    IF s.statut <> 'en_attente' THEN
        RAISE EXCEPTION 'Suggestion % déjà traitée (%)', p_suggestion_id, s.statut;
    END IF;

    IF p_accepter THEN
        v_table := s.table_cible::regclass;

        SELECT n.nspname INTO v_schema
          FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
         WHERE c.oid = v_table;
        IF v_schema <> 'core' THEN
            RAISE EXCEPTION 'Seules les tables du schéma core peuvent être corrigées (%)', s.table_cible;
        END IF;

        v_pk := split_part(s.table_cible, '.', 2) || '_id';

        SELECT format_type(a.atttypid, a.atttypmod) INTO v_type
          FROM pg_attribute a
         WHERE a.attrelid = v_table AND a.attname = s.champ AND a.attnum > 0 AND NOT a.attisdropped;
        IF v_type IS NULL THEN
            RAISE EXCEPTION 'Colonne % inconnue dans %', s.champ, s.table_cible;
        END IF;

        PERFORM set_config('app.user_id', coalesce(p_user_id::text, ''), true);

        EXECUTE format('UPDATE %s SET %I = CAST($1 AS %s) WHERE %I = $2', v_table, s.champ, v_type, v_pk)
          USING s.valeur_suggeree, s.ligne_id;

        GET DIAGNOSTICS v_nb = ROW_COUNT;
        IF v_nb <> 1 THEN
            RAISE EXCEPTION 'Ligne % introuvable dans %', s.ligne_id, s.table_cible;
        END IF;

        UPDATE quality.dq_issue
           SET statut = 'corrige', resolu_le = now(), resolu_par = p_user_id
         WHERE issue_id = s.issue_id;
    END IF;

    UPDATE quality.dq_suggestion
       SET statut   = CASE WHEN p_accepter THEN 'acceptee' ELSE 'rejetee' END,
           revu_par = p_user_id,
           revu_le  = now()
     WHERE suggestion_id = p_suggestion_id;
END;
$$;


CREATE OR REPLACE FUNCTION staging.profile_batch(p_batch_id bigint)
RETURNS integer
LANGUAGE plpgsql
AS $$
DECLARE
    v_statut text;
    v_nb     integer;
BEGIN
    SELECT statut INTO v_statut FROM staging.import_batch WHERE batch_id = p_batch_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Lot % introuvable', p_batch_id;
    END IF;
    IF v_statut = 'charge' THEN
        RAISE EXCEPTION 'Le lot % est déjà chargé', p_batch_id;
    END IF;

    DELETE FROM staging.source_column WHERE batch_id = p_batch_id;

    INSERT INTO staging.source_column
           (batch_id, nom_brut, position, nom_normalise, nb_valeurs, nb_vides, nb_distincts, exemples, type_detecte)
    WITH cellules AS (
        SELECT kv.key AS nom_brut,
               nullif(btrim(kv.value), '') AS valeur
        FROM staging.raw_row r
        CROSS JOIN LATERAL jsonb_each_text(r.payload) AS kv
        WHERE r.batch_id = p_batch_id
    ),
    stats AS (
        SELECT nom_brut,
               count(*)                                   AS nb_valeurs,
               count(*) FILTER (WHERE valeur IS NULL)     AS nb_vides,
               count(DISTINCT valeur)                     AS nb_distincts,
               (array_agg(DISTINCT valeur) FILTER (WHERE valeur IS NOT NULL))[1:5] AS exemples,
               count(*) FILTER (WHERE valeur ~* '^[^@\s]+@[^@\s]+\.[a-z]{2,}$') AS nb_email,
               count(*) FILTER (WHERE valeur ~ '^(\d{4}-\d{1,2}-\d{1,2}([ T].*)?|\d{1,2}[/.-]\d{1,2}[/.-](\d{2}|\d{4}))$') AS nb_date,
               count(*) FILTER (WHERE valeur ~* '^-?\d[\d\s  .,]*(\s?(€|eur|%))?$') AS nb_numerique
        FROM cellules
        GROUP BY nom_brut
    )
    SELECT p_batch_id,
           s.nom_brut,
           h.ord,
           ref.normalize_header(s.nom_brut),
           s.nb_valeurs,
           s.nb_vides,
           s.nb_distincts,
           to_jsonb(s.exemples),
          
           CASE
               WHEN s.nb_valeurs = s.nb_vides                                 THEN 'vide'
               WHEN s.nb_email     >= 0.8 * (s.nb_valeurs - s.nb_vides)       THEN 'email'
               WHEN s.nb_date      >= 0.8 * (s.nb_valeurs - s.nb_vides)       THEN 'date'
               WHEN s.nb_numerique >= 0.8 * (s.nb_valeurs - s.nb_vides)       THEN 'numeric'
               ELSE 'text'
           END
    FROM stats s
    CROSS JOIN (SELECT entetes FROM staging.import_batch WHERE batch_id = p_batch_id) b
    LEFT JOIN LATERAL unnest(b.entetes) WITH ORDINALITY AS h(nom, ord) ON h.nom = s.nom_brut;

    GET DIAGNOSTICS v_nb = ROW_COUNT;

    UPDATE staging.import_batch b
       SET statut    = 'profile',
           nb_lignes = (SELECT count(*) FROM staging.raw_row r WHERE r.batch_id = p_batch_id),
           signature = (SELECT md5(string_agg(sc.nom_normalise, '|' ORDER BY sc.nom_normalise))
                          FROM staging.source_column sc
                         WHERE sc.batch_id = p_batch_id)
     WHERE b.batch_id = p_batch_id;

    RETURN v_nb;
END;
$$;


CREATE OR REPLACE FUNCTION staging.suggest_mapping(p_batch_id bigint)
RETURNS integer
LANGUAGE plpgsql
AS $$
DECLARE
    v_nb integer;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM staging.source_column WHERE batch_id = p_batch_id) THEN
        RAISE EXCEPTION 'Lot % non profilé : appelez d''abord staging.profile_batch(%)', p_batch_id, p_batch_id;
    END IF;

    PERFORM set_config('pg_trgm.similarity_threshold', '0.35', true);

    DELETE FROM staging.mapping_suggestion WHERE batch_id = p_batch_id;

    INSERT INTO staging.mapping_suggestion (batch_id, nom_brut, field_code, score, methode, statut)
    WITH
    lot AS (
        SELECT tenant_id, signature FROM staging.import_batch WHERE batch_id = p_batch_id
    ),
    cols AS (
        SELECT * FROM staging.source_column WHERE batch_id = p_batch_id
    ),
    via_template AS (
        SELECT c.nom_brut, t.mapping ->> c.nom_normalise AS field_code,
               1.0::numeric AS score, 'template'::text AS methode, 1 AS priorite
        FROM cols c
        CROSS JOIN lot
        JOIN staging.mapping_template t ON t.tenant_id = lot.tenant_id AND t.signature = lot.signature
        WHERE t.mapping ? c.nom_normalise
    ),
    via_exact AS (
        SELECT c.nom_brut, s.field_code, 0.95, 'exact', 2
        FROM cols c
        JOIN ref.field_synonym s ON s.synonyme_normalise = c.nom_normalise
    ),

    via_fuzzy AS (
        SELECT c.nom_brut, f.field_code, round(least(f.sim, 0.90)::numeric, 3), 'fuzzy', 3
        FROM cols c
        CROSS JOIN LATERAL (
            SELECT s.field_code, similarity(c.nom_normalise, s.synonyme_normalise) AS sim
            FROM ref.field_synonym s
            WHERE c.nom_normalise % s.synonyme_normalise
            ORDER BY sim DESC
            LIMIT 3
        ) f
    ),
   
    cellules AS (
        SELECT DISTINCT kv.key AS nom_brut, ref.normalize_header(kv.value) AS valeur
        FROM staging.raw_row r
        CROSS JOIN LATERAL jsonb_each_text(r.payload) AS kv
        WHERE r.batch_id = p_batch_id
          AND btrim(kv.value) <> ''
    ),
    nb_cellules AS (
        SELECT nom_brut, count(*) AS n FROM cellules GROUP BY nom_brut
    ),
    via_valeurs AS (
        SELECT ce.nom_brut, vm.field_code,
               round(0.50 + 0.30 * count(DISTINCT ce.valeur)::numeric / max(nc.n), 3), 'profil', 4
        FROM cellules ce
        JOIN nb_cellules nc USING (nom_brut)
        JOIN ref.value_mapping vm
          ON vm.valeur_brute_normalisee = ce.valeur
         AND (vm.tenant_id IS NULL OR vm.tenant_id = (SELECT tenant_id FROM lot))
        GROUP BY ce.nom_brut, vm.field_code
        HAVING count(DISTINCT ce.valeur)::numeric / max(nc.n) >= 0.8
    ),
    via_type AS (
        SELECT c.nom_brut, cf.field_code, 0.60, 'profil', 4
        FROM cols c
        JOIN ref.canonical_field cf ON cf.type_donnee = 'email'
        WHERE c.type_detecte = 'email'
    ),
    candidats AS (
        SELECT * FROM via_template
        UNION ALL SELECT * FROM via_exact
        UNION ALL SELECT * FROM via_fuzzy
        UNION ALL SELECT * FROM via_valeurs
        UNION ALL SELECT * FROM via_type
    ),
    ajustes AS (
        SELECT ca.nom_brut, ca.field_code, ca.methode, ca.priorite,
               CASE
                   WHEN ca.methode = 'template' OR ca.field_code IS NULL THEN ca.score
                   WHEN ref.type_compatible(cf.type_donnee, c.type_detecte) THEN least(1, ca.score + 0.05)
                   ELSE greatest(0, ca.score - 0.30)
               END AS score
        FROM candidats ca
        JOIN cols c USING (nom_brut)
        LEFT JOIN ref.canonical_field cf ON cf.field_code = ca.field_code
    ),
    meilleur AS (
        SELECT a.*,
               row_number() OVER (PARTITION BY a.nom_brut
                                  ORDER BY (a.priorite = 1) DESC, a.score DESC, a.priorite) AS rang_colonne
        FROM ajustes a
    ),
    choix AS (
        SELECT m.*,
               row_number() OVER (PARTITION BY m.field_code ORDER BY m.score DESC, m.nom_brut) AS rang_champ
        FROM meilleur m
        WHERE m.rang_colonne = 1
    )
    SELECT p_batch_id,
           c.nom_brut,
           ch.field_code,
           coalesce(ch.score, 0),
           coalesce(ch.methode, 'aucune'),
           CASE WHEN ch.field_code IS NOT NULL AND ch.rang_champ > 1 THEN 'conflit' ELSE 'propose' END
    FROM cols c
    LEFT JOIN choix ch USING (nom_brut);

    GET DIAGNOSTICS v_nb = ROW_COUNT;
    RETURN v_nb;
END;
$$;



CREATE OR REPLACE PROCEDURE staging.validate_mapping(
    p_batch_id    bigint,
    p_corrections jsonb   DEFAULT '{}',
    p_seuil_auto  numeric DEFAULT 0.90
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_tenant_id  uuid;
    v_signature  text;
    v_restantes  text;
    v_mapping    jsonb;
BEGIN
    SELECT tenant_id, signature INTO v_tenant_id, v_signature
      FROM staging.import_batch WHERE batch_id = p_batch_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Lot % introuvable', p_batch_id;
    END IF;

    UPDATE staging.mapping_suggestion s
       SET field_code = c.value,
           score      = 1,
           methode    = 'manuel',
           statut     = 'valide'
      FROM jsonb_each_text(coalesce(p_corrections, '{}')) AS c
     WHERE s.batch_id = p_batch_id
       AND s.nom_brut = c.key;

    UPDATE staging.mapping_suggestion
       SET statut = 'valide'
     WHERE batch_id = p_batch_id
       AND statut = 'propose'
       AND score >= p_seuil_auto;

    SELECT string_agg(format('%s (%s, score %s)', nom_brut, coalesce(field_code, '?'), score), ', ')
      INTO v_restantes
      FROM staging.mapping_suggestion
     WHERE batch_id = p_batch_id AND statut <> 'valide';

    IF v_restantes IS NOT NULL THEN
        RAISE EXCEPTION 'Colonnes à valider manuellement : %', v_restantes
              USING HINT = 'Passez-les dans p_corrections, par exemple {"COL_9": "employee.email"} ou {"COL_9": null} pour l''ignorer.';
    END IF;


    INSERT INTO ref.field_synonym (field_code, synonyme_normalise, origine)
    SELECT s.field_code, sc.nom_normalise, 'appris'
      FROM staging.mapping_suggestion s
      JOIN staging.source_column sc USING (batch_id, nom_brut)
     WHERE s.batch_id = p_batch_id
       AND s.field_code IS NOT NULL
       AND s.methode IN ('fuzzy', 'manuel')
       AND sc.nom_normalise !~ '^(col|colonne|column|champ|field)_?[0-9]+$'
    ON CONFLICT (synonyme_normalise) DO NOTHING;

    SELECT jsonb_object_agg(sc.nom_normalise, s.field_code)
      INTO v_mapping
      FROM staging.mapping_suggestion s
      JOIN staging.source_column sc USING (batch_id, nom_brut)
     WHERE s.batch_id = p_batch_id;

    INSERT INTO staging.mapping_template (tenant_id, signature, mapping)
    VALUES (v_tenant_id, v_signature, v_mapping)
    ON CONFLICT (tenant_id, signature) DO UPDATE
        SET mapping         = EXCLUDED.mapping,
            nb_utilisations = staging.mapping_template.nb_utilisations + 1,
            maj_le          = now();

    UPDATE staging.import_batch SET statut = 'mappe' WHERE batch_id = p_batch_id;
END;
$$;



CREATE OR REPLACE PROCEDURE staging.load_batch(p_batch_id bigint)
LANGUAGE plpgsql
AS $$
DECLARE
    v_lot      staging.import_batch%ROWTYPE;
    v_date_ref date;
    r          record;
    v_cur      record;
    v_emp_id   bigint;
    v_ctr_id   bigint;
    v_dep_id   bigint;
    v_job_id   bigint;
    v_periode  daterange;
    v_genre    text;
    v_email    text;
    v_motif    text;
    v_type     text;
    v_taux     numeric;
    v_ok       integer := 0;
    v_ko       integer := 0;
    v_state    text;
    v_msg      text;
    v_contr    text;
BEGIN
    SELECT * INTO v_lot FROM staging.import_batch WHERE batch_id = p_batch_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Lot % introuvable', p_batch_id;
    END IF;
    IF v_lot.statut <> 'mappe' THEN
        RAISE EXCEPTION 'Le lot % doit être au statut "mappe" (statut actuel : %)', p_batch_id, v_lot.statut;
    END IF;

    v_date_ref := v_lot.importe_le::date;

    FOR r IN
        WITH m AS (
            SELECT nom_brut, field_code
            FROM staging.mapping_suggestion
            WHERE batch_id = p_batch_id AND statut = 'valide' AND field_code IS NOT NULL
        ),
        -- pivot : une ligne brute -> un objet {field_code: valeur}
        lignes AS (
            SELECT rr.num_ligne,
                   coalesce(jsonb_object_agg(m.field_code, nullif(btrim(rr.payload ->> m.nom_brut), ''))
                            FILTER (WHERE m.field_code IS NOT NULL), '{}') AS f
            FROM staging.raw_row rr
            LEFT JOIN m ON rr.payload ? m.nom_brut
            WHERE rr.batch_id = p_batch_id
            GROUP BY rr.num_ligne
        )
        SELECT l.num_ligne,
               l.f,
               l.f ->> 'employee.matricule' AS matricule,
               coalesce(l.f ->> 'employee.nom',    (ref.split_nom_complet(l.f ->> 'employee.nom_complet')).nom)    AS nom,
               coalesce(l.f ->> 'employee.prenom', (ref.split_nom_complet(l.f ->> 'employee.nom_complet')).prenom) AS prenom,
               ref.parse_date_flex(l.f ->> 'employee.date_naissance')     AS date_naissance,
               ref.map_value(v_lot.tenant_id, 'employee.genre', l.f ->> 'employee.genre') AS genre,
               lower(l.f ->> 'employee.email')                            AS email,
               ref.parse_date_flex(l.f ->> 'contract.date_debut')         AS date_debut,
               ref.parse_date_flex(l.f ->> 'contract.date_fin')           AS date_fin,
               ref.map_value(v_lot.tenant_id, 'contract.type_contrat', l.f ->> 'contract.type_contrat') AS type_contrat,
               ref.map_value(v_lot.tenant_id, 'contract.motif_fin', l.f ->> 'contract.motif_fin')       AS motif_fin,
               ref.parse_decimal_flex(replace(l.f ->> 'contract.taux_activite', '%', '')) AS taux,
               ref.parse_decimal_flex(l.f ->> 'compensation.salaire_base') AS salaire,
               l.f ->> 'assignment.departement' AS departement,
               l.f ->> 'assignment.poste'       AS poste
        FROM lignes l
        ORDER BY l.num_ligne
    LOOP
        BEGIN
            IF r.matricule IS NULL OR r.nom IS NULL OR r.prenom IS NULL OR r.date_debut IS NULL THEN
                PERFORM quality.log_issue(v_lot.tenant_id, 'IMPORT_CHAMP_MANQUANT', p_batch_id, 'staging.raw_row', r.num_ligne,
                    jsonb_build_object(
                        'manquants', to_jsonb(array_remove(ARRAY[
                            CASE WHEN r.matricule  IS NULL THEN 'matricule'  END,
                            CASE WHEN r.nom        IS NULL THEN 'nom'        END,
                            CASE WHEN r.prenom     IS NULL THEN 'prenom'     END,
                            CASE WHEN r.date_debut IS NULL THEN 'date_debut' END], NULL)),
                        'ligne', r.f));
                v_ko := v_ko + 1;
                CONTINUE;
            END IF;

            IF r.date_fin IS NOT NULL AND r.date_fin < r.date_debut THEN
                PERFORM quality.log_issue(v_lot.tenant_id, 'IMPORT_DATES_INVERSEES', p_batch_id, 'staging.raw_row', r.num_ligne,
                    jsonb_build_object('date_debut', r.date_debut, 'date_fin', r.date_fin, 'ligne', r.f));
                v_ko := v_ko + 1;
                CONTINUE;
            END IF;

            v_genre := r.genre;
            IF v_genre IS NOT NULL AND v_genre NOT IN ('F', 'M', 'X') THEN
                PERFORM quality.log_issue(v_lot.tenant_id, 'IMPORT_FORMAT_INVALIDE', p_batch_id, 'staging.raw_row', r.num_ligne,
                    jsonb_build_object('champ', 'genre', 'valeur', r.genre));
                v_genre := NULL;
            END IF;

            v_email := r.email;
            IF v_email IS NOT NULL AND v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' THEN
                PERFORM quality.log_issue(v_lot.tenant_id, 'IMPORT_FORMAT_INVALIDE', p_batch_id, 'staging.raw_row', r.num_ligne,
                    jsonb_build_object('champ', 'email', 'valeur', r.email));
                v_email := NULL;
            END IF;

            IF r.salaire IS NULL AND r.f ? 'compensation.salaire_base' AND r.f ->> 'compensation.salaire_base' IS NOT NULL THEN
                PERFORM quality.log_issue(v_lot.tenant_id, 'IMPORT_FORMAT_INVALIDE', p_batch_id, 'staging.raw_row', r.num_ligne,
                    jsonb_build_object('champ', 'salaire', 'valeur', r.f ->> 'compensation.salaire_base'));
            END IF;

            v_type  := coalesce(r.type_contrat, 'CDI');
            v_motif := CASE WHEN r.date_fin IS NULL THEN NULL ELSE r.motif_fin END;
            IF v_motif IS NOT NULL AND v_motif NOT IN ('demission', 'licenciement', 'fin_cdd', 'fin_periode_essai',
                                                       'rupture_conventionnelle', 'retraite', 'deces', 'autre') THEN
                PERFORM quality.log_issue(v_lot.tenant_id, 'IMPORT_FORMAT_INVALIDE', p_batch_id, 'staging.raw_row', r.num_ligne,
                    jsonb_build_object('champ', 'motif_fin', 'valeur', r.motif_fin));
                v_motif := 'autre';
            END IF;

            v_taux := CASE WHEN r.taux > 1 THEN r.taux / 100 ELSE r.taux END;   -- '80' ou '80%' -> 0.8

            INSERT INTO core.employee (tenant_id, matricule, nom, prenom, date_naissance, genre, email, source_batch_id)
            VALUES (v_lot.tenant_id, r.matricule, r.nom, r.prenom, r.date_naissance, v_genre, v_email, p_batch_id)
            ON CONFLICT (tenant_id, matricule) DO UPDATE
                SET nom             = EXCLUDED.nom,
                    prenom          = EXCLUDED.prenom,
                    date_naissance  = coalesce(EXCLUDED.date_naissance, core.employee.date_naissance),
                    genre           = coalesce(EXCLUDED.genre, core.employee.genre),
                    email           = coalesce(EXCLUDED.email, core.employee.email),
                    source_batch_id = EXCLUDED.source_batch_id
            RETURNING employee_id INTO v_emp_id;

            v_periode := daterange(r.date_debut, r.date_fin, '[]');

            SELECT contract_id INTO v_ctr_id
              FROM core.contract
             WHERE tenant_id = v_lot.tenant_id AND employee_id = v_emp_id AND lower(periode) = r.date_debut;

            IF FOUND THEN
                DELETE FROM core.compensation
                 WHERE contract_id = v_ctr_id AND NOT (periode && v_periode);
                UPDATE core.compensation
                   SET periode = periode * v_periode
                 WHERE contract_id = v_ctr_id AND NOT (v_periode @> periode);

                UPDATE core.contract
                   SET periode         = v_periode,
                       type_contrat    = v_type,
                       taux_activite   = coalesce(v_taux, taux_activite),
                       motif_fin       = v_motif,
                       source_batch_id = p_batch_id
                 WHERE contract_id = v_ctr_id;
            ELSE
                INSERT INTO core.contract (tenant_id, employee_id, type_contrat, periode, taux_activite, motif_fin, source_batch_id)
                VALUES (v_lot.tenant_id, v_emp_id, v_type, v_periode, coalesce(v_taux, 1), v_motif, p_batch_id)
                RETURNING contract_id INTO v_ctr_id;
            END IF;

            IF r.salaire IS NOT NULL THEN
                SELECT compensation_id, salaire_base, periode INTO v_cur
                  FROM core.compensation
                 WHERE contract_id = v_ctr_id
                 ORDER BY lower(periode) DESC
                 LIMIT 1;

                IF NOT FOUND THEN
                    INSERT INTO core.compensation (tenant_id, contract_id, salaire_base, periode, motif_changement, source_batch_id)
                    VALUES (v_lot.tenant_id, v_ctr_id, r.salaire, v_periode, 'embauche', p_batch_id);
                ELSIF v_cur.salaire_base <> r.salaire THEN
                    IF v_date_ref > lower(v_cur.periode) AND v_periode @> v_date_ref THEN
                        UPDATE core.compensation
                           SET periode = daterange(lower(periode), v_date_ref)
                         WHERE compensation_id = v_cur.compensation_id;
                        INSERT INTO core.compensation (tenant_id, contract_id, salaire_base, periode, motif_changement, source_batch_id)
                        VALUES (v_lot.tenant_id, v_ctr_id, r.salaire, daterange(v_date_ref, upper(v_periode)), 'revision', p_batch_id);
                    ELSE
                        UPDATE core.compensation
                           SET salaire_base = r.salaire, motif_changement = 'correction', source_batch_id = p_batch_id
                         WHERE compensation_id = v_cur.compensation_id;
                    END IF;
                END IF;
            END IF;

            IF r.departement IS NOT NULL AND r.poste IS NOT NULL THEN
                SELECT department_id INTO v_dep_id
                  FROM core.department
                 WHERE tenant_id = v_lot.tenant_id
                   AND (lower(code) = lower(r.departement) OR lower(nom) = lower(r.departement))
                 LIMIT 1;
                IF NOT FOUND THEN
                    INSERT INTO core.department (tenant_id, code, nom)
                    VALUES (v_lot.tenant_id, upper(ref.normalize_header(r.departement)), btrim(r.departement))
                    ON CONFLICT (tenant_id, code) DO UPDATE SET nom = core.department.nom
                    RETURNING department_id INTO v_dep_id;
                END IF;

                SELECT job_id INTO v_job_id
                  FROM core.job
                 WHERE tenant_id = v_lot.tenant_id
                   AND (lower(code) = lower(r.poste) OR lower(intitule) = lower(r.poste))
                 LIMIT 1;
                IF NOT FOUND THEN
                    INSERT INTO core.job (tenant_id, code, intitule)
                    VALUES (v_lot.tenant_id, upper(ref.normalize_header(r.poste)), btrim(r.poste))
                    ON CONFLICT (tenant_id, code) DO UPDATE SET intitule = core.job.intitule
                    RETURNING job_id INTO v_job_id;
                END IF;

                IF NOT upper_inf(v_periode) THEN
                    UPDATE core.assignment
                       SET periode = daterange(lower(periode), upper(v_periode))
                     WHERE tenant_id = v_lot.tenant_id AND employee_id = v_emp_id
                       AND periode && v_periode
                       AND lower(periode) < upper(v_periode)
                       AND (upper_inf(periode) OR upper(periode) > upper(v_periode));
                END IF;

                SELECT assignment_id, department_id, job_id, periode INTO v_cur
                  FROM core.assignment
                 WHERE tenant_id = v_lot.tenant_id AND employee_id = v_emp_id
                 ORDER BY lower(periode) DESC
                 LIMIT 1;

                IF NOT FOUND THEN
                    INSERT INTO core.assignment (tenant_id, employee_id, department_id, job_id, periode, source_batch_id)
                    VALUES (v_lot.tenant_id, v_emp_id, v_dep_id, v_job_id, v_periode, p_batch_id);
                ELSIF v_cur.department_id <> v_dep_id OR v_cur.job_id <> v_job_id THEN
                    IF v_date_ref > lower(v_cur.periode) AND v_periode @> v_date_ref THEN
                        UPDATE core.assignment
                           SET periode = daterange(lower(periode), v_date_ref)
                         WHERE assignment_id = v_cur.assignment_id;
                        INSERT INTO core.assignment (tenant_id, employee_id, department_id, job_id, periode, source_batch_id)
                        VALUES (v_lot.tenant_id, v_emp_id, v_dep_id, v_job_id, daterange(v_date_ref, upper(v_periode)), p_batch_id);
                    ELSE
                        UPDATE core.assignment
                           SET department_id = v_dep_id, job_id = v_job_id, source_batch_id = p_batch_id
                         WHERE assignment_id = v_cur.assignment_id;
                    END IF;
                END IF;
            ELSIF r.departement IS NOT NULL OR r.poste IS NOT NULL THEN
                PERFORM quality.log_issue(v_lot.tenant_id, 'IMPORT_FORMAT_INVALIDE', p_batch_id, 'staging.raw_row', r.num_ligne,
                    jsonb_build_object('champ', 'affectation', 'message', 'département ou poste manquant',
                                       'departement', r.departement, 'poste', r.poste));
            END IF;

            v_ok := v_ok + 1;

        EXCEPTION
            WHEN others THEN
                GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE,
                                        v_msg   = MESSAGE_TEXT,
                                        v_contr = CONSTRAINT_NAME;
                PERFORM quality.log_issue(v_lot.tenant_id, 'IMPORT_REJET', p_batch_id, 'staging.raw_row', r.num_ligne,
                    jsonb_build_object('sqlstate', v_state, 'message', v_msg,
                                       'contrainte', nullif(v_contr, ''), 'ligne', r.f));
                v_ko := v_ko + 1;
        END;
    END LOOP;

    UPDATE staging.import_batch
       SET statut      = CASE WHEN v_ok = 0 AND v_ko > 0 THEN 'echec' ELSE 'charge' END,
           nb_chargees = v_ok,
           nb_rejetees = v_ko
     WHERE batch_id = p_batch_id;

    RAISE NOTICE 'Lot % : % ligne(s) chargée(s), % rejetée(s) (voir quality.dq_issue)', p_batch_id, v_ok, v_ko;
END;
$$;



SELECT setseed(0.42);


INSERT INTO core.tenant (tenant_id, nom, siren, secteur) VALUES
    ('11111111-1111-1111-1111-111111111111', 'Atlas Industrie', '552100554', 'Industrie'),
    ('22222222-2222-2222-2222-222222222222', 'Boréal Services', '418765432', 'Services'),
    ('33333333-3333-3333-3333-333333333333', 'Cèdre Conseil',   '903214785', 'Conseil')
ON CONFLICT DO NOTHING;

INSERT INTO core.app_user (tenant_id, email, nom_complet, role) VALUES
    ('11111111-1111-1111-1111-111111111111', 'admin@atlas.example',    'Admin Atlas',    'admin'),
    ('11111111-1111-1111-1111-111111111111', 'rh@atlas.example',       'Équipe RH Atlas','rh'),
    ('11111111-1111-1111-1111-111111111111', 'analyste@atlas.example', 'Analyste Atlas', 'analyste'),
    ('11111111-1111-1111-1111-111111111111', 'lecture@atlas.example',  'Direction Atlas','lecture'),
    ('22222222-2222-2222-2222-222222222222', 'rh@boreal.example',      'RH Boréal',      'rh'),
    ('33333333-3333-3333-3333-333333333333', 'rh@cedre.example',       'RH Cèdre',       'rh')
ON CONFLICT DO NOTHING;



INSERT INTO core.department (tenant_id, code, nom, cost_center) VALUES
    ('11111111-1111-1111-1111-111111111111', 'DG',   'Direction Générale', NULL),
    ('22222222-2222-2222-2222-222222222222', 'DIR',  'Direction',          NULL);

INSERT INTO core.department (tenant_id, code, nom, cost_center, parent_department_id)
SELECT v.tenant_id::uuid, v.code, v.nom, v.cc, p.department_id
FROM (VALUES
    ('11111111-1111-1111-1111-111111111111', 'RH',      'Ressources Humaines', 'RH',         'DG'),
    ('11111111-1111-1111-1111-111111111111', 'FIN',     'Finance',             'Finance',    'DG'),
    ('11111111-1111-1111-1111-111111111111', 'IT',      'Informatique',        'IT',         'DG'),
    ('11111111-1111-1111-1111-111111111111', 'COM',     'Commercial',          'Commercial', 'DG'),
    ('11111111-1111-1111-1111-111111111111', 'PROD',    'Production',          'Production', 'DG'),
    ('22222222-2222-2222-2222-222222222222', 'RH',      'Ressources Humaines', 'RH',         'DIR'),
    ('22222222-2222-2222-2222-222222222222', 'ADM',     'Administration',      'Finance',    'DIR'),
    ('22222222-2222-2222-2222-222222222222', 'SI',      'Systèmes d''information', 'IT',     'DIR'),
    ('22222222-2222-2222-2222-222222222222', 'SUP',     'Support client',      'Commercial', 'DIR'),
    ('22222222-2222-2222-2222-222222222222', 'OPS',     'Opérations',          'Production', 'DIR')
) AS v(tenant_id, code, nom, cc, parent_code)
JOIN core.department p ON p.tenant_id = v.tenant_id::uuid AND p.code = v.parent_code;

INSERT INTO core.department (tenant_id, code, nom, cost_center, parent_department_id)
SELECT v.tenant_id::uuid, v.code, v.nom, v.cc, p.department_id
FROM (VALUES
    ('11111111-1111-1111-1111-111111111111', 'IT_DATA',  'Data',           'IT',         'IT'),
    ('11111111-1111-1111-1111-111111111111', 'IT_INFRA', 'Infrastructure', 'IT',         'IT'),
    ('11111111-1111-1111-1111-111111111111', 'COM_FR',   'Ventes France',  'Commercial', 'COM'),
    ('11111111-1111-1111-1111-111111111111', 'COM_EXP',  'Export',         'Commercial', 'COM'),
    ('11111111-1111-1111-1111-111111111111', 'PROD_A1',  'Atelier 1',      'Production', 'PROD'),
    ('11111111-1111-1111-1111-111111111111', 'PROD_A2',  'Atelier 2',      'Production', 'PROD')
) AS v(tenant_id, code, nom, cc, parent_code)
JOIN core.department p ON p.tenant_id = v.tenant_id::uuid AND p.code = v.parent_code;



INSERT INTO core.job (tenant_id, code, intitule, famille, niveau, salaire_min, salaire_max)
SELECT t.tenant_id, j.code, j.intitule, j.famille, j.niveau, j.smin, j.smax
FROM (VALUES
    ('CHG_RH',       'Chargé RH',                  'RH',         3, 2300, 3200),
    ('RESP_RH',      'Responsable RH',             'RH',         5, 3800, 5200),
    ('COMPTA',       'Comptable',                  'Finance',    3, 2200, 3100),
    ('CTRL_GEST',    'Contrôleur de gestion',      'Finance',    4, 3000, 4300),
    ('DATA_AN',      'Data Analyst',               'IT',         4, 2900, 4200),
    ('DATA_ENG',     'Data Engineer',              'IT',         4, 3300, 4800),
    ('ADMIN_SYS',    'Administrateur systèmes',    'IT',         4, 2800, 4000),
    ('COMMERCIAL',   'Commercial',                 'Commercial', 3, 2200, 3500),
    ('RESP_COM',     'Responsable commercial',     'Commercial', 5, 3800, 5500),
    ('OPERATEUR',    'Opérateur de production',    'Production', 1, 1800, 2300),
    ('TECH_MAINT',   'Technicien de maintenance',  'Production', 2, 2100, 2900),
    ('CHEF_ATELIER', 'Chef d''atelier',            'Production', 4, 2900, 3900)
) AS j(code, intitule, famille, niveau, smin, smax)
CROSS JOIN (VALUES ('11111111-1111-1111-1111-111111111111'::uuid),
                   ('22222222-2222-2222-2222-222222222222'::uuid)) AS t(tenant_id);


CREATE FUNCTION pg_temp.demo_generer(p_tenant uuid, p_nb integer, p_prefixe text, p_domaine text)
RETURNS void
LANGUAGE plpgsql
AS $$
DECLARE
    prenoms_f text[] := ARRAY['Camille','Léa','Manon','Chloé','Inès','Sarah','Julie','Emma','Clara','Lucie',
                              'Fatima','Amina','Nadia','Sophie','Laura','Marie','Yasmine','Élodie','Pauline','Céline'];
    prenoms_m text[] := ARRAY['Lucas','Hugo','Thomas','Nicolas','Mehdi','Karim','Julien','Antoine','Maxime','Paul',
                              'Youssef','Omar','Pierre','Louis','Romain','Alexandre','Samir','Kévin','Mathieu','David'];
    noms      text[] := ARRAY['Martin','Bernard','Dubois','Thomas','Robert','Richard','Petit','Durand','Leroy','Moreau',
                              'Simon','Laurent','Lefebvre','Michel','Garcia','David','Bertrand','Roux','Vincent','Fournier',
                              'Morel','Girard','André','Mercier','Dupont','Lambert','Bonnet','François','Martinez','Benali',
                              'Haddad','Nguyen','Diallo','Rousseau','Blanc','Guérin','Muller','Henry','Roussel','Nicolas'];
    motifs    text[] := ARRAY['demission','demission','demission','demission','rupture_conventionnelle',
                              'rupture_conventionnelle','licenciement','licenciement','retraite','fin_periode_essai'];
    types_abs text[] := ARRAY['CP','CP','CP','CP','RTT','RTT','MAL','MAL','ENF','FORM','AT'];

    v_feuilles bigint[];
    i        integer;
    v_r      float8;
    v_genre  char(1);
    v_prenom text;
    v_nom    text;
    v_emp    bigint;
    v_debut  date;
    v_fin    date;
    v_fin2   date;
    v_type   text;
    v_motif  text;
    v_p1     daterange;
    v_p2     daterange;
    v_span   daterange;
    v_dep    bigint;
    v_dep2   bigint;
    v_job    bigint;
    v_sal    numeric;
    v_mid    date;
    v_d      date;
    v_len    integer;
    v_limite date;
    rc       record;
BEGIN
    SELECT array_agg(d.department_id) INTO v_feuilles
    FROM core.department d
    WHERE d.tenant_id = p_tenant
      AND NOT EXISTS (SELECT 1 FROM core.department x WHERE x.parent_department_id = d.department_id);

    FOR i IN 1 .. p_nb LOOP
        v_r     := random();
        v_genre := CASE WHEN v_r < 0.48 THEN 'F' WHEN v_r < 0.99 THEN 'M' ELSE 'X' END;
        v_prenom := CASE WHEN v_genre = 'F' THEN prenoms_f[1 + floor(random() * array_length(prenoms_f, 1))::int]
                         ELSE prenoms_m[1 + floor(random() * array_length(prenoms_m, 1))::int] END;
        v_nom   := noms[1 + floor(random() * array_length(noms, 1))::int];
        v_debut := DATE '2019-01-01' + floor(random() * (current_date - 45 - DATE '2019-01-01'))::int;

        INSERT INTO core.employee (tenant_id, matricule, nom, prenom, date_naissance, genre, email)
        VALUES (p_tenant,
                p_prefixe || lpad(i::text, 5, '0'),
                v_nom, v_prenom,
                v_debut - (365 * (20 + floor(random() * 38)) + floor(random() * 365))::int,
                v_genre,
                ref.normalize_header(v_prenom) || '.' || ref.normalize_header(v_nom) || i || '@' || p_domaine)
        RETURNING employee_id INTO v_emp;

        v_r := random();
        v_type  := CASE WHEN v_r < 0.68 THEN 'CDI' WHEN v_r < 0.88 THEN 'CDD'
                        WHEN v_r < 0.94 THEN 'stage' ELSE 'alternance' END;
        v_motif := NULL;
        v_fin   := NULL;
        v_p2    := NULL;

        IF v_type = 'CDI' THEN
            IF random() < 0.30 AND current_date - v_debut > 120 THEN
                v_fin   := v_debut + 90 + floor(random() * (current_date - v_debut - 90))::int;
                v_motif := motifs[1 + floor(random() * array_length(motifs, 1))::int];
            END IF;
        ELSE
            v_fin := v_debut + CASE v_type WHEN 'CDD'   THEN 90 + floor(random() * 450)::int
                                           WHEN 'stage' THEN 180
                                           ELSE 730 END;
            IF v_fin < current_date AND random() < 0.92 THEN
                v_motif := 'fin_cdd';
            END IF;
        END IF;

        v_p1 := daterange(v_debut, v_fin, '[]');
        INSERT INTO core.contract (tenant_id, employee_id, type_contrat, periode, taux_activite, motif_fin)
        VALUES (p_tenant, v_emp, v_type, v_p1,
                CASE WHEN v_type = 'CDI' AND random() < 0.12 THEN 0.8 ELSE 1 END, v_motif);

        IF v_type <> 'CDI' AND v_fin < current_date - 1 AND random() < 0.35 THEN
            v_fin2  := NULL;
            v_motif := NULL;
            IF random() < 0.15 AND current_date - v_fin > 120 THEN
                v_fin2  := v_fin + 90 + floor(random() * (current_date - v_fin - 90))::int;
                v_motif := motifs[1 + floor(random() * array_length(motifs, 1))::int];
            END IF;
            v_p2 := daterange(v_fin + 1, v_fin2, '[]');
            INSERT INTO core.contract (tenant_id, employee_id, type_contrat, periode, motif_fin)
            VALUES (p_tenant, v_emp, 'CDI', v_p2, v_motif);
        END IF;

        v_span := CASE WHEN v_p2 IS NULL THEN v_p1 ELSE v_p1 + v_p2 END;

        v_dep := v_feuilles[1 + floor(random() * array_length(v_feuilles, 1))::int];
        SELECT j.job_id INTO v_job
        FROM core.job j
        JOIN core.department d ON d.department_id = v_dep AND j.famille = d.cost_center
        WHERE j.tenant_id = p_tenant
        ORDER BY random() * j.niveau   -- les postes de niveau bas sont plus fréquents
        LIMIT 1;

        v_dep2 := NULL;
        IF coalesce(upper(v_span), current_date) - lower(v_span) > 500 AND random() < 0.20 THEN
            SELECT d2.department_id INTO v_dep2
            FROM core.department d1
            JOIN core.department d2 ON d2.tenant_id = d1.tenant_id AND d2.cost_center = d1.cost_center
                                   AND d2.department_id <> d1.department_id
                                   AND d2.department_id = ANY (v_feuilles)
            WHERE d1.department_id = v_dep
            ORDER BY random()
            LIMIT 1;
        END IF;

        IF v_dep2 IS NOT NULL THEN
            v_mid := lower(v_span) + 200
                     + floor(random() * (coalesce(upper(v_span), current_date) - lower(v_span) - 250))::int;
            INSERT INTO core.assignment (tenant_id, employee_id, department_id, job_id, periode)
            VALUES (p_tenant, v_emp, v_dep,  v_job, daterange(lower(v_span), v_mid)),
                   (p_tenant, v_emp, v_dep2, v_job, daterange(v_mid, upper(v_span)));
        ELSE
            INSERT INTO core.assignment (tenant_id, employee_id, department_id, job_id, periode)
            VALUES (p_tenant, v_emp, v_dep, v_job, v_span);
        END IF;

        SELECT round((salaire_min + random() * (salaire_max - salaire_min)) / 10) * 10
          INTO v_sal FROM core.job WHERE job_id = v_job;
        IF i % 97 = 0 THEN
            v_sal := v_sal * 2.6;   
        END IF;

        FOR rc IN SELECT contract_id, periode FROM core.contract
                  WHERE employee_id = v_emp ORDER BY lower(periode)
        LOOP
            IF coalesce(upper(rc.periode), current_date) - lower(rc.periode) > 400 THEN
                INSERT INTO core.compensation (tenant_id, contract_id, salaire_base, periode, motif_changement)
                VALUES (p_tenant, rc.contract_id, v_sal,
                        daterange(lower(rc.periode), lower(rc.periode) + 365), 'embauche');
                v_sal := round(v_sal * (1.02 + random() * 0.04)::numeric, 2);
                INSERT INTO core.compensation (tenant_id, contract_id, salaire_base, periode, motif_changement)
                VALUES (p_tenant, rc.contract_id, v_sal,
                        daterange(lower(rc.periode) + 365, upper(rc.periode)), 'augmentation');
            ELSE
                INSERT INTO core.compensation (tenant_id, contract_id, salaire_base, periode, motif_changement)
                VALUES (p_tenant, rc.contract_id, v_sal, rc.periode, 'embauche');
            END IF;
            v_sal := round(v_sal * 1.03, 2);

            v_limite := least(coalesce(upper(rc.periode), current_date), current_date);
            v_d := lower(rc.periode) + 15 + floor(random() * 60)::int;
            LOOP
                v_len := 1 + floor(random() * CASE WHEN random() < 0.08 THEN 30 ELSE 5 END)::int;
                EXIT WHEN v_d + v_len >= v_limite;
                INSERT INTO core.absence (tenant_id, employee_id, absence_type, periode, nb_jours)
                VALUES (p_tenant, v_emp, types_abs[1 + floor(random() * array_length(types_abs, 1))::int],
                        daterange(v_d, v_d + v_len), v_len);
                v_d := v_d + v_len + 20 + floor(random() * 90)::int;
            END LOOP;
        END LOOP;
    END LOOP;

   
    INSERT INTO core.employee (tenant_id, matricule, nom, prenom, date_naissance, genre)
    SELECT tenant_id, matricule || '-BIS',
           CASE WHEN right(nom, 1) = 't' THEN left(nom, -1) || 'd' ELSE nom || 'e' END,
           prenom, date_naissance, genre
    FROM core.employee
    WHERE tenant_id = p_tenant
    ORDER BY employee_id
    LIMIT 3;

    UPDATE core.employee e
       SET date_naissance = (SELECT min(lower(c.periode)) FROM core.contract c WHERE c.employee_id = e.employee_id)
                            - 12 * 365
     WHERE e.employee_id = (SELECT employee_id FROM core.employee
                             WHERE tenant_id = p_tenant ORDER BY employee_id OFFSET 10 LIMIT 1);
END;
$$;

SELECT pg_temp.demo_generer('11111111-1111-1111-1111-111111111111', 450, 'A', 'atlas.example');
SELECT pg_temp.demo_generer('22222222-2222-2222-2222-222222222222', 150, 'B', 'boreal.example');


CREATE FUNCTION pg_temp.demo_recrutement(p_tenant uuid, p_nb_postes integer, p_nb_candidats integer)
RETURNS void
LANGUAGE plpgsql
AS $$
DECLARE
    sources   text[] := ARRAY['linkedin','linkedin','linkedin','jobboard','jobboard','cooptation','site_carriere','cabinet'];
    noms      text[] := ARRAY['Arnaud','Barbier','Carpentier','Delmas','Etienne','Fabre','Gauthier','Hamel',
                              'Imbert','Jacob','Klein','Lemoine','Marchand','Noël','Olivier','Perrin'];
    prenoms   text[] := ARRAY['Alice','Bastien','Chloé','Dylan','Eva','Florian','Gaëlle','Hugo','Iris','Jules',
                              'Katia','Léo','Maëva','Nathan','Océane','Rayan'];
    v_req     record;
    v_statut  text;
    v_ouv     date;
    v_clo     date;
    v_req_id  bigint;
    v_cand    record;
    v_rang    integer;
    v_date_c  date;
    v_res     text;
    v_etape   text;
    v_emp     bigint;
BEGIN
    FOR k IN 1 .. p_nb_candidats LOOP
        INSERT INTO core.candidate (tenant_id, nom, prenom, email, source)
        VALUES (p_tenant,
                noms[1 + floor(random() * array_length(noms, 1))::int],
                prenoms[1 + floor(random() * array_length(prenoms, 1))::int],
                'candidat' || k || '@mail.example',
                sources[1 + floor(random() * array_length(sources, 1))::int]);
    END LOOP;

    FOR k IN 1 .. p_nb_postes LOOP
        SELECT a.department_id, a.job_id INTO v_req
        FROM core.assignment a WHERE a.tenant_id = p_tenant ORDER BY random() LIMIT 1;

        v_ouv := DATE '2023-01-01' + floor(random() * (current_date - 20 - DATE '2023-01-01'))::int;
        v_statut := CASE WHEN v_ouv > current_date - 90 AND random() < 0.6 THEN 'ouverte'
                         WHEN random() < 0.85 THEN 'pourvue'
                         ELSE 'annulee' END;
        v_clo := CASE WHEN v_statut = 'ouverte' THEN NULL
                      ELSE least(v_ouv + 25 + floor(random() * 70)::int, current_date) END;

        INSERT INTO core.requisition (tenant_id, department_id, job_id, ouverte_le, cloturee_le, statut)
        VALUES (p_tenant, v_req.department_id, v_req.job_id, v_ouv, v_clo, v_statut)
        RETURNING requisition_id INTO v_req_id;

        v_rang := 0;
        FOR v_cand IN SELECT candidate_id FROM core.candidate WHERE tenant_id = p_tenant
                      ORDER BY random() LIMIT 5 + floor(random() * 16)::int
        LOOP
            v_rang   := v_rang + 1;
            v_date_c := v_ouv + floor(random() * 20)::int;
            v_emp    := NULL;

            IF v_statut = 'pourvue' AND v_rang = 1 THEN
                v_res := 'embauche';
                v_etape := 'cloture';
                SELECT employee_id INTO v_emp FROM core.employee
                WHERE tenant_id = p_tenant ORDER BY random() LIMIT 1;
            ELSIF v_statut = 'ouverte' AND random() < 0.6 THEN
                v_res := 'en_cours';
                v_etape := (ARRAY['candidature','preselection','entretien','offre'])[1 + floor(random() * 4)::int];
            ELSE
                v_res := CASE WHEN random() < 0.85 THEN 'refuse' ELSE 'desiste' END;
                v_etape := (ARRAY['candidature','preselection','entretien'])[1 + floor(random() * 3)::int];
            END IF;

            INSERT INTO core.application (tenant_id, requisition_id, candidate_id, etape, date_candidature,
                                          date_decision, resultat, hired_employee_id)
            VALUES (p_tenant, v_req_id, v_cand.candidate_id, v_etape, v_date_c,
                    CASE WHEN v_res = 'en_cours' THEN NULL
                         ELSE greatest(v_date_c, coalesce(v_clo, v_date_c + 15)) END,
                    v_res, v_emp);
        END LOOP;
    END LOOP;
END;
$$;

SELECT pg_temp.demo_recrutement('11111111-1111-1111-1111-111111111111', 40, 300);

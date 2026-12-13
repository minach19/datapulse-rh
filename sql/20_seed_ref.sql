
INSERT INTO ref.canonical_field (field_code, type_donnee, obligatoire, description) VALUES
    ('employee.matricule',      'code',    true,  'Identifiant de l''employé dans le SIRH du client'),
    ('employee.nom',            'text',    true,  'Nom de famille'),
    ('employee.prenom',         'text',    true,  'Prénom'),
    ('employee.nom_complet',    'text',    false, 'Nom et prénom dans une seule colonne (découpé au chargement)'),
    ('employee.date_naissance', 'date',    false, 'Date de naissance'),
    ('employee.genre',          'code',    false, 'Genre : F, M ou X'),
    ('employee.email',          'email',   false, 'Adresse email professionnelle'),
    ('contract.date_debut',     'date',    true,  'Date de début du contrat (embauche)'),
    ('contract.date_fin',       'date',    false, 'Date de fin du contrat (sortie)'),
    ('contract.type_contrat',   'code',    false, 'CDI, CDD, stage, alternance, interim'),
    ('contract.taux_activite',  'numeric', false, 'Temps de travail (1 = temps plein)'),
    ('contract.motif_fin',      'code',    false, 'Motif de fin de contrat'),
    ('compensation.salaire_base','numeric',false, 'Salaire mensuel brut de base'),
    ('assignment.departement',  'text',    false, 'Département / service'),
    ('assignment.poste',        'text',    false, 'Intitulé du poste')
ON CONFLICT DO NOTHING;



INSERT INTO ref.field_synonym (field_code, synonyme_normalise)
SELECT v.field_code, s.synonyme
FROM (VALUES
    ('employee.matricule',       ARRAY['matricule', 'mat', 'id_emp', 'id_employe', 'id_salarie', 'employee_id',
                                       'emp_id', 'num_salarie', 'numero_salarie', 'code_salarie', 'personnel_number']),
    ('employee.nom',             ARRAY['nom', 'nom_famille', 'nom_de_famille', 'nom_salarie', 'nom_usuel',
                                       'last_name', 'lastname', 'surname', 'family_name']),
    ('employee.prenom',          ARRAY['prenom', 'prenom_salarie', 'first_name', 'firstname', 'given_name']),
    ('employee.nom_complet',     ARRAY['nom_complet', 'nom_prenom', 'nom_et_prenom', 'full_name', 'fullname',
                                       'salarie', 'employe', 'collaborateur', 'name']),
    ('employee.date_naissance',  ARRAY['date_naissance', 'date_de_naissance', 'dt_naissance', 'ddn', 'naissance',
                                       'birth_date', 'birthdate', 'date_of_birth', 'dob']),
    ('employee.genre',           ARRAY['genre', 'sexe', 'gender', 'sex', 'civilite']),
    ('employee.email',           ARRAY['email', 'e_mail', 'mail', 'courriel', 'adresse_mail', 'adresse_email',
                                       'email_pro', 'work_email']),
    ('contract.date_debut',      ARRAY['date_entree', 'date_embauche', 'date_d_embauche', 'date_debut',
                                       'date_debut_contrat', 'dt_embauche', 'dt_entree', 'hire_date', 'start_date',
                                       'date_arrivee', 'entree']),
    ('contract.date_fin',        ARRAY['date_sortie', 'date_de_sortie', 'date_fin', 'date_fin_contrat', 'dt_sortie',
                                       'date_depart', 'end_date', 'termination_date', 'leave_date', 'sortie']),
    ('contract.type_contrat',    ARRAY['type_contrat', 'type_de_contrat', 'contrat', 'nature_contrat',
                                       'contract_type', 'employment_type']),
    ('contract.taux_activite',   ARRAY['taux_activite', 'temps_travail', 'temps_de_travail', 'etp', 'fte',
                                       'quotite', 'taux_emploi']),
    ('contract.motif_fin',       ARRAY['motif_sortie', 'motif_de_sortie', 'motif_depart', 'motif_de_depart',
                                       'motif_fin', 'raison_depart', 'termination_reason', 'exit_reason']),
    ('compensation.salaire_base',ARRAY['salaire', 'salaire_brut', 'salaire_base', 'salaire_mensuel',
                                       'salaire_brut_mensuel', 'remuneration', 'remuneration_brute', 'brut_mensuel',
                                       'base_salary', 'salary', 'monthly_salary']),
    ('assignment.departement',   ARRAY['departement', 'service', 'direction', 'department', 'dept', 'dpt',
                                       'unite', 'business_unit', 'equipe']),
    ('assignment.poste',         ARRAY['poste', 'fonction', 'emploi', 'intitule_poste', 'job_title', 'job',
                                       'title', 'position', 'metier'])
) AS v(field_code, synonymes)
CROSS JOIN LATERAL unnest(v.synonymes) AS s(synonyme)
ON CONFLICT DO NOTHING;



INSERT INTO ref.value_mapping (tenant_id, field_code, valeur_brute_normalisee, valeur_canonique)
SELECT NULL, v.field_code, s.brute, v.canonique
FROM (VALUES
    ('employee.genre',        'M',          ARRAY['m', 'h', 'homme', 'masculin', 'male', 'man', 'monsieur', 'mr']),
    ('employee.genre',        'F',          ARRAY['f', 'femme', 'feminin', 'female', 'woman', 'madame', 'mme', 'mlle']),
    ('employee.genre',        'X',          ARRAY['x', 'autre', 'non_binaire', 'other']),
    ('contract.type_contrat', 'CDI',        ARRAY['cdi', 'contrat_a_duree_indeterminee', 'permanent', 'indetermine']),
    ('contract.type_contrat', 'CDD',        ARRAY['cdd', 'contrat_a_duree_determinee', 'fixed_term', 'temporary', 'determine']),
    ('contract.type_contrat', 'stage',      ARRAY['stage', 'stagiaire', 'internship', 'intern']),
    ('contract.type_contrat', 'alternance', ARRAY['alternance', 'alternant', 'apprentissage', 'apprenti',
                                                  'contrat_pro', 'contrat_de_professionnalisation']),
    ('contract.type_contrat', 'interim',    ARRAY['interim', 'interimaire']),
    ('contract.motif_fin', 'demission',               ARRAY['demission', 'resignation']),
    ('contract.motif_fin', 'licenciement',            ARRAY['licenciement', 'dismissal', 'layoff']),
    ('contract.motif_fin', 'fin_cdd',                 ARRAY['fin_cdd', 'fin_de_cdd', 'fin_de_contrat', 'end_of_contract']),
    ('contract.motif_fin', 'rupture_conventionnelle', ARRAY['rupture_conventionnelle', 'rc', 'mutual_agreement']),
    ('contract.motif_fin', 'retraite',                ARRAY['retraite', 'depart_en_retraite', 'retirement']),
    ('contract.motif_fin', 'fin_periode_essai',       ARRAY['fin_periode_essai', 'fin_de_periode_d_essai', 'probation']),
    ('contract.motif_fin', 'deces',                   ARRAY['deces', 'death']),
    ('contract.motif_fin', 'autre',                   ARRAY['autre', 'other'])
) AS v(field_code, canonique, brutes)
CROSS JOIN LATERAL unnest(v.brutes) AS s(brute)
ON CONFLICT DO NOTHING;



INSERT INTO ref.absence_type (code, libelle, categorie, est_payee) VALUES
    ('CP',   'Congés payés',                'conges',    true),
    ('RTT',  'Réduction du temps de travail','conges',   true),
    ('MAL',  'Maladie',                     'maladie',   true),
    ('AT',   'Accident du travail',         'maladie',   true),
    ('MAT',  'Congé maternité',             'familial',  true),
    ('PAT',  'Congé paternité',             'familial',  true),
    ('ENF',  'Enfant malade',               'familial',  false),
    ('FORM', 'Formation',                   'formation', true),
    ('SS',   'Congé sans solde',            'autre',     false)
ON CONFLICT DO NOTHING;



INSERT INTO quality.dq_rule (code, description, severite, table_cible) VALUES
    ('IMPORT_CHAMP_MANQUANT',      'Ligne importée sans matricule, nom, prénom ou date de début lisible', 'bloquant', 'staging.raw_row'),
    ('IMPORT_DATES_INVERSEES',     'Date de fin antérieure à la date de début',                          'bloquant', 'staging.raw_row'),
    ('IMPORT_FORMAT_INVALIDE',     'Valeur illisible écartée (email, genre, salaire, motif...)',         'warning',  'staging.raw_row'),
    ('IMPORT_REJET',               'Ligne refusée par une contrainte de la base',                        'bloquant', 'staging.raw_row'),
    ('EMP_DOUBLON_PROBABLE',       'Deux employés aux noms très proches et même date de naissance',      'warning',  'core.employee'),
    ('EMP_AGE_INCOHERENT',         'Âge à l''embauche inférieur à 15 ans ou supérieur à 75 ans',         'warning',  'core.employee'),
    ('EMP_ACTIF_SANS_AFFECTATION', 'Employé sous contrat sans département ni poste',                     'warning',  'core.employee'),
    ('CTR_FIN_SANS_MOTIF',         'Contrat terminé sans motif de fin',                                  'warning',  'core.contract'),
    ('ASG_HORS_CONTRAT',           'Affectation qui dépasse la période des contrats',                    'warning',  'core.assignment'),
    ('SAL_HORS_FOURCHETTE',        'Salaire actuel hors de la fourchette du poste (±10 %)',              'warning',  'core.compensation'),
    ('SAL_ATYPIQUE',               'Salaire à plus de 2,5 écarts-types de la moyenne du poste',          'info',     'core.compensation'),
    ('ABS_LONGUE_DUREE',           'Absence de plus de 90 jours',                                        'info',     'core.absence')
ON CONFLICT DO NOTHING;

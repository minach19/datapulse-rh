
WITH lot AS (
    INSERT INTO staging.import_batch (tenant_id, nom_fichier, hash_fichier, entetes)
    VALUES ('11111111-1111-1111-1111-111111111111',
            'export_paie_atlas_2026-11.csv',
            encode(sha256(convert_to('export_paie_atlas_2026-11.csv', 'UTF8')), 'hex'),
            ARRAY['Matricule','Nom','Prénom','Date entrée','Date de sortie','Motif de départ',
                  'Salaire brut','Sexe','Service','Poste','Type de contrat'])
    RETURNING batch_id
)
INSERT INTO staging.raw_row (batch_id, num_ligne, payload)
SELECT lot.batch_id, l.n, l.ligne
FROM lot,
     jsonb_array_elements($json$[
  {"Matricule":"IMP-A-001","Nom":"Lambert","Prénom":"Chloé","Date entrée":"15/03/2022","Date de sortie":"","Motif de départ":"","Salaire brut":"2 850,00","Sexe":"F","Service":"Data","Poste":"Data Analyst","Type de contrat":"CDI"},
  {"Matricule":"IMP-A-002","Nom":"Moreau","Prénom":"Hugo","Date entrée":"01/09/2021","Date de sortie":"30/06/2025","Motif de départ":"Démission","Salaire brut":"3 400,00","Sexe":"H","Service":"Infrastructure","Poste":"Administrateur systèmes","Type de contrat":"CDI"},
  {"Matricule":"IMP-A-003","Nom":"Nguyen","Prénom":"Linh","Date entrée":"2023-01-09","Date de sortie":"","Motif de départ":"","Salaire brut":"2450.5","Sexe":"Femme","Service":"Ventes France","Poste":"Commercial","Type de contrat":"Contrat à durée indéterminée"},
  {"Matricule":"","Nom":"Fabre","Prénom":"Iris","Date entrée":"12/04/2024","Date de sortie":"","Motif de départ":"","Salaire brut":"2 300","Sexe":"F","Service":"Atelier 2","Poste":"Opérateur de production","Type de contrat":"CDI"},
  {"Matricule":"IMP-A-005","Nom":"Diallo","Prénom":"Moussa","Date entrée":"31/02/2023","Date de sortie":"","Motif de départ":"","Salaire brut":"2 100","Sexe":"M","Service":"Atelier 1","Poste":"Opérateur de production","Type de contrat":"CDI"},
  {"Matricule":"IMP-A-006","Nom":"Petit","Prénom":"Laura","Date entrée":"10/01/2024","Date de sortie":"05/01/2024","Motif de départ":"Fin de CDD","Salaire brut":"2 200","Sexe":"F","Service":"Finance","Poste":"Comptable","Type de contrat":"CDD"},
  {"Matricule":"IMP-A-007","Nom":"Roux","Prénom":"Karim","Date entrée":"45292","Date de sortie":"","Motif de départ":"","Salaire brut":"3.100,00","Sexe":"M","Service":"Atelier 1","Poste":"Technicien de maintenance","Type de contrat":"CDD"},
  {"Matricule":"IMP-A-008","Nom":"Benali","Prénom":"Sarah","Date entrée":"02/05/2022","Date de sortie":"","Motif de départ":"","Salaire brut":"2 300","Sexe":"Femme","Service":"Paie","Poste":"Gestionnaire paie","Type de contrat":"CDI"},
  {"Matricule":"IMP-A-009","Nom":"Klein","Prénom":"Jules","Date entrée":"03/10/2022","Date de sortie":"31/03/2023","Motif de départ":"Fin de contrat","Salaire brut":"1 950","Sexe":"Masculin","Service":"Atelier 2","Poste":"Opérateur de production","Type de contrat":"CDD"}
]$json$::jsonb) WITH ORDINALITY AS l(ligne, n);



WITH lot AS (
    INSERT INTO staging.import_batch (tenant_id, nom_fichier, hash_fichier, entetes)
    VALUES ('22222222-2222-2222-2222-222222222222',
            'EXTRACT_SIRH_BOREAL.xlsx',
            encode(sha256(convert_to('EXTRACT_SIRH_BOREAL.xlsx', 'UTF8')), 'hex'),
            ARRAY['ID_EMP','NOM_COMPLET','DATE_EMB','REMUNERATION','GENRE','DEPT','FONCTION','CONTRAT','COL_9','DT_NAISS'])
    RETURNING batch_id
)
INSERT INTO staging.raw_row (batch_id, num_ligne, payload)
SELECT lot.batch_id, l.n, l.ligne
FROM lot,
     jsonb_array_elements($json$[
  {"ID_EMP":"B-9001","NOM_COMPLET":"DUPONT Jean-Marc","DATE_EMB":"2020-02-03","REMUNERATION":"2600","GENRE":"Homme","DEPT":"Opérations","FONCTION":"Opérateur de production","CONTRAT":"CDI","COL_9":"jm.dupont@boreal.example","DT_NAISS":"12/07/1985"},
  {"ID_EMP":"B-9002","NOM_COMPLET":"Martin, Sophie","DATE_EMB":"2021-06-14","REMUNERATION":"3150","GENRE":"Femme","DEPT":"Support client","FONCTION":"Commercial","CONTRAT":"CDI","COL_9":"s.martin@boreal.example","DT_NAISS":"03/02/1990"},
  {"ID_EMP":"B-9003","NOM_COMPLET":"Kévin LEROY","DATE_EMB":"2024-09-02","REMUNERATION":"2050","GENRE":"Homme","DEPT":"Opérations","FONCTION":"Technicien de maintenance","CONTRAT":"CDI","COL_9":"k.leroy@boreal.example","DT_NAISS":"21/11/1998"},
  {"ID_EMP":"B-9004","NOM_COMPLET":"DIALLO Awa","DATE_EMB":"2025-03-01","REMUNERATION":"1200","GENRE":"Femme","DEPT":"Administration","FONCTION":"Comptable","CONTRAT":"Stagiaire","COL_9":"a.diallo@boreal.example","DT_NAISS":"08/05/2003"},
  {"ID_EMP":"B-9005","NOM_COMPLET":"Garcia Lucas","DATE_EMB":"2022-11-21","REMUNERATION":"4100","GENRE":"Homme","DEPT":"Systèmes d'information","FONCTION":"Data Engineer","CONTRAT":"CDI","COL_9":"l.garcia@boreal.example","DT_NAISS":"30/09/1992"}
]$json$::jsonb) WITH ORDINALITY AS l(ligne, n);



WITH lot AS (
    INSERT INTO staging.import_batch (tenant_id, nom_fichier, hash_fichier, entetes)
    VALUES ('33333333-3333-3333-3333-333333333333',
            'hr_export_cedre.csv',
            encode(sha256(convert_to('hr_export_cedre.csv', 'UTF8')), 'hex'),
            ARRAY['employee_id','last_name','first_name','birth_date','gender','hire_date','end_date',
                  'exit_reason','contract_type','department','job_title','base_salary','fte'])
    RETURNING batch_id
)
INSERT INTO staging.raw_row (batch_id, num_ligne, payload)
SELECT lot.batch_id, l.n, l.ligne
FROM lot,
     jsonb_array_elements($json$[
  {"employee_id":"C001","last_name":"Rousseau","first_name":"Claire","birth_date":"1984-04-17","gender":"F","hire_date":"2018-09-03","end_date":"","exit_reason":"","contract_type":"Permanent","department":"Strategy","job_title":"Senior Consultant","base_salary":"5,200.00","fte":"100%"},
  {"employee_id":"C002","last_name":"Henry","first_name":"Paul","birth_date":"1991-12-01","gender":"M","hire_date":"2020-01-06","end_date":"2025-08-29","exit_reason":"Resignation","contract_type":"Permanent","department":"Strategy","job_title":"Consultant","base_salary":"4,100.00","fte":"100%"},
  {"employee_id":"C003","last_name":"Haddad","first_name":"Nadia","birth_date":"1996-06-25","gender":"F","hire_date":"2023-02-13","end_date":"","exit_reason":"","contract_type":"Permanent","department":"Data & AI","job_title":"Data Analyst","base_salary":"3,700.00","fte":"80%"},
  {"employee_id":"C004","last_name":"Blanc","first_name":"Antoine","birth_date":"2001-03-09","gender":"M","hire_date":"2024-09-02","end_date":"2026-08-31","exit_reason":"","contract_type":"Apprenti","department":"Data & AI","job_title":"Data Engineer","base_salary":"1,450.00","fte":"100%"},
  {"employee_id":"C005","last_name":"Muller","first_name":"Eva","birth_date":"1979-10-30","gender":"female","hire_date":"2015-05-04","end_date":"","exit_reason":"","contract_type":"Permanent","department":"Operations","job_title":"Office Manager","base_salary":"3,300.00","fte":"100%"}
]$json$::jsonb) WITH ORDINALITY AS l(ligne, n);

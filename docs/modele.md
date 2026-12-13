# DataPulse RH : modèle de données

Les diagrammes sont écrits en Mermaid : GitHub les affiche directement.
Notation : `||--o{` = « un vers plusieurs », `|o--o{` = « zéro ou un vers plusieurs ».

Conventions du modèle :
- chaque table métier porte `tenant_id` ; les clés étrangères sont **composites** `(tenant_id, id)` ;
- les données qui changent dans le temps ont une colonne `periode daterange` (`[début, fin)`, fin vide = en cours) ;
- `source_batch_id` relie chaque ligne de `core` au fichier dont elle vient.

---

## 1. Schéma `core` : le cœur RH

```mermaid
erDiagram
    tenant ||--o{ app_user : "a"
    tenant ||--o{ department : "a"
    tenant ||--o{ job : "a"
    tenant ||--o{ employee : "emploie"
    department |o--o{ department : "parent de"
    employee ||--o{ contract : "signe"
    contract ||--o{ compensation : "rémunère"
    employee ||--o{ assignment : "est affecté"
    department ||--o{ assignment : "accueille"
    job ||--o{ assignment : "définit"
    employee |o--o{ assignment : "manage"
    employee ||--o{ absence : "pose"
    absence_type ||--o{ absence : "type"
    department ||--o{ requisition : "ouvre"
    job ||--o{ requisition : "pour"
    requisition ||--o{ application : "reçoit"
    candidate ||--o{ application : "postule"
    employee |o--o{ application : "embauché via"

    tenant {
        uuid tenant_id PK
        text nom
        char siren UK
        text secteur
        boolean actif
    }
    app_user {
        bigint user_id PK
        uuid tenant_id FK
        text email UK
        text role "admin | rh | analyste | lecture"
    }
    department {
        bigint department_id PK
        uuid tenant_id FK
        text code UK
        text nom
        bigint parent_department_id FK
        text cost_center
    }
    job {
        bigint job_id PK
        uuid tenant_id FK
        text code UK
        text intitule
        text famille
        smallint niveau
        numeric salaire_min
        numeric salaire_max
    }
    employee {
        bigint employee_id PK
        uuid tenant_id FK
        text matricule UK
        text nom
        text prenom
        date date_naissance
        char genre "F | M | X"
        text email
        bigint source_batch_id FK
    }
    contract {
        bigint contract_id PK
        uuid tenant_id FK
        bigint employee_id FK
        text type_contrat "CDI | CDD | stage | alternance | interim"
        daterange periode "EXCLUDE : pas de chevauchement"
        numeric taux_activite
        text motif_fin
    }
    assignment {
        bigint assignment_id PK
        uuid tenant_id FK
        bigint employee_id FK
        bigint department_id FK
        bigint job_id FK
        bigint manager_id FK
        daterange periode "EXCLUDE + couverte par un contrat"
    }
    compensation {
        bigint compensation_id PK
        uuid tenant_id FK
        bigint contract_id FK
        numeric salaire_base
        char devise
        daterange periode "EXCLUDE + incluse dans le contrat"
        text motif_changement
    }
    absence_type {
        text code PK
        text libelle
        text categorie
        boolean est_payee
    }
    absence {
        bigint absence_id PK
        uuid tenant_id FK
        bigint employee_id FK
        text absence_type FK
        daterange periode "EXCLUDE + couverte par un contrat"
        numeric nb_jours
    }
    requisition {
        bigint requisition_id PK
        uuid tenant_id FK
        bigint department_id FK
        bigint job_id FK
        date ouverte_le
        date cloturee_le
        text statut
    }
    candidate {
        bigint candidate_id PK
        uuid tenant_id FK
        text nom
        text email
        text source
    }
    application {
        bigint application_id PK
        uuid tenant_id FK
        bigint requisition_id FK
        bigint candidate_id FK
        text etape
        text resultat
        bigint hired_employee_id FK
    }
```

---

## 2. Import et mapping (`staging` + `ref`)

```mermaid
erDiagram
    tenant ||--o{ import_batch : "importe"
    import_batch ||--o{ raw_row : "contient"
    import_batch ||--o{ source_column : "profil"
    source_column ||--o| mapping_suggestion : "proposition"
    canonical_field |o--o{ mapping_suggestion : "cible"
    canonical_field ||--o{ field_synonym : "connu sous"
    canonical_field ||--o{ value_mapping : "traduit"
    tenant |o--o{ value_mapping : "règle propre"
    tenant ||--o{ mapping_template : "formats connus"
    import_batch |o--o{ employee : "origine"

    import_batch {
        bigint batch_id PK
        uuid tenant_id FK
        text nom_fichier
        text hash_fichier UK "refuse un fichier déjà importé"
        text_array entetes
        text signature "md5 des colonnes"
        text statut "recu > profile > mappe > charge"
    }
    raw_row {
        bigint batch_id PK
        int num_ligne PK
        jsonb payload "ligne brute, colonnes d'origine"
    }
    source_column {
        bigint batch_id PK
        text nom_brut PK
        text nom_normalise
        text type_detecte "date | numeric | email | text"
        jsonb exemples
    }
    mapping_suggestion {
        bigint suggestion_id PK
        bigint batch_id FK
        text nom_brut FK
        text field_code FK
        numeric score
        text methode "template | exact | fuzzy | profil | manuel"
        text statut "propose | conflit | valide"
    }
    mapping_template {
        bigint template_id PK
        uuid tenant_id FK
        text signature UK
        jsonb mapping
    }
    canonical_field {
        text field_code PK "ex : contract.date_debut"
        text entite "colonne générée"
        text type_donnee
        boolean obligatoire
    }
    field_synonym {
        bigint synonym_id PK
        text field_code FK
        text synonyme_normalise UK "index trigramme"
        text origine "initial | appris"
    }
    value_mapping {
        bigint value_mapping_id PK
        uuid tenant_id FK "NULL = règle globale"
        text field_code FK
        text valeur_brute_normalisee
        text valeur_canonique
    }
    employee {
        bigint employee_id PK
        bigint source_batch_id FK
    }
```

---

## 3. Qualité et audit (`quality` + `audit`)

```mermaid
erDiagram
    dq_rule ||--o{ dq_issue : "détecte"
    dq_issue ||--o{ dq_suggestion : "propose"
    import_batch |o--o{ dq_issue : "pendant l'import"
    app_user |o--o{ dq_suggestion : "valide"
    tenant ||--o{ dq_issue : "concerne"

    dq_rule {
        int rule_id PK
        text code UK
        text severite "info | warning | bloquant"
        text table_cible
        boolean actif
    }
    dq_issue {
        bigint issue_id PK
        uuid tenant_id FK
        int rule_id FK
        bigint batch_id FK
        text table_cible
        bigint ligne_id
        jsonb details
        text statut "ouvert | corrige | ignore"
    }
    dq_suggestion {
        bigint suggestion_id PK
        bigint issue_id FK
        text champ
        text valeur_suggeree
        numeric confiance
        text statut "en_attente | acceptee | rejetee"
        bigint revu_par FK
    }
    change_log {
        bigint log_id PK
        timestamptz changed_at PK "clé de partition (par mois)"
        uuid tenant_id
        text table_name
        bigint row_pk
        text operation
        jsonb old_data
        jsonb new_data
        text_array champs_modifies
        text changed_by
    }
```

`audit.change_log` n'a pas de clé étrangère : un journal doit survivre à la suppression des lignes qu'il décrit.

---

## 4. Modèle en étoile (`analytics`)

```mermaid
erDiagram
    dim_date ||--o{ fact_headcount_monthly : "fin de mois"
    dim_department ||--o{ fact_headcount_monthly : "dimension"
    dim_job ||--o{ fact_headcount_monthly : "dimension"
    dim_employee ||--o{ fact_headcount_monthly : "version"
    dim_date ||--o{ fact_movement : "date"
    dim_department ||--o{ fact_movement : "dimension"
    dim_date ||--o{ fact_absence : "jour ouvré"
    dim_employee ||--o{ fact_absence : "dimension"

    dim_date {
        int date_id PK "AAAAMMJJ"
        date jour
        smallint annee
        smallint mois
        boolean est_weekend
        boolean est_fin_de_mois
    }
    dim_department {
        bigint department_id PK
        text chemin "Direction > IT > Data"
        int niveau
        text direction
    }
    dim_job {
        bigint job_id PK
        text intitule
        text famille
    }
    dim_employee {
        bigint employee_version_id PK "SCD type 2"
        bigint employee_id
        date valide_du
        date valide_au
        boolean est_version_courante
    }
    fact_headcount_monthly {
        uuid tenant_id
        int date_id FK
        bigint employee_id
        bigint department_id FK
        bigint job_id FK
        text type_contrat
        numeric taux_activite
        numeric salaire_base
        int anciennete_mois
    }
    fact_movement {
        uuid tenant_id
        date date_mouvement
        text type_mouvement "entree | sortie | mobilite"
        text motif
        boolean sortie_volontaire
        bigint department_id FK
    }
    fact_absence {
        bigint absence_id
        int date_id FK
        text categorie
        numeric fraction_jour
    }
```

Les indicateurs (`v_kpi_mensuel`, `v_absenteisme_mensuel`, `v_remuneration_par_poste`,
`v_recrutement_par_source`, `v_qualite_donnees`) sont des vues construites sur ces tables,
filtrées sur l'entreprise de la session.

# DataPulse RH

Plateforme de **People Analytics** sous PostgreSQL : elle importe des fichiers RH
hétérogènes (chaque RH nomme ses colonnes à sa façon), les standardise, contrôle
leur qualité et les transforme en indicateurs fiables.

> Toutes les données sont **fictives** et générées par les scripts.

## Lancer le projet

### Option 1 : avec Docker (recommandé)

```powershell
docker compose up -d
docker compose exec db psql -U postgres -d datapulse -f /sql/30_demo_pipeline.sql
```

Au premier démarrage, le conteneur crée la base `datapulse` et exécute `sql/run_all.sql`.
Connexion depuis un client (DBeaver, pgAdmin, psql) : `localhost`, port **5433**,
utilisateur `postgres`, mot de passe `datapulse` (modifiable via un fichier `.env`,
voir `.env.example`). Pour tout reconstruire : `docker compose down -v` puis `up -d`.

### Option 2 : avec un PostgreSQL local

Prérequis : PostgreSQL 15 ou plus (testé sur 17).

```powershell
createdb -U postgres datapulse
psql -U postgres -d datapulse -f sql/run_all.sql
psql -U postgres -d datapulse -f sql/30_demo_pipeline.sql
```

`run_all.sql` commence par **supprimer** les schémas du projet (`00_reset.sql`)
puis reconstruit tout, données de démonstration comprises (environ 10 secondes).
`30_demo_pipeline.sql` déroule la démonstration complète.

## Modèle de données

Les diagrammes complets (core, import et mapping, qualité et audit, modèle en étoile)
sont dans [docs/modele.md](docs/modele.md).

## Architecture

```
Fichier CSV / Excel
      │  (Python / pandas : lecture -> jsonb)
      ▼
 STAGING  ◄── REF (champs canoniques, synonymes, traductions de valeurs)
  profil des colonnes -> mapping proposé -> validation humaine -> chargement
      │
      ▼
 CORE  (données propres, historisées)  ──► QUALITY (anomalies, corrections)
      │                                ──► AUDIT   (journal des modifications)
      ▼
 ANALYTICS (modèle en étoile + vues d'indicateurs)
```

| Schéma | Contenu |
|---|---|
| `core` | entreprises, utilisateurs, départements, postes, employés, contrats, affectations, salaires, absences, recrutement |
| `ref` | champs canoniques, synonymes de colonnes, traduction des valeurs, types d'absence |
| `staging` | lots importés, lignes brutes (jsonb), profil des colonnes, mapping |
| `quality` | règles, anomalies, corrections proposées |
| `audit` | journal des INSERT / UPDATE / DELETE, partitionné par mois |
| `analytics` | dimensions, faits, indicateurs |

## Le défi central : des colonnes différentes d'un RH à l'autre

| RH | Colonnes |
|---|---|
| Atlas | `Matricule ; Nom ; Prénom ; Date entrée ; Salaire brut ; Sexe` |
| Boréal | `ID_EMP , NOM_COMPLET , DATE_EMB , REMUNERATION , GENRE , COL_9` |
| Cèdre | `employee_id, last_name, first_name, hire_date, base_salary, gender` |

Pour chaque colonne, `staging.suggest_mapping` essaie en cascade :

1. **template** : format déjà vu pour cette entreprise (score 1.0) ;
2. **exact** : synonyme connu après normalisation (`'Date Entrée '` -> `date_entree`) ;
3. **fuzzy** : synonyme approchant avec `pg_trgm` (`DATE_EMB` ≈ `date_embauche`) ;
4. **profil** : contenu de la colonne (`COL_9` ne contient que des emails ; `H/F` -> genre).

Le score est ajusté selon le type détecté, puis une fonction de fenêtrage garde le
meilleur candidat par colonne. Au-dessus de 0.90 la validation est automatique ;
en dessous, un humain confirme, et son choix devient un **synonyme appris**.

## Ce que le projet démontre en SQL

| Notion | Où |
|---|---|
| Clés étrangères composites (`tenant_id`, id) contre le mélange d'entreprises | `03` à `06` |
| `daterange` + contraintes `EXCLUDE USING gist` (pas de contrats qui se chevauchent) | `04_core_employee.sql` |
| Multiranges (`range_agg`) : une affectation doit être couverte par les contrats | `04`, `12` |
| CTE récursive (hiérarchie des départements, détection de cycles) | `03`, `14` |
| Colonnes générées, `UNIQUE NULLS NOT DISTINCT`, index partiels et sur expression | `07`, `08`, `10` |
| Index trigrammes GIN, `similarity`, opérateur `%` | `07`, `11`, `12` |
| JSONB : `jsonb_each_text`, `jsonb_object_agg`, pivot des lignes brutes | `11_fn_pipeline.sql` |
| Fonctions SQL et PL/pgSQL, procédures, SQL dynamique sécurisé (`format %I`) | `09`, `11`, `12` |
| Transactions : point de sauvegarde par ligne (`BEGIN ... EXCEPTION`) | `staging.load_batch` |
| Historisation SCD type 2 (salaire, affectation) | `staging.load_batch`, `analytics.dim_employee` |
| Fonctions de fenêtrage : `row_number`, `lag`/`lead`, moyennes glissantes, z-score | `11`, `12`, `14` |
| CTE qui modifient des données (`WITH ins AS (INSERT ... RETURNING)`) | `quality.run_checks` |
| `GROUPING SETS`, `ROLLUP`, `percentile_cont`, `FILTER` | `14_analytics.sql` |
| Vues matérialisées + `REFRESH CONCURRENTLY` | `14_analytics.sql` |
| Trigger d'audit générique `SECURITY DEFINER`, table partitionnée | `13_audit.sql` |
| Row-Level Security, rôles, vues `security_barrier` | `15_security.sql` |

## Indicateurs disponibles

Définir d'abord l'entreprise de la session :

```sql
SET app.tenant_id = '11111111-1111-1111-1111-111111111111';  -- Atlas Industrie
SELECT * FROM analytics.v_kpi_mensuel;             -- effectif, entrées, sorties, turnover 12 mois
SELECT * FROM analytics.v_absenteisme_mensuel;     -- taux d'absentéisme par catégorie
SELECT * FROM analytics.v_remuneration_par_poste;  -- quartiles, écart femmes / hommes
SELECT * FROM analytics.v_recrutement_par_source;  -- conversion et délai par canal
SELECT * FROM analytics.v_qualite_donnees;         -- anomalies ouvertes / corrigées
```

## Fichiers

| Fichier | Rôle |
|---|---|
| `00_reset.sql` | supprime les schémas (développement) |
| `01_setup.sql` | extensions et schémas |
| `02` à `06` | tables `core` |
| `07_ref_mapping.sql` | dictionnaire du mapping |
| `08_staging.sql` | tables d'import |
| `09_fn_transformations.sql` | lecture des dates, nombres, noms complets |
| `10_quality.sql` | tables qualité |
| `11_fn_pipeline.sql` | profil, mapping, validation, chargement |
| `12_fn_quality.sql` | contrôles qualité et application des corrections |
| `13_audit.sql` | journal des modifications |
| `14_analytics.sql` | modèle en étoile et indicateurs |
| `15_security.sql` | rôles et RLS |
| `20` à `22` | données de référence et de démonstration |
| `30_demo_pipeline.sql` | démonstration complète |
| `run_all.sql` | construit tout dans l'ordre |

## Suite prévue

- Script Python (pandas) qui lit un vrai CSV / Excel et remplit `staging.raw_row`.
- Tests automatisés avec pgTAP.
- Mesures `EXPLAIN ANALYZE` avant / après sur un gros volume.
- `docker-compose` et tableau de bord (Metabase ou Streamlit) branché sur `analytics`.

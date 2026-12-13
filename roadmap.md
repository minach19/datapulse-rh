# DataPulse RH : ce qui est fait

État au 13/12/2026. Tous les scripts sont dans `sql/` et ont été testés sur PostgreSQL 17 :
`run_all.sql` construit toute la base en 6 secondes environ, puis `30_demo_pipeline.sql`
déroule la démonstration complète sans erreur.

Ce qui reste à faire est listé dans [do-noot.md](do-noot.md).

---

## 1. Cadrage du projet

- [x] Positionnement choisi : **data engineer + data analyst**, en 4 semaines.
- [x] Périmètre réduit : PostgreSQL d'abord, pas de React, ML en option.
- [x] Défi central identifié : **chaque RH nomme ses colonnes différemment**.
- [x] Modèle complet défini : 6 schémas, 31 tables (voir le README).

## 2. Mise en place (`00_reset.sql`, `01_setup.sql`)

- [x] Extensions `unaccent`, `pg_trgm` et `btree_gist`.
- [x] 6 schémas : `core`, `ref`, `staging`, `quality`, `audit`, `analytics`.
- [x] Script de remise à zéro pour le développement.

## 3. Schéma `core` : les données RH (`02` à `06`)

- [x] `tenant` (UUID, SIREN vérifié) et `app_user` (4 rôles, email unique sans tenir compte des majuscules).
- [x] `department` avec hiérarchie, et un trigger qui interdit les cycles (CTE récursive).
- [x] `job` avec une fourchette de salaire.
- [x] `employee` : l'identité seulement, sans date d'embauche (elle se déduit des contrats).
- [x] `contract`, `assignment`, `compensation` historisés avec `daterange`.
- [x] Contraintes `EXCLUDE` : pas de contrats, d'affectations ni de salaires qui se chevauchent.
- [x] Triggers de cohérence :
  - un salaire doit être inclus dans son contrat ;
  - une affectation ou une absence doit être couverte par les contrats (`range_agg`, multirange).
- [x] `absence` et le référentiel `ref.absence_type`.
- [x] Recrutement : `requisition`, `candidate`, `application`.
- [x] Clés étrangères composites `(tenant_id, id)` partout : impossible de mélanger deux entreprises.
- [x] Contraintes nommées, `CHECK` métier (une offre est ouverte si et seulement si elle n'a pas de date de clôture, seul un CDI peut ne pas avoir de date de fin, etc.).

## 4. Le mapping des colonnes (`07`, `08`, `09`, `11`)

- [x] `ref.normalize_header()` : `' Date Entrée '` devient `date_entree` (fonction IMMUTABLE).
- [x] `ref.canonical_field` : 15 champs officiels.
- [x] `ref.field_synonym` : environ 150 synonymes en français et en anglais, index trigramme.
- [x] `ref.value_mapping` : traduction des valeurs (`Homme` → `M`, `Permanent` → `CDI`…), globale ou propre à une entreprise.
- [x] Tables d'import : `import_batch` (hash du fichier pour refuser les doublons), `raw_row` (jsonb), `source_column`, `mapping_template`, `mapping_suggestion`.
- [x] Traçabilité : chaque ligne de `core` garde le lot d'import dont elle vient (`source_batch_id`).
- [x] Fonctions de lecture tolérantes : dates de tous formats (y compris les dates Excel), nombres français et anglais, découpage d'un nom complet.
- [x] `staging.profile_batch()` : profil des colonnes, type détecté si au moins 80 % des valeurs le respectent.
- [x] `staging.suggest_mapping()` : cascade template → exact → approximatif → contenu, avec bonus ou malus selon le type.
- [x] `staging.validate_mapping()` : validation automatique au-dessus de 0.90, corrections humaines, **apprentissage de nouveaux synonymes**, mémorisation du format.
- [x] `staging.load_batch()` :
  - chargement ligne par ligne, une ligne en erreur est annulée sans bloquer les autres ;
  - mise à jour des employés existants (upsert) ;
  - historique SCD type 2 quand le salaire ou l'affectation change ;
  - création automatique des départements et postes inconnus.

## 5. Qualité des données (`10`, `12`)

- [x] Tables `dq_rule`, `dq_issue` (sans doublon d'anomalie ouverte) et `dq_suggestion`.
- [x] 4 règles à l'import : champ manquant, dates inversées, format invalide, rejet par une contrainte.
- [x] 8 règles de contrôle dans `quality.run_checks()` :
  - doublons probables (`pg_trgm`) ;
  - âge incohérent ;
  - employé actif sans affectation ;
  - contrat terminé sans motif, avec une correction proposée ;
  - affectation en dehors des contrats ;
  - salaire hors de la fourchette du poste ;
  - salaire atypique (z-score calculé avec des fonctions de fenêtrage) ;
  - absence de plus de 90 jours.
- [x] `quality.apply_suggestion()` : validation humaine, puis correction appliquée en SQL dynamique sécurisé.

## 6. Audit (`13`)

- [x] `audit.change_log` partitionnée par mois, partitions créées automatiquement.
- [x] Un seul trigger générique `SECURITY DEFINER` sur les 7 tables historisées.
- [x] Liste des colonnes modifiées, et utilisateur applicatif enregistré (`app.user_id`).

## 7. Analyse (`14`)

- [x] `dim_date` (2015-2030), `dim_department` (hiérarchie aplatie), `dim_job`, `dim_employee` (SCD2).
- [x] Faits : `fact_headcount_monthly`, `fact_movement` (entrées, sorties, mobilités ; un renouvellement n'est pas compté comme une sortie), `fact_absence`.
- [x] Vues matérialisées et `analytics.refresh_all()` avec `REFRESH CONCURRENTLY`.
- [x] Indicateurs :
  - `v_kpi_mensuel` : effectif, ETP, entrées, sorties, turnover mensuel et sur 12 mois glissants ;
  - `v_absenteisme_mensuel` : par catégorie et au total (`GROUPING SETS`) ;
  - `v_remuneration_par_poste` : quartiles et écart femmes / hommes ;
  - `v_recrutement_par_source` : conversion et délai, avec un total (`ROLLUP`) ;
  - `v_qualite_donnees`.

## 8. Sécurité (`15`)

- [x] Rôles `dp_rh`, `dp_analyste`, `dp_lecture` et leurs droits.
- [x] RLS sur toutes les tables qui ont un `tenant_id`, plus les tables filles via leur table parente.
- [x] Les règles globales de `value_mapping` sont visibles par tous ; on n'écrit que celles de son entreprise.
- [x] Vues d'indicateurs filtrées sur l'entreprise de la session (les vues matérialisées ne supportent pas la RLS).
- [x] Vérifié : un analyste d'Atlas voit 458 employés, un analyste de Boréal 157, une session sans entreprise 0 ; aucun ne peut modifier les données.

## 9. Données de démonstration (`20`, `21`, `22`)

- [x] Référentiels : champs, synonymes, traductions de valeurs, types d'absence, règles de qualité.
- [x] 3 entreprises fictives, environ 600 employés depuis 2019, plus de 9 000 absences, 515 candidatures (générées en SQL, reproductibles).
- [x] Anomalies injectées volontairement : doublons, âge de 12 ans, salaires × 2,6, CDD terminés sans motif.
- [x] 3 fichiers d'import aux formats différents (français, abrégé, anglais), avec des erreurs volontaires.

## 10. Démonstration et documentation

- [x] `30_demo_pipeline.sql` : profil, mapping, validation (refus puis corrections), chargement, réimport reconnu par son format, refus d'un fichier déjà importé, historique, contrôles, correction et audit, indicateurs, RLS.
- [x] `README.md` : architecture, défi du mapping, tableau des notions SQL démontrées, mode d'emploi.

## 11. Projet présentable (priorité 1)

- [x] Base revérifiée après le retrait des commentaires : un `.` oublié en ligne 1 de `08_staging.sql` a été retiré, tout passe.
- [x] Diagrammes du modèle en Mermaid (affichés par GitHub) : [docs/modele.md](docs/modele.md), 4 diagrammes.
- [x] `docker-compose.yml` : PostgreSQL 17 qui construit la base au premier démarrage (port 5433), testé avec la démo complète.
- [x] `.gitignore`, `.gitattributes` (fins de ligne LF), `.env.example`.
- [x] README : section Docker et lien vers le modèle.

## Défauts corrigés pendant les tests

- Une colonne de dates avec une seule valeur sale était classée « texte » → type retenu à partir de 80 % de valeurs conformes.
- Une correspondance approximative pouvait battre une correspondance exacte → score approximatif plafonné à 0.90.
- La génération favorisait les postes de haut niveau → pondération inversée.
- Arrondi manquant sur les médianes de salaire.

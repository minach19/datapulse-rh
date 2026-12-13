# DataPulse RH : ce qui reste à faire

Ce qui est déjà fait est dans [roadmap.md](roadmap.md).
Les priorités supposent qu'il reste environ 3 semaines sur les 4 prévues.

---

## Priorité 1 : rendre le projet présentable

- [ ] **Dépôt GitHub** : `git init`, premier commit, création du dépôt et push (le `.gitignore` est prêt).
- [ ] **Courte vidéo ou GIF** de la démonstration.
- [ ] *(optionnel)* Version image du diagramme (dbdiagram.io ou DBeaver) en plus des diagrammes Mermaid.

## Priorité 2 : la partie data engineer

- [ ] **Script Python d'import (pandas)** :
  - lire un CSV (détecter le séparateur `;` ou `,` et l'encodage) ou un fichier Excel (un ou plusieurs onglets) ;
  - calculer le hash SHA-256 du fichier ;
  - créer le lot dans `staging.import_batch` avec la liste des en-têtes dans l'ordre ;
  - insérer chaque ligne en jsonb dans `staging.raw_row` ;
  - enchaîner profil → mapping → validation → chargement.
- [ ] **Vrais fichiers CSV / Excel d'exemple** dans un dossier `data/`, au lieu du JSON écrit dans `22_seed_demo_imports.sql`.
- [ ] **Générateur de données en Python** (Faker) pour produire de gros volumes.
- [ ] **Import des absences** : aujourd'hui `load_batch` ne gère qu'un type de fichier (une ligne par employé). Il faut un type de lot (`employes` / `absences`) et un chargeur dédié.
- [ ] **Petite API** (FastAPI) : importer un fichier, lister les propositions de mapping, valider, voir les anomalies.

## Priorité 3 : optimisation et tests

- [ ] **Gros volume** : 100 000 employés et plusieurs millions d'absences.
- [ ] **`EXPLAIN ANALYZE` avant / après** sur 4 ou 5 requêtes clés (effectif mensuel, doublons, turnover), résultats notés dans le README.
- [ ] **Partitionner `core.absence` par année.** À étudier : la contrainte `EXCLUDE` doit contenir la clé de partition.
- [ ] **Tests pgTAP** : contraintes, triggers, mapping, chargement, RLS.
- [ ] **Intégration continue** (GitHub Actions) qui lance `run_all.sql` et les tests à chaque commit.

## Priorité 4 : la partie data analyst

- [ ] **Tableau de bord** (Metabase ou Streamlit) branché sur les vues `analytics.v_*`.
- [ ] **Indicateurs supplémentaires** :
  - pyramide des âges ;
  - ancienneté moyenne ;
  - turnover par département et par manager ;
  - taux de départ pendant la première année (cohortes d'embauche) ;
  - masse salariale mensuelle ;
  - délai de recrutement par poste.
- [ ] **Remplir `manager_id`** dans les données de démonstration (aujourd'hui vide).
- [ ] **Document d'analyse** : 3 ou 4 constats tirés des données, comme pour une direction RH.

## Limites connues du code actuel

- [ ] **Les synonymes appris sont communs à toutes les entreprises.** Un choix fait par une entreprise s'applique aux autres. Ajouter une colonne `tenant_id` à `ref.field_synonym`, comme pour `value_mapping`.
- [ ] **Recadrage simplifié dans `load_batch`.** Quand un contrat se termine, l'affectation ouverte est coupée à la fin de ce contrat, même si un contrat suivant existe.
- [ ] **Ancienneté** calculée depuis le début du contrat en cours : elle repart à zéro lors d'un passage CDD → CDI.
- [ ] **Les anomalies ne se ferment pas toutes seules** quand la donnée est corrigée hors de `apply_suggestion` : ajouter une étape qui repasse les anomalies ouvertes à `corrige`.
- [ ] **Dépendance à `current_date`** dans les vues matérialisées et les contrôles : les résultats changent selon le jour où l'on rafraîchit.
- [ ] **Postes créés à l'import sans famille ni fourchette de salaire** : ils échappent aux contrôles de salaire.
- [ ] **Le rafraîchissement des vues matérialisées** n'est possible que pour leur propriétaire : prévoir une tâche planifiée (`pg_cron`) ou un appel depuis l'API.

## Bonus si le temps le permet

- [ ] **Machine learning** (scikit-learn) : risque de départ par employé, ou Isolation Forest pour les anomalies de salaire.
- [ ] **Anonymisation (RGPD)** : vue ou export avec des données pseudonymisées.
- [ ] **Front React / TypeScript** (abandonné pour l'instant).

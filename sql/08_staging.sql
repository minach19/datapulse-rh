CREATE TABLE staging.import_batch (
    batch_id       bigint      GENERATED ALWAYS AS IDENTITY,
    tenant_id      uuid        NOT NULL,
    nom_fichier    text        NOT NULL,
    hash_fichier   text        NOT NULL,
    entetes        text[],
    signature      text,
    statut         text        NOT NULL DEFAULT 'recu',
    nb_lignes      integer,
    nb_chargees    integer,
    nb_rejetees    integer,
    importe_par    bigint,
    importe_le     timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT import_batch_pk         PRIMARY KEY (batch_id),
    CONSTRAINT import_batch_tenant_fk  FOREIGN KEY (tenant_id) REFERENCES core.tenant (tenant_id),
    CONSTRAINT import_batch_tenant_uk  UNIQUE (tenant_id, batch_id),
    CONSTRAINT import_batch_hash_uk    UNIQUE (tenant_id, hash_fichier),
    CONSTRAINT import_batch_user_fk    FOREIGN KEY (tenant_id, importe_par)
                                       REFERENCES core.app_user (tenant_id, user_id) ON DELETE SET NULL (importe_par),
    CONSTRAINT import_batch_hash_chk   CHECK (hash_fichier ~ '^[0-9a-f]{64}$'),
    CONSTRAINT import_batch_statut_chk CHECK (statut IN ('recu', 'profile', 'mappe', 'charge', 'echec'))
);

COMMENT ON TABLE staging.import_batch IS 'Un fichier importé et son état dans le pipeline';



CREATE TABLE staging.raw_row (
    batch_id  bigint  NOT NULL,
    num_ligne integer NOT NULL,
    payload   jsonb   NOT NULL,

    CONSTRAINT raw_row_pk          PRIMARY KEY (batch_id, num_ligne),
    CONSTRAINT raw_row_batch_fk    FOREIGN KEY (batch_id) REFERENCES staging.import_batch (batch_id) ON DELETE CASCADE,
    CONSTRAINT raw_row_payload_chk CHECK (jsonb_typeof(payload) = 'object')
);

COMMENT ON TABLE staging.raw_row IS 'Ligne brute d''un fichier importé (payload jsonb)';



CREATE TABLE staging.source_column (
    batch_id      bigint  NOT NULL,
    nom_brut      text    NOT NULL,
    position      integer,
    nom_normalise text    NOT NULL,
    nb_valeurs    integer NOT NULL,
    nb_vides      integer NOT NULL,
    nb_distincts  integer NOT NULL,
    exemples      jsonb,
    type_detecte  text    NOT NULL,

    CONSTRAINT source_column_pk       PRIMARY KEY (batch_id, nom_brut),
    CONSTRAINT source_column_batch_fk FOREIGN KEY (batch_id) REFERENCES staging.import_batch (batch_id) ON DELETE CASCADE,
    CONSTRAINT source_column_type_chk CHECK (type_detecte IN ('vide', 'email', 'date', 'numeric', 'text'))
);

COMMENT ON TABLE staging.source_column IS 'Profil d''une colonne de fichier : nom normalisé, type détecté, exemples';



CREATE TABLE staging.mapping_template (
    template_id     bigint      GENERATED ALWAYS AS IDENTITY,
    tenant_id       uuid        NOT NULL,
    signature       text        NOT NULL,
    mapping         jsonb       NOT NULL,
    nb_utilisations integer     NOT NULL DEFAULT 1,
    cree_le         timestamptz NOT NULL DEFAULT now(),
    maj_le          timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT mapping_template_pk        PRIMARY KEY (template_id),
    CONSTRAINT mapping_template_tenant_fk FOREIGN KEY (tenant_id) REFERENCES core.tenant (tenant_id) ON DELETE CASCADE,
    CONSTRAINT mapping_template_uk        UNIQUE (tenant_id, signature)
);

COMMENT ON TABLE staging.mapping_template IS 'Mapping validé d''un format de fichier, réutilisé automatiquement';


CREATE TABLE staging.mapping_suggestion (
    suggestion_id bigint       GENERATED ALWAYS AS IDENTITY,
    batch_id      bigint       NOT NULL,
    nom_brut      text         NOT NULL,
    field_code    text,
    score         numeric(4,3) NOT NULL,
    methode       text         NOT NULL,
    statut        text         NOT NULL DEFAULT 'propose',

    CONSTRAINT mapping_suggestion_pk         PRIMARY KEY (suggestion_id),
    CONSTRAINT mapping_suggestion_col_fk     FOREIGN KEY (batch_id, nom_brut)
                                             REFERENCES staging.source_column (batch_id, nom_brut) ON DELETE CASCADE,
    CONSTRAINT mapping_suggestion_field_fk   FOREIGN KEY (field_code) REFERENCES ref.canonical_field (field_code),
    CONSTRAINT mapping_suggestion_uk         UNIQUE (batch_id, nom_brut),
    CONSTRAINT mapping_suggestion_score_chk  CHECK (score BETWEEN 0 AND 1),
    CONSTRAINT mapping_suggestion_meth_chk   CHECK (methode IN ('template', 'exact', 'fuzzy', 'profil', 'manuel', 'aucune')),
    CONSTRAINT mapping_suggestion_statut_chk CHECK (statut IN ('propose', 'conflit', 'valide', 'rejete'))
);

CREATE UNIQUE INDEX mapping_suggestion_champ_valide_uix
    ON staging.mapping_suggestion (batch_id, field_code)
    WHERE statut = 'valide' AND field_code IS NOT NULL;

COMMENT ON TABLE staging.mapping_suggestion IS 'Correspondance proposée puis validée entre colonne source et champ canonique';


ALTER TABLE core.employee ADD CONSTRAINT employee_batch_fk
    FOREIGN KEY (tenant_id, source_batch_id) REFERENCES staging.import_batch (tenant_id, batch_id)
    ON DELETE SET NULL (source_batch_id);

ALTER TABLE core.contract ADD CONSTRAINT contract_batch_fk
    FOREIGN KEY (tenant_id, source_batch_id) REFERENCES staging.import_batch (tenant_id, batch_id)
    ON DELETE SET NULL (source_batch_id);

ALTER TABLE core.assignment ADD CONSTRAINT assignment_batch_fk
    FOREIGN KEY (tenant_id, source_batch_id) REFERENCES staging.import_batch (tenant_id, batch_id)
    ON DELETE SET NULL (source_batch_id);

ALTER TABLE core.compensation ADD CONSTRAINT compensation_batch_fk
    FOREIGN KEY (tenant_id, source_batch_id) REFERENCES staging.import_batch (tenant_id, batch_id)
    ON DELETE SET NULL (source_batch_id);

ALTER TABLE core.absence ADD CONSTRAINT absence_batch_fk
    FOREIGN KEY (tenant_id, source_batch_id) REFERENCES staging.import_batch (tenant_id, batch_id)
    ON DELETE SET NULL (source_batch_id);

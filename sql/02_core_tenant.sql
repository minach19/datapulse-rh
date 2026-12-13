CREATE TABLE core.tenant (
    tenant_id  uuid        NOT NULL DEFAULT gen_random_uuid(),
    nom        text        NOT NULL,
    siren      char(9),
    secteur    text,
    actif      boolean     NOT NULL DEFAULT true,
    cree_le    timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT tenant_pk               PRIMARY KEY (tenant_id),
    CONSTRAINT tenant_siren_uk         UNIQUE (siren),
    CONSTRAINT tenant_nom_non_vide_chk CHECK (btrim(nom) <> ''),
    CONSTRAINT tenant_siren_format_chk CHECK (siren ~ '^[0-9]{9}$')
);

COMMENT ON TABLE core.tenant IS 'Entreprise cliente de la plateforme (multi-tenant)';



CREATE TABLE core.app_user (
    user_id     bigint      GENERATED ALWAYS AS IDENTITY,
    tenant_id   uuid        NOT NULL,
    email       text        NOT NULL,
    nom_complet text        NOT NULL,
    role        text        NOT NULL,
    actif       boolean     NOT NULL DEFAULT true,
    cree_le     timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT app_user_pk         PRIMARY KEY (user_id),
    CONSTRAINT app_user_tenant_fk  FOREIGN KEY (tenant_id) REFERENCES core.tenant (tenant_id),
    CONSTRAINT app_user_tenant_uk  UNIQUE (tenant_id, user_id),
    CONSTRAINT app_user_role_chk   CHECK (role IN ('admin', 'rh', 'analyste', 'lecture')),
    CONSTRAINT app_user_email_chk  CHECK (email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$')
);

CREATE UNIQUE INDEX app_user_email_uix ON core.app_user (lower(email));

COMMENT ON TABLE core.app_user IS 'Utilisateur de la plateforme, avec son rôle';

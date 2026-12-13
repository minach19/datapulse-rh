
CREATE OR REPLACE FUNCTION ref.normalize_header(p_texte text)
RETURNS text
LANGUAGE sql
IMMUTABLE STRICT PARALLEL SAFE
RETURN btrim(
           regexp_replace(
               lower(public.unaccent('public.unaccent'::regdictionary, btrim(p_texte))),
               '[^a-z0-9]+', '_', 'g'),
           '_');



CREATE TABLE ref.canonical_field (
    field_code   text    NOT NULL,
    entite       text    GENERATED ALWAYS AS (split_part(field_code, '.', 1)) STORED,
    type_donnee  text    NOT NULL,
    obligatoire  boolean NOT NULL DEFAULT false,
    description  text,

    CONSTRAINT canonical_field_pk       PRIMARY KEY (field_code),
    CONSTRAINT canonical_field_code_chk CHECK (field_code ~ '^[a-z_]+\.[a-z_]+$'),
    CONSTRAINT canonical_field_type_chk CHECK (type_donnee IN ('text', 'code', 'date', 'numeric', 'email'))
);

COMMENT ON TABLE ref.canonical_field IS 'Champs officiels de la plateforme, cibles du mapping';


CREATE TABLE ref.field_synonym (
    synonym_id         bigint      GENERATED ALWAYS AS IDENTITY,
    field_code         text        NOT NULL,
    synonyme_normalise text        NOT NULL,
    origine            text        NOT NULL DEFAULT 'initial',
    cree_le            timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT field_synonym_pk          PRIMARY KEY (synonym_id),
    CONSTRAINT field_synonym_field_fk    FOREIGN KEY (field_code) REFERENCES ref.canonical_field (field_code)
                                         ON UPDATE CASCADE ON DELETE CASCADE,
    CONSTRAINT field_synonym_uk          UNIQUE (synonyme_normalise),
    CONSTRAINT field_synonym_origine_chk CHECK (origine IN ('initial', 'appris')),
    CONSTRAINT field_synonym_normalise_chk CHECK (synonyme_normalise = ref.normalize_header(synonyme_normalise))
);

CREATE INDEX field_synonym_trgm_ix ON ref.field_synonym USING gin (synonyme_normalise gin_trgm_ops);

COMMENT ON TABLE ref.field_synonym IS 'Noms de colonnes connus ; origine = appris quand validé par un humain';



CREATE TABLE ref.value_mapping (
    value_mapping_id        bigint GENERATED ALWAYS AS IDENTITY,
    tenant_id               uuid,
    field_code              text   NOT NULL,
    valeur_brute_normalisee text   NOT NULL,
    valeur_canonique        text   NOT NULL,

    CONSTRAINT value_mapping_pk        PRIMARY KEY (value_mapping_id),
    CONSTRAINT value_mapping_tenant_fk FOREIGN KEY (tenant_id) REFERENCES core.tenant (tenant_id) ON DELETE CASCADE,
    CONSTRAINT value_mapping_field_fk  FOREIGN KEY (field_code) REFERENCES ref.canonical_field (field_code)
                                       ON UPDATE CASCADE ON DELETE CASCADE,
    CONSTRAINT value_mapping_uk        UNIQUE NULLS NOT DISTINCT (tenant_id, field_code, valeur_brute_normalisee),
    CONSTRAINT value_mapping_norm_chk  CHECK (valeur_brute_normalisee = ref.normalize_header(valeur_brute_normalisee))
);

CREATE INDEX value_mapping_valeur_ix ON ref.value_mapping (valeur_brute_normalisee);

COMMENT ON TABLE ref.value_mapping IS 'Traduction des valeurs brutes vers les valeurs canoniques';



CREATE OR REPLACE FUNCTION ref.map_value(p_tenant_id uuid, p_field_code text, p_valeur text)
RETURNS text
LANGUAGE sql
STABLE
RETURN coalesce(
    (SELECT vm.valeur_canonique
       FROM ref.value_mapping vm
      WHERE vm.field_code = p_field_code
        AND vm.valeur_brute_normalisee = ref.normalize_header(p_valeur)
        AND (vm.tenant_id = p_tenant_id OR vm.tenant_id IS NULL)
      ORDER BY vm.tenant_id NULLS LAST
      LIMIT 1),
    nullif(btrim(p_valeur), ''));

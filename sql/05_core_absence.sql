
CREATE TABLE ref.absence_type (
    code      text    NOT NULL,
    libelle   text    NOT NULL,
    categorie text    NOT NULL,
    est_payee boolean NOT NULL DEFAULT true,

    CONSTRAINT absence_type_pk        PRIMARY KEY (code),
    CONSTRAINT absence_type_code_chk  CHECK (code ~ '^[A-Z_]+$'),
    CONSTRAINT absence_type_cat_chk   CHECK (categorie IN ('conges', 'maladie', 'familial', 'formation', 'autre'))
);

COMMENT ON TABLE ref.absence_type IS 'Types d''absence, communs à toutes les entreprises';


CREATE TABLE core.absence (
    absence_id      bigint       GENERATED ALWAYS AS IDENTITY,
    tenant_id       uuid         NOT NULL,
    employee_id     bigint       NOT NULL,
    absence_type    text         NOT NULL,
    periode         daterange    NOT NULL,
    nb_jours        numeric(5,1) NOT NULL,
    source_batch_id bigint,
    cree_le         timestamptz  NOT NULL DEFAULT now(),

    CONSTRAINT absence_pk           PRIMARY KEY (absence_id),
    CONSTRAINT absence_tenant_uk    UNIQUE (tenant_id, absence_id),
    CONSTRAINT absence_employee_fk  FOREIGN KEY (tenant_id, employee_id)
                                    REFERENCES core.employee (tenant_id, employee_id) ON DELETE CASCADE,
    CONSTRAINT absence_type_fk      FOREIGN KEY (absence_type) REFERENCES ref.absence_type (code),
    CONSTRAINT absence_periode_chk  CHECK (NOT isempty(periode) AND NOT lower_inf(periode) AND NOT upper_inf(periode)),
    CONSTRAINT absence_nb_jours_chk CHECK (nb_jours > 0 AND nb_jours <= upper(periode) - lower(periode)),
    CONSTRAINT absence_sans_chevauchement_excl
        EXCLUDE USING gist (tenant_id WITH =, employee_id WITH =, periode WITH &&)
);

CREATE INDEX absence_type_ix ON core.absence (tenant_id, absence_type);

CREATE TRIGGER absence_couverture_trg
    BEFORE INSERT OR UPDATE OF periode, employee_id ON core.absence
    FOR EACH ROW EXECUTE FUNCTION core.check_periode_couverte_par_contrat();

COMMENT ON TABLE core.absence IS 'Absence d''un employé sur une période';


CREATE OR REPLACE FUNCTION core.set_modifie_le()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    NEW.modifie_le := now();
    RETURN NEW;
END;
$$;

CREATE TABLE core.employee (
    employee_id     bigint      GENERATED ALWAYS AS IDENTITY,
    tenant_id       uuid        NOT NULL,
    matricule       text        NOT NULL,
    nom             text        NOT NULL,
    prenom          text        NOT NULL,
    date_naissance  date,
    genre           char(1),
    email           text,
    source_batch_id bigint,     -- lot d'import d'origine (FK ajoutée dans 08_staging.sql)
    cree_le         timestamptz NOT NULL DEFAULT now(),
    modifie_le      timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT employee_pk            PRIMARY KEY (employee_id),
    CONSTRAINT employee_tenant_fk     FOREIGN KEY (tenant_id) REFERENCES core.tenant (tenant_id),
    CONSTRAINT employee_tenant_uk     UNIQUE (tenant_id, employee_id),
    CONSTRAINT employee_matricule_uk  UNIQUE (tenant_id, matricule),
    CONSTRAINT employee_nom_chk       CHECK (btrim(nom) <> '' AND btrim(prenom) <> ''),
    CONSTRAINT employee_genre_chk     CHECK (genre IN ('F', 'M', 'X')),
    CONSTRAINT employee_naissance_chk CHECK (date_naissance > DATE '1900-01-01'),
    CONSTRAINT employee_email_chk     CHECK (email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$')
);

CREATE INDEX employee_nom_trgm_ix
    ON core.employee USING gin ((lower(nom || ' ' || prenom)) gin_trgm_ops);

CREATE TRIGGER employee_modifie_le_trg
    BEFORE UPDATE ON core.employee
    FOR EACH ROW EXECUTE FUNCTION core.set_modifie_le();

COMMENT ON TABLE core.employee IS 'Identité stable de l''employé (sans données historisées)';


CREATE TABLE core.contract (
    contract_id     bigint       GENERATED ALWAYS AS IDENTITY,
    tenant_id       uuid         NOT NULL,
    employee_id     bigint       NOT NULL,
    type_contrat    text         NOT NULL,
    periode         daterange    NOT NULL,
    taux_activite   numeric(4,3) NOT NULL DEFAULT 1,
    motif_fin       text,
    source_batch_id bigint,
    cree_le         timestamptz  NOT NULL DEFAULT now(),

    CONSTRAINT contract_pk           PRIMARY KEY (contract_id),
    CONSTRAINT contract_tenant_uk    UNIQUE (tenant_id, contract_id),
    CONSTRAINT contract_employee_fk  FOREIGN KEY (tenant_id, employee_id)
                                     REFERENCES core.employee (tenant_id, employee_id) ON DELETE CASCADE,
    CONSTRAINT contract_type_chk     CHECK (type_contrat IN ('CDI', 'CDD', 'stage', 'alternance', 'interim')),
    CONSTRAINT contract_periode_chk  CHECK (NOT isempty(periode) AND NOT lower_inf(periode)),
    CONSTRAINT contract_taux_chk     CHECK (taux_activite > 0 AND taux_activite <= 1),
    CONSTRAINT contract_motif_chk    CHECK (motif_fin IN ('demission', 'licenciement', 'fin_cdd',
                                            'fin_periode_essai', 'rupture_conventionnelle',
                                            'retraite', 'deces', 'autre')),
    CONSTRAINT contract_motif_si_fin_chk CHECK (motif_fin IS NULL OR NOT upper_inf(periode)),
    CONSTRAINT contract_fin_obligatoire_chk CHECK (type_contrat = 'CDI' OR NOT upper_inf(periode)),
    CONSTRAINT contract_sans_chevauchement_excl
        EXCLUDE USING gist (tenant_id WITH =, employee_id WITH =, periode WITH &&)
);

CREATE INDEX contract_periode_gix ON core.contract USING gist (periode);

COMMENT ON TABLE core.contract IS 'Contrat de travail ; periode = [debut, fin) ; fin vide = en cours';


CREATE OR REPLACE FUNCTION core.check_periode_couverte_par_contrat()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
    v_couverture datemultirange;
BEGIN
    SELECT range_agg(c.periode)
      INTO v_couverture
      FROM core.contract c
     WHERE c.tenant_id = NEW.tenant_id
       AND c.employee_id = NEW.employee_id;

    IF v_couverture IS NULL OR NOT v_couverture @> NEW.periode THEN
        RAISE EXCEPTION '% : la période % de l''employé % n''est pas couverte par un contrat',
                        TG_TABLE_NAME, NEW.periode, NEW.employee_id
              USING ERRCODE = 'check_violation';
    END IF;

    RETURN NEW;
END;
$$;



CREATE TABLE core.assignment (
    assignment_id   bigint      GENERATED ALWAYS AS IDENTITY,
    tenant_id       uuid        NOT NULL,
    employee_id     bigint      NOT NULL,
    department_id   bigint      NOT NULL,
    job_id          bigint      NOT NULL,
    manager_id      bigint,
    periode         daterange   NOT NULL,
    source_batch_id bigint,
    cree_le         timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT assignment_pk            PRIMARY KEY (assignment_id),
    CONSTRAINT assignment_tenant_uk     UNIQUE (tenant_id, assignment_id),
    CONSTRAINT assignment_employee_fk   FOREIGN KEY (tenant_id, employee_id)
                                        REFERENCES core.employee (tenant_id, employee_id) ON DELETE CASCADE,
    CONSTRAINT assignment_department_fk FOREIGN KEY (tenant_id, department_id)
                                        REFERENCES core.department (tenant_id, department_id),
    CONSTRAINT assignment_job_fk        FOREIGN KEY (tenant_id, job_id)
                                        REFERENCES core.job (tenant_id, job_id),
    CONSTRAINT assignment_manager_fk    FOREIGN KEY (tenant_id, manager_id)
                                        REFERENCES core.employee (tenant_id, employee_id)
                                        ON DELETE SET NULL (manager_id),
    CONSTRAINT assignment_manager_chk   CHECK (manager_id <> employee_id),
    CONSTRAINT assignment_periode_chk   CHECK (NOT isempty(periode) AND NOT lower_inf(periode)),
    CONSTRAINT assignment_sans_chevauchement_excl
        EXCLUDE USING gist (tenant_id WITH =, employee_id WITH =, periode WITH &&)
);

CREATE INDEX assignment_department_ix ON core.assignment (tenant_id, department_id);
CREATE INDEX assignment_job_ix        ON core.assignment (tenant_id, job_id);
CREATE INDEX assignment_manager_ix    ON core.assignment (tenant_id, manager_id) WHERE manager_id IS NOT NULL;

CREATE TRIGGER assignment_couverture_trg
    BEFORE INSERT OR UPDATE OF periode, employee_id ON core.assignment
    FOR EACH ROW EXECUTE FUNCTION core.check_periode_couverte_par_contrat();

COMMENT ON TABLE core.assignment IS 'Affectation historisée : département, poste, manager';



CREATE TABLE core.compensation (
    compensation_id  bigint        GENERATED ALWAYS AS IDENTITY,
    tenant_id        uuid          NOT NULL,
    contract_id      bigint        NOT NULL,
    salaire_base     numeric(12,2) NOT NULL,
    devise           char(3)       NOT NULL DEFAULT 'EUR',
    periodicite      text          NOT NULL DEFAULT 'mensuel',
    periode          daterange     NOT NULL,
    motif_changement text,
    source_batch_id  bigint,
    cree_le          timestamptz   NOT NULL DEFAULT now(),

    CONSTRAINT compensation_pk           PRIMARY KEY (compensation_id),
    CONSTRAINT compensation_tenant_uk    UNIQUE (tenant_id, compensation_id),
    CONSTRAINT compensation_contract_fk  FOREIGN KEY (tenant_id, contract_id)
                                         REFERENCES core.contract (tenant_id, contract_id) ON DELETE CASCADE,
    CONSTRAINT compensation_salaire_chk  CHECK (salaire_base > 0),
    CONSTRAINT compensation_devise_chk   CHECK (devise ~ '^[A-Z]{3}$'),
    CONSTRAINT compensation_period_chk   CHECK (periodicite IN ('mensuel', 'annuel', 'horaire')),
    CONSTRAINT compensation_motif_chk    CHECK (motif_changement IN ('embauche', 'augmentation', 'promotion',
                                                'revision', 'correction', 'autre')),
    CONSTRAINT compensation_periode_chk  CHECK (NOT isempty(periode) AND NOT lower_inf(periode)),
    CONSTRAINT compensation_sans_chevauchement_excl
        EXCLUDE USING gist (tenant_id WITH =, contract_id WITH =, periode WITH &&)
);

CREATE OR REPLACE FUNCTION core.check_compensation_dans_contrat()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM core.contract c
        WHERE c.tenant_id = NEW.tenant_id
          AND c.contract_id = NEW.contract_id
          AND c.periode @> NEW.periode
    ) THEN
        RAISE EXCEPTION 'La période de rémunération % dépasse celle du contrat %',
                        NEW.periode, NEW.contract_id
              USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER compensation_dans_contrat_trg
    BEFORE INSERT OR UPDATE OF periode, contract_id ON core.compensation
    FOR EACH ROW EXECUTE FUNCTION core.check_compensation_dans_contrat();

COMMENT ON TABLE core.compensation IS 'Salaire historisé, rattaché à un contrat';

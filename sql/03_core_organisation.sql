CREATE TABLE core.department (
    department_id        bigint      GENERATED ALWAYS AS IDENTITY,
    tenant_id            uuid        NOT NULL,
    code                 text        NOT NULL,
    nom                  text        NOT NULL,
    parent_department_id bigint,
    cost_center          text,
    cree_le              timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT department_pk           PRIMARY KEY (department_id),
    CONSTRAINT department_tenant_fk    FOREIGN KEY (tenant_id) REFERENCES core.tenant (tenant_id),
    CONSTRAINT department_tenant_uk    UNIQUE (tenant_id, department_id),
    CONSTRAINT department_code_uk      UNIQUE (tenant_id, code),
    CONSTRAINT department_parent_fk    FOREIGN KEY (tenant_id, parent_department_id)
                                       REFERENCES core.department (tenant_id, department_id),
    CONSTRAINT department_pas_soi_chk  CHECK (parent_department_id <> department_id),
    CONSTRAINT department_nom_chk      CHECK (btrim(nom) <> '')
);

CREATE INDEX department_parent_ix ON core.department (tenant_id, parent_department_id);

COMMENT ON TABLE core.department IS 'Département ; hiérarchie via parent_department_id';

CREATE OR REPLACE FUNCTION core.department_check_cycle()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.parent_department_id IS NULL THEN
        RETURN NEW;
    END IF;

    IF EXISTS (
        WITH RECURSIVE ancetres AS (
            SELECT d.department_id, d.parent_department_id
            FROM core.department d
            WHERE d.department_id = NEW.parent_department_id
            UNION   
            SELECT d.department_id, d.parent_department_id
            FROM core.department d
            JOIN ancetres a ON d.department_id = a.parent_department_id
        )
        SELECT 1 FROM ancetres WHERE department_id = NEW.department_id
    ) THEN
        RAISE EXCEPTION 'Cycle détecté : le département % ne peut pas être sous-département de %',
                        NEW.department_id, NEW.parent_department_id
              USING ERRCODE = 'check_violation';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER department_check_cycle_trg
    BEFORE INSERT OR UPDATE OF parent_department_id ON core.department
    FOR EACH ROW EXECUTE FUNCTION core.department_check_cycle();


CREATE TABLE core.job (
    job_id      bigint        GENERATED ALWAYS AS IDENTITY,
    tenant_id   uuid          NOT NULL,
    code        text          NOT NULL,
    intitule    text          NOT NULL,
    famille     text,
    niveau      smallint,
    salaire_min numeric(12,2),
    salaire_max numeric(12,2),
    cree_le     timestamptz   NOT NULL DEFAULT now(),

    CONSTRAINT job_pk            PRIMARY KEY (job_id),
    CONSTRAINT job_tenant_fk     FOREIGN KEY (tenant_id) REFERENCES core.tenant (tenant_id),
    CONSTRAINT job_tenant_uk     UNIQUE (tenant_id, job_id),
    CONSTRAINT job_code_uk       UNIQUE (tenant_id, code),
    CONSTRAINT job_intitule_chk  CHECK (btrim(intitule) <> ''),
    CONSTRAINT job_niveau_chk    CHECK (niveau BETWEEN 1 AND 10),
    CONSTRAINT job_salaire_chk   CHECK (salaire_min > 0 AND salaire_min <= salaire_max)
);

COMMENT ON TABLE core.job IS 'Poste / métier avec fourchette de salaire mensuel brut';

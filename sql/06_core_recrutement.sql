
CREATE TABLE core.requisition (
    requisition_id bigint      GENERATED ALWAYS AS IDENTITY,
    tenant_id      uuid        NOT NULL,
    department_id  bigint      NOT NULL,
    job_id         bigint      NOT NULL,
    nb_postes      smallint    NOT NULL DEFAULT 1,
    ouverte_le     date        NOT NULL,
    cloturee_le    date,
    statut         text        NOT NULL DEFAULT 'ouverte',
    cree_le        timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT requisition_pk            PRIMARY KEY (requisition_id),
    CONSTRAINT requisition_tenant_uk     UNIQUE (tenant_id, requisition_id),
    CONSTRAINT requisition_department_fk FOREIGN KEY (tenant_id, department_id)
                                         REFERENCES core.department (tenant_id, department_id),
    CONSTRAINT requisition_job_fk        FOREIGN KEY (tenant_id, job_id)
                                         REFERENCES core.job (tenant_id, job_id),
    CONSTRAINT requisition_statut_chk    CHECK (statut IN ('ouverte', 'pourvue', 'annulee')),
    CONSTRAINT requisition_nb_postes_chk CHECK (nb_postes > 0),
    CONSTRAINT requisition_dates_chk     CHECK (cloturee_le >= ouverte_le),
    -- une offre est ouverte si et seulement si elle n'a pas de date de clôture
    CONSTRAINT requisition_cloture_chk   CHECK ((statut = 'ouverte') = (cloturee_le IS NULL))
);

COMMENT ON TABLE core.requisition IS 'Poste ouvert au recrutement';


CREATE TABLE core.candidate (
    candidate_id bigint      GENERATED ALWAYS AS IDENTITY,
    tenant_id    uuid        NOT NULL,
    nom          text        NOT NULL,
    prenom       text        NOT NULL,
    email        text,
    source       text        NOT NULL,
    cree_le      timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT candidate_pk         PRIMARY KEY (candidate_id),
    CONSTRAINT candidate_tenant_fk  FOREIGN KEY (tenant_id) REFERENCES core.tenant (tenant_id),
    CONSTRAINT candidate_tenant_uk  UNIQUE (tenant_id, candidate_id),
    CONSTRAINT candidate_source_chk CHECK (source IN ('linkedin', 'jobboard', 'cooptation',
                                                      'site_carriere', 'cabinet', 'autre')),
    CONSTRAINT candidate_email_chk  CHECK (email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$')
);

CREATE UNIQUE INDEX candidate_email_uix ON core.candidate (tenant_id, lower(email)) WHERE email IS NOT NULL;

COMMENT ON TABLE core.candidate IS 'Candidat à un ou plusieurs postes';


CREATE TABLE core.application (
    application_id    bigint      GENERATED ALWAYS AS IDENTITY,
    tenant_id         uuid        NOT NULL,
    requisition_id    bigint      NOT NULL,
    candidate_id      bigint      NOT NULL,
    etape             text        NOT NULL DEFAULT 'candidature',
    date_candidature  date        NOT NULL,
    date_decision     date,
    resultat          text        NOT NULL DEFAULT 'en_cours',
    hired_employee_id bigint,
    cree_le           timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT application_pk             PRIMARY KEY (application_id),
    CONSTRAINT application_unique_uk      UNIQUE (tenant_id, requisition_id, candidate_id),
    CONSTRAINT application_requisition_fk FOREIGN KEY (tenant_id, requisition_id)
                                          REFERENCES core.requisition (tenant_id, requisition_id) ON DELETE CASCADE,
    CONSTRAINT application_candidate_fk   FOREIGN KEY (tenant_id, candidate_id)
                                          REFERENCES core.candidate (tenant_id, candidate_id) ON DELETE CASCADE,
    CONSTRAINT application_employee_fk    FOREIGN KEY (tenant_id, hired_employee_id)
                                          REFERENCES core.employee (tenant_id, employee_id)
                                          ON DELETE SET NULL (hired_employee_id),
    CONSTRAINT application_etape_chk      CHECK (etape IN ('candidature', 'preselection', 'entretien', 'offre', 'cloture')),
    CONSTRAINT application_resultat_chk   CHECK (resultat IN ('en_cours', 'embauche', 'refuse', 'desiste')),
    CONSTRAINT application_dates_chk      CHECK (date_decision >= date_candidature),
    CONSTRAINT application_decision_chk   CHECK ((resultat = 'en_cours') = (date_decision IS NULL)),
    CONSTRAINT application_embauche_chk   CHECK (hired_employee_id IS NULL OR resultat = 'embauche')
);

CREATE INDEX application_candidate_ix ON core.application (tenant_id, candidate_id);

COMMENT ON TABLE core.application IS 'Candidature d''un candidat sur un poste ouvert';

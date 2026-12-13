
CREATE TABLE quality.dq_rule (
    rule_id     integer GENERATED ALWAYS AS IDENTITY,
    code        text    NOT NULL,
    description text    NOT NULL,
    severite    text    NOT NULL,
    table_cible text    NOT NULL,
    actif       boolean NOT NULL DEFAULT true,

    CONSTRAINT dq_rule_pk           PRIMARY KEY (rule_id),
    CONSTRAINT dq_rule_code_uk      UNIQUE (code),
    CONSTRAINT dq_rule_code_chk     CHECK (code ~ '^[A-Z_]+$'),
    CONSTRAINT dq_rule_severite_chk CHECK (severite IN ('info', 'warning', 'bloquant'))
);

COMMENT ON TABLE quality.dq_rule IS 'Catalogue des contrôles qualité';


CREATE TABLE quality.dq_issue (
    issue_id    bigint      GENERATED ALWAYS AS IDENTITY,
    tenant_id   uuid        NOT NULL,
    rule_id     integer     NOT NULL,
    batch_id    bigint,
    table_cible text        NOT NULL,
    ligne_id    bigint,
    details     jsonb       NOT NULL DEFAULT '{}',
    statut      text        NOT NULL DEFAULT 'ouvert',
    detecte_le  timestamptz NOT NULL DEFAULT now(),
    resolu_le   timestamptz,
    resolu_par  bigint,

    CONSTRAINT dq_issue_pk         PRIMARY KEY (issue_id),
    CONSTRAINT dq_issue_tenant_fk  FOREIGN KEY (tenant_id) REFERENCES core.tenant (tenant_id) ON DELETE CASCADE,
    CONSTRAINT dq_issue_rule_fk    FOREIGN KEY (rule_id) REFERENCES quality.dq_rule (rule_id),
    CONSTRAINT dq_issue_batch_fk   FOREIGN KEY (batch_id) REFERENCES staging.import_batch (batch_id) ON DELETE CASCADE,
    CONSTRAINT dq_issue_user_fk    FOREIGN KEY (tenant_id, resolu_par)
                                   REFERENCES core.app_user (tenant_id, user_id) ON DELETE SET NULL (resolu_par),
    CONSTRAINT dq_issue_statut_chk CHECK (statut IN ('ouvert', 'corrige', 'ignore')),
    CONSTRAINT dq_issue_resolu_chk CHECK ((statut = 'ouvert') = (resolu_le IS NULL))
);


CREATE UNIQUE INDEX dq_issue_ouverte_uix
    ON quality.dq_issue (rule_id, table_cible, ligne_id, batch_id) NULLS NOT DISTINCT
    WHERE statut = 'ouvert';

CREATE INDEX dq_issue_tenant_statut_ix ON quality.dq_issue (tenant_id, statut);

COMMENT ON TABLE quality.dq_issue IS 'Anomalie détectée par une règle (à l''import ou par les contrôles)';


CREATE TABLE quality.dq_suggestion (
    suggestion_id   bigint       GENERATED ALWAYS AS IDENTITY,
    issue_id        bigint       NOT NULL,
    champ           text         NOT NULL,
    valeur_actuelle text,
    valeur_suggeree text,
    confiance       numeric(4,3) NOT NULL,
    statut          text         NOT NULL DEFAULT 'en_attente',
    revu_par        bigint,
    revu_le         timestamptz,

    CONSTRAINT dq_suggestion_pk         PRIMARY KEY (suggestion_id),
    CONSTRAINT dq_suggestion_issue_fk   FOREIGN KEY (issue_id) REFERENCES quality.dq_issue (issue_id) ON DELETE CASCADE,
    CONSTRAINT dq_suggestion_user_fk    FOREIGN KEY (revu_par) REFERENCES core.app_user (user_id) ON DELETE SET NULL,
    CONSTRAINT dq_suggestion_uk         UNIQUE (issue_id, champ),
    CONSTRAINT dq_suggestion_conf_chk   CHECK (confiance BETWEEN 0 AND 1),
    CONSTRAINT dq_suggestion_statut_chk CHECK (statut IN ('en_attente', 'acceptee', 'rejetee')),
    CONSTRAINT dq_suggestion_revue_chk  CHECK ((statut = 'en_attente') = (revu_le IS NULL))
);

COMMENT ON TABLE quality.dq_suggestion IS 'Correction proposée, appliquée seulement après validation humaine';



CREATE OR REPLACE FUNCTION quality.log_issue(
    p_tenant_id   uuid,
    p_rule_code   text,
    p_batch_id    bigint,
    p_table_cible text,
    p_ligne_id    bigint,
    p_details     jsonb DEFAULT '{}'
)
RETURNS bigint
LANGUAGE plpgsql
AS $$
DECLARE
    v_rule_id  integer;
    v_issue_id bigint;
BEGIN
    SELECT rule_id INTO v_rule_id FROM quality.dq_rule WHERE code = p_rule_code AND actif;
    IF NOT FOUND THEN
        RETURN NULL;   
    END IF;

    INSERT INTO quality.dq_issue (tenant_id, rule_id, batch_id, table_cible, ligne_id, details)
    VALUES (p_tenant_id, v_rule_id, p_batch_id, p_table_cible, p_ligne_id, coalesce(p_details, '{}'))
    ON CONFLICT (rule_id, table_cible, ligne_id, batch_id) WHERE statut = 'ouvert' DO NOTHING
    RETURNING issue_id INTO v_issue_id;

    RETURN v_issue_id;
END;
$$;

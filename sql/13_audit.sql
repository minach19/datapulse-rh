

CREATE TABLE audit.change_log (
    log_id          bigint      GENERATED ALWAYS AS IDENTITY,
    tenant_id       uuid,
    table_name      text        NOT NULL,
    row_pk          bigint,
    operation       text        NOT NULL,
    old_data        jsonb,
    new_data        jsonb,
    champs_modifies text[],
    changed_by      text,                               
    db_user         text        NOT NULL DEFAULT current_user,
    changed_at      timestamptz NOT NULL DEFAULT clock_timestamp(),

    CONSTRAINT change_log_pk        PRIMARY KEY (log_id, changed_at),
    CONSTRAINT change_log_operation CHECK (operation IN ('INSERT', 'UPDATE', 'DELETE'))
) PARTITION BY RANGE (changed_at);

CREATE TABLE audit.change_log_default PARTITION OF audit.change_log DEFAULT;

CREATE INDEX change_log_ligne_ix ON audit.change_log (table_name, row_pk);
CREATE INDEX change_log_tenant_ix ON audit.change_log (tenant_id, changed_at);

COMMENT ON TABLE audit.change_log IS 'Historique des INSERT / UPDATE / DELETE des tables core';


CREATE OR REPLACE PROCEDURE audit.create_monthly_partitions(p_debut date, p_nb_mois integer)
LANGUAGE plpgsql
AS $$
DECLARE
    v_mois date;
    v_nom  text;
BEGIN
    FOR i IN 0 .. p_nb_mois - 1 LOOP
        v_mois := (date_trunc('month', p_debut) + make_interval(months => i))::date;
        v_nom  := 'change_log_' || to_char(v_mois, 'YYYY_MM');
        IF to_regclass('audit.' || v_nom) IS NULL THEN
            EXECUTE format(
                'CREATE TABLE audit.%I PARTITION OF audit.change_log FOR VALUES FROM (%L) TO (%L)',
                v_nom, v_mois, (v_mois + interval '1 month')::date);
        END IF;
    END LOOP;
END;
$$;

DO $$
BEGIN
    CALL audit.create_monthly_partitions((current_date - interval '1 month')::date, 14);
END;
$$;



CREATE OR REPLACE FUNCTION audit.log_change()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_old    jsonb;
    v_new    jsonb;
    v_champs text[];
BEGIN
    IF TG_OP IN ('UPDATE', 'DELETE') THEN
        v_old := to_jsonb(OLD);
    END IF;
    IF TG_OP IN ('INSERT', 'UPDATE') THEN
        v_new := to_jsonb(NEW);
    END IF;

    IF TG_OP = 'UPDATE' THEN
        SELECT array_agg(n.key ORDER BY n.key)
          INTO v_champs
          FROM jsonb_each(v_new) AS n
         WHERE n.value IS DISTINCT FROM v_old -> n.key
           AND n.key <> 'modifie_le';

        IF v_champs IS NULL THEN
            RETURN NULL;   
        END IF;
    END IF;

    INSERT INTO audit.change_log (tenant_id, table_name, row_pk, operation, old_data, new_data, champs_modifies, changed_by)
    VALUES ((coalesce(v_new, v_old) ->> 'tenant_id')::uuid,
            TG_TABLE_SCHEMA || '.' || TG_TABLE_NAME,
            (coalesce(v_new, v_old) ->> TG_ARGV[0])::bigint,
            TG_OP,
            v_old,
            v_new,
            v_champs,
            nullif(current_setting('app.user_id', true), ''));

    RETURN NULL;  
END;
$$;


DO $$
DECLARE
    t record;
BEGIN
    FOR t IN
        SELECT * FROM (VALUES
            ('department',   'department_id'),
            ('job',          'job_id'),
            ('employee',     'employee_id'),
            ('contract',     'contract_id'),
            ('assignment',   'assignment_id'),
            ('compensation', 'compensation_id'),
            ('absence',      'absence_id')
        ) AS v(table_name, pk)
    LOOP
        EXECUTE format(
            'CREATE OR REPLACE TRIGGER %I AFTER INSERT OR UPDATE OR DELETE ON core.%I
             FOR EACH ROW EXECUTE FUNCTION audit.log_change(%L)',
            t.table_name || '_audit_trg', t.table_name, t.pk);
    END LOOP;
END;
$$;

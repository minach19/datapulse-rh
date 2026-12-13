
DO $$
DECLARE
    v_role text;
BEGIN
    FOREACH v_role IN ARRAY ARRAY['dp_rh', 'dp_analyste', 'dp_lecture'] LOOP
        IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = v_role) THEN
            EXECUTE format('CREATE ROLE %I NOLOGIN', v_role);
        END IF;
    END LOOP;
END;
$$;

COMMENT ON ROLE dp_rh       IS 'Équipe RH : lit et modifie les données de son entreprise, lance les imports';
COMMENT ON ROLE dp_analyste IS 'Analyste : lit les données et les indicateurs de son entreprise';
COMMENT ON ROLE dp_lecture  IS 'Lecture seule des indicateurs';



GRANT USAGE ON SCHEMA core, ref, analytics TO dp_rh, dp_analyste, dp_lecture;
GRANT USAGE ON SCHEMA staging, quality     TO dp_rh, dp_analyste;

-- dp_rh
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA core    TO dp_rh;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA staging TO dp_rh;
GRANT SELECT, INSERT, UPDATE         ON ALL TABLES IN SCHEMA quality TO dp_rh;
GRANT SELECT                         ON ALL TABLES IN SCHEMA ref     TO dp_rh;
GRANT INSERT ON ref.field_synonym, ref.value_mapping                 TO dp_rh;
GRANT UPDATE, DELETE ON ref.value_mapping                            TO dp_rh;

GRANT SELECT ON ALL TABLES IN SCHEMA core    TO dp_analyste;
GRANT SELECT ON ALL TABLES IN SCHEMA ref     TO dp_analyste;
GRANT SELECT ON ALL TABLES IN SCHEMA quality TO dp_analyste;
GRANT SELECT ON ALL TABLES IN SCHEMA staging TO dp_analyste;

GRANT SELECT ON analytics.dim_date,
                analytics.v_kpi_mensuel,
                analytics.v_absenteisme_mensuel,
                analytics.v_remuneration_par_poste,
                analytics.v_recrutement_par_source,
                analytics.v_qualite_donnees
      TO dp_rh, dp_analyste, dp_lecture;


DO $$
DECLARE
    t record;
BEGIN
    FOR t IN
        SELECT c.table_schema, c.table_name
        FROM information_schema.columns c
        JOIN information_schema.tables tb USING (table_schema, table_name)
        WHERE c.column_name = 'tenant_id'
          AND c.table_schema IN ('core', 'staging', 'quality', 'audit')
          AND tb.table_type = 'BASE TABLE'
    LOOP
        EXECUTE format('ALTER TABLE %I.%I ENABLE ROW LEVEL SECURITY', t.table_schema, t.table_name);
        IF EXISTS (SELECT 1 FROM pg_policies p
                    WHERE p.schemaname = t.table_schema AND p.tablename = t.table_name
                      AND p.policyname = 'tenant_isolation') THEN
            EXECUTE format('DROP POLICY tenant_isolation ON %I.%I', t.table_schema, t.table_name);
        END IF;
        EXECUTE format(
            'CREATE POLICY tenant_isolation ON %I.%I
                 USING      (tenant_id = core.current_tenant())
                 WITH CHECK (tenant_id = core.current_tenant())',
            t.table_schema, t.table_name);
    END LOOP;
END;
$$;


ALTER TABLE staging.raw_row ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON staging.raw_row
    USING      (EXISTS (SELECT 1 FROM staging.import_batch b WHERE b.batch_id = raw_row.batch_id))
    WITH CHECK (EXISTS (SELECT 1 FROM staging.import_batch b WHERE b.batch_id = raw_row.batch_id));

ALTER TABLE staging.source_column ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON staging.source_column
    USING      (EXISTS (SELECT 1 FROM staging.import_batch b WHERE b.batch_id = source_column.batch_id))
    WITH CHECK (EXISTS (SELECT 1 FROM staging.import_batch b WHERE b.batch_id = source_column.batch_id));

ALTER TABLE staging.mapping_suggestion ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON staging.mapping_suggestion
    USING      (EXISTS (SELECT 1 FROM staging.import_batch b WHERE b.batch_id = mapping_suggestion.batch_id))
    WITH CHECK (EXISTS (SELECT 1 FROM staging.import_batch b WHERE b.batch_id = mapping_suggestion.batch_id));

ALTER TABLE quality.dq_suggestion ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON quality.dq_suggestion
    USING      (EXISTS (SELECT 1 FROM quality.dq_issue i WHERE i.issue_id = dq_suggestion.issue_id))
    WITH CHECK (EXISTS (SELECT 1 FROM quality.dq_issue i WHERE i.issue_id = dq_suggestion.issue_id));

ALTER TABLE ref.value_mapping ENABLE ROW LEVEL SECURITY;
CREATE POLICY lecture ON ref.value_mapping FOR SELECT
    USING (tenant_id IS NULL OR tenant_id = core.current_tenant());
CREATE POLICY ecriture ON ref.value_mapping FOR ALL
    USING      (tenant_id = core.current_tenant())
    WITH CHECK (tenant_id = core.current_tenant());

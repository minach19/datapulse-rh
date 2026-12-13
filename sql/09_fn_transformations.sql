
CREATE OR REPLACE FUNCTION ref.parse_date_flex(p_valeur text)
RETURNS date
LANGUAGE plpgsql
IMMUTABLE PARALLEL SAFE
AS $$
DECLARE
    v_txt text := btrim(p_valeur);
    v_m   text[];
BEGIN
    IF v_txt IS NULL OR v_txt = '' THEN
        RETURN NULL;
    END IF;

    BEGIN
        v_m := regexp_match(v_txt, '^(\d{4})-(\d{1,2})-(\d{1,2})');
        IF v_m IS NOT NULL THEN
            RETURN make_date(v_m[1]::int, v_m[2]::int, v_m[3]::int);
        END IF;

        v_m := regexp_match(v_txt, '^(\d{1,2})[/.-](\d{1,2})[/.-](\d{4})$');
        IF v_m IS NOT NULL THEN
            RETURN make_date(v_m[3]::int, v_m[2]::int, v_m[1]::int);
        END IF;

        v_m := regexp_match(v_txt, '^(\d{1,2})[/.-](\d{1,2})[/.-](\d{2})$');
        IF v_m IS NOT NULL THEN
            RETURN make_date(CASE WHEN v_m[3]::int < 50 THEN 2000 ELSE 1900 END + v_m[3]::int,
                             v_m[2]::int, v_m[1]::int);
        END IF;

        IF v_txt ~ '^\d{5}$' THEN
            RETURN DATE '1899-12-30' + v_txt::int;
        END IF;
    EXCEPTION
        WHEN others THEN   
            RETURN NULL;
    END;

    RETURN NULL;
END;
$$;



CREATE OR REPLACE FUNCTION ref.parse_decimal_flex(p_valeur text)
RETURNS numeric
LANGUAGE plpgsql
IMMUTABLE PARALLEL SAFE
AS $$
DECLARE
    v_txt text;
BEGIN
    v_txt := regexp_replace(coalesce(p_valeur, ''), '[\s  €$]|EUR', '', 'gi');

    IF v_txt = '' THEN
        RETURN NULL;
    END IF;

    IF strpos(v_txt, ',') > 0 AND strpos(v_txt, '.') > 0 THEN
        IF strpos(reverse(v_txt), ',') < strpos(reverse(v_txt), '.') THEN
            v_txt := replace(replace(v_txt, '.', ''), ',', '.');   
        ELSE
            v_txt := replace(v_txt, ',', '');                      
        END IF;
    ELSE
        v_txt := replace(v_txt, ',', '.');                         
    END IF;

    IF v_txt !~ '^-?\d+(\.\d+)?$' THEN
        RETURN NULL;
    END IF;

    RETURN v_txt::numeric;
END;
$$;



CREATE OR REPLACE FUNCTION ref.split_nom_complet(p_valeur text, OUT nom text, OUT prenom text)
LANGUAGE plpgsql
IMMUTABLE PARALLEL SAFE
AS $$
DECLARE
    v_txt    text := btrim(regexp_replace(p_valeur, '\s+', ' ', 'g'));
    v_mot    text;
    v_maj    text[] := '{}';
    v_autres text[] := '{}';
BEGIN
    IF v_txt IS NULL OR v_txt = '' THEN
        RETURN;
    END IF;

    IF strpos(v_txt, ',') > 0 THEN
        nom    := nullif(btrim(split_part(v_txt, ',', 1)), '');
        prenom := nullif(btrim(split_part(v_txt, ',', 2)), '');
        RETURN;
    END IF;

    FOREACH v_mot IN ARRAY string_to_array(v_txt, ' ') LOOP
        IF v_mot = upper(v_mot) AND v_mot ~ '[[:alpha:]]{2,}' THEN
            v_maj := v_maj || v_mot;
        ELSE
            v_autres := v_autres || v_mot;
        END IF;
    END LOOP;

    IF cardinality(v_maj) > 0 AND cardinality(v_autres) > 0 THEN
        nom    := array_to_string(v_maj, ' ');
        prenom := array_to_string(v_autres, ' ');
    ELSE
        nom    := split_part(v_txt, ' ', 1);
        prenom := nullif(btrim(substr(v_txt, length(split_part(v_txt, ' ', 1)) + 1)), '');
    END IF;
END;
$$;



CREATE OR REPLACE FUNCTION ref.type_compatible(p_type_champ text, p_type_detecte text)
RETURNS boolean
LANGUAGE sql
IMMUTABLE PARALLEL SAFE
RETURN CASE
    WHEN p_type_detecte = 'vide'    THEN true
    WHEN p_type_champ  = 'date'     THEN p_type_detecte IN ('date', 'numeric')   
    WHEN p_type_champ  = 'numeric'  THEN p_type_detecte = 'numeric'
    WHEN p_type_champ  = 'email'    THEN p_type_detecte = 'email'
    ELSE p_type_detecte IN ('text', 'numeric')                                     
END;

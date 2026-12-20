-- Tugas 4: Tabel dimensi
--   1. dim_unit         : SCD Type 2 karena unit U05 berganti nama pada 2024-07-01
--                         ('Pusat Data dan Informasi' -> 'Pusat Data dan Teknologi Informasi').
--                         Dengan SCD Type 2, permohonan sebelum 2024-07-01 tetap tercatat
--                         pada nama unit yang berlaku saat permohonan diterima.
--   2. dim_service_type : satu baris per jenis layanan dengan surrogate key.

DROP TABLE IF EXISTS fact_service_request;
DROP TABLE IF EXISTS dim_unit;
DROP TABLE IF EXISTS dim_service_type;

-- Dimensi Unit (SCD Type 2)
CREATE TABLE dim_unit (
    unit_key    SERIAL PRIMARY KEY,          -- surrogate key
    unit_code   VARCHAR(10) NOT NULL,        -- natural / business key
    unit_name   TEXT NOT NULL,
    parent_unit TEXT NOT NULL,
    valid_from  DATE NOT NULL,
    valid_to    DATE NOT NULL,
    is_current  BOOLEAN NOT NULL
);

INSERT INTO dim_unit (unit_code, unit_name, parent_unit, valid_from, valid_to, is_current)
SELECT
    TRIM(unit_code)                          AS unit_code,
    TRIM(unit_name)                          AS unit_name,
    TRIM(parent_unit)                        AS parent_unit,
    TRIM(valid_from)::DATE                   AS valid_from,
    TRIM(valid_to)::DATE                     AS valid_to,
    (TRIM(valid_to)::DATE = DATE '9999-12-31') AS is_current
FROM stg_unit_mapping
ORDER BY TRIM(unit_code), TRIM(valid_from)::DATE;

-- Dimensi Jenis Layanan
CREATE TABLE dim_service_type (
    service_type_key SERIAL PRIMARY KEY,     -- surrogate key
    service_type     TEXT NOT NULL UNIQUE
);

INSERT INTO dim_service_type (service_type)
SELECT DISTINCT service_type
FROM clean_service_requests
ORDER BY service_type;

-- Tugas 5: Tabel fakta fact_service_request
--   grain        : satu baris per permohonan layanan (request_id unik)
--   deduplikasi  : proteksi tambahan dengan ROW_NUMBER() per request_id agar grain selalu terjaga
--   foreign key  :
--     - unit_key         : versi unit yang berlaku pada date_received (SCD Type 2 lookup)
--     - service_type_key : jenis layanan dari dim_service_type
--   measure      : processing_days = date_completed - date_received (NULL jika masih Diproses)

DROP TABLE IF EXISTS fact_service_request;

CREATE TABLE fact_service_request (
    request_id         TEXT PRIMARY KEY,
    unit_key           INT NOT NULL REFERENCES dim_unit(unit_key),
    service_type_key   INT NOT NULL REFERENCES dim_service_type(service_type_key),
    date_received      DATE NOT NULL,
    date_completed     DATE,
    status             TEXT NOT NULL,
    submission_channel TEXT NOT NULL,
    processing_days    INT
);

WITH deduped AS (
    SELECT
        request_id,
        unit_name,
        service_type,
        date_received,
        date_completed,
        status,
        submission_channel,
        -- Deduplikasi defensif untuk menjamin 1 baris per request_id
        ROW_NUMBER() OVER (
            PARTITION BY request_id
            ORDER BY date_completed DESC NULLS LAST, date_received DESC
        ) AS rn
    FROM clean_service_requests
)
INSERT INTO fact_service_request (
    request_id,
    unit_key,
    service_type_key,
    date_received,
    date_completed,
    status,
    submission_channel,
    processing_days
)
SELECT
    d.request_id,
    u.unit_key,
    st.service_type_key,
    d.date_received,
    d.date_completed,
    d.status,
    d.submission_channel,
    -- Jika date_completed NULL (masih Diproses), hasil pengurangan otomatis NULL
    (d.date_completed - d.date_received) AS processing_days
FROM deduped d
-- Point-in-time join SCD Type 2: cocokkan nama unit dan rentang berlaku pada date_received
JOIN dim_unit u
  ON d.unit_name = u.unit_name
 AND d.date_received BETWEEN u.valid_from AND u.valid_to
JOIN dim_service_type st
  ON d.service_type = st.service_type
WHERE d.rn = 1;

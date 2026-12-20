-- Tugas 6: Tiga query validasi
--   1. Jumlah baris per layer: staging vs clean vs fact (beserta selisih & alasannya)
--   2. Rata-rata processing_days per unit (menampilkan kedua versi SCD Type 2 untuk U05)
--   3. Rata-rata processing_days per service_type

-- 1. Jumlah baris per layer (staging vs clean vs fact)
-- Ekspektasi: staging 1.500 -> clean 1.450 (50 baris duplikat dibuang) -> fact 1.450 (0 dibuang)
WITH counts AS (
    SELECT 1 AS urut, 'stg_service_requests'   AS layer, COUNT(*) AS jumlah_baris FROM stg_service_requests
    UNION ALL
    SELECT 2 AS urut, 'clean_service_requests' AS layer, COUNT(*) AS jumlah_baris FROM clean_service_requests
    UNION ALL
    SELECT 3 AS urut, 'fact_service_request'   AS layer, COUNT(*) AS jumlah_baris FROM fact_service_request
)
SELECT
    layer,
    jumlah_baris,
    COALESCE(jumlah_baris - LAG(jumlah_baris) OVER (ORDER BY urut), 0) AS selisih_dari_sebelumnya,
    CASE layer
        WHEN 'stg_service_requests'   THEN 'Data mentah hasil load CSV (termasuk 50 baris duplikat)'
        WHEN 'clean_service_requests' THEN '50 baris duplikat request_id dibuang; 198 Diproses tetap disimpan'
        WHEN 'fact_service_request'   THEN '0 baris dibuang; seluruh baris cocok dengan dim_unit & dim_service_type'
    END AS keterangan
FROM counts
ORDER BY urut;

-- 2. Rata-rata processing_days per unit
-- AVG() otomatis mengabaikan nilai NULL (permohonan berstatus 'Diproses')
SELECT
    u.unit_code,
    u.unit_name,
    u.valid_from,
    u.valid_to,
    u.is_current,
    COUNT(*)                                           AS total_permohonan,
    COUNT(f.processing_days)                           AS sudah_selesai_atau_ditolak,
    COUNT(*) FILTER (WHERE f.processing_days IS NULL)  AS masih_diproses,
    ROUND(AVG(f.processing_days), 2)                   AS avg_processing_days
FROM fact_service_request f
JOIN dim_unit u
  ON f.unit_key = u.unit_key
GROUP BY u.unit_code, u.unit_name, u.valid_from, u.valid_to, u.is_current
ORDER BY u.unit_code, u.valid_from;

-- 3. Rata-rata processing_days per service_type
SELECT
    st.service_type,
    COUNT(*)                                           AS total_permohonan,
    COUNT(f.processing_days)                           AS sudah_selesai_atau_ditolak,
    COUNT(*) FILTER (WHERE f.processing_days IS NULL)  AS masih_diproses,
    ROUND(AVG(f.processing_days), 2)                   AS avg_processing_days
FROM fact_service_request f
JOIN dim_service_type st
  ON f.service_type_key = st.service_type_key
GROUP BY st.service_type
ORDER BY avg_processing_days DESC;

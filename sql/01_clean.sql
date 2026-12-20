-- Tugas 3: Bersihkan data staging menjadi clean_service_requests
--
-- Temuan hasil profiling dari stg_service_requests (1.500 baris):
--   1. Baris duplikat: terdapat 50 baris duplikat persis (1.500 baris total, 1.450 request_id unik).
--      Tidak ada konflik nilai antar baris duplikat.
--   2. Penulisan status tidak konsisten: ada 9 variasi huruf besar/kecil dan spasi di depan
--      ('Selesai', 'selesai', 'SELESAI', ' Selesai', 'Diproses', 'diproses', 'DIPROSES', 'Ditolak', 'ditolak').
--   3. Nilai kosong pada date_completed: 206 baris kosong, dan SEMUANYA berstatus 'Diproses'.
--      Baris ini TIDAK boleh dihapus karena permohonan memang masih dalam proses.
--   4. Tipe data tanggal: date_received dan date_completed masih TEXT di staging.

DROP TABLE IF EXISTS clean_service_requests;

CREATE TABLE clean_service_requests AS
WITH typed AS (
    SELECT
        -- Hapus spasi berlebih di awal/akhir agar pencocokan key dan teks konsisten
        TRIM(request_id)                         AS request_id,
        TRIM(unit_name)                          AS unit_name,
        TRIM(service_type)                       AS service_type,
        -- Konversi teks tanggal (YYYY-MM-DD) menjadi tipe DATE untuk perhitungan & filter tanggal
        TRIM(date_received)::DATE                AS date_received,
        -- Kosong ('') diubah menjadi NULL sebelum cast ke DATE; baris tetap dipertahankan
        NULLIF(TRIM(date_completed), '')::DATE   AS date_completed,
        -- Standarisasi kapitalisasi dan hapus spasi di depan (' Selesai' / 'SELESAI' -> 'Selesai')
        INITCAP(TRIM(status))                    AS status,
        TRIM(submission_channel)                 AS submission_channel
    FROM stg_service_requests
),
deduplicated AS (
    SELECT
        request_id,
        unit_name,
        service_type,
        date_received,
        date_completed,
        status,
        submission_channel,
        -- Deduplikasi per request_id: ambil 1 baris saja (prioritaskan baris yang sudah ada date_completed)
        ROW_NUMBER() OVER (
            PARTITION BY request_id
            ORDER BY date_completed DESC NULLS LAST, date_received DESC
        ) AS rn
    FROM typed
)
SELECT
    request_id,
    unit_name,
    service_type,
    date_received,
    date_completed,
    status,
    submission_channel
FROM deduplicated
WHERE rn = 1;

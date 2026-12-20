# Mini Project 1: Public Service Request Data Warehouse

Data warehouse kecil dari data permohonan layanan publik tahun 2024 (**simulasi**, bukan data nyata), dibangun menggunakan **Docker Compose**, **PostgreSQL 16**, **Shell Script**, **SQL**, **Dimensional & Fact Modeling (Star Schema + SCD Type 2)**, dan **Git**.

## Cara Menjalankan

```bash
# 1. Nyalakan PostgreSQL & Adminer
docker compose up -d --wait

# 2. Muat CSV mentah ke tabel staging (aman dijalankan berulang kali / idempotent)
./scripts/load_staging.sh

# 3. Jalankan pipeline SQL secara berurutan
docker compose exec -T db psql -U postgres -v ON_ERROR_STOP=1 -f /sql/01_clean.sql
docker compose exec -T db psql -U postgres -v ON_ERROR_STOP=1 -f /sql/02_dim.sql
docker compose exec -T db psql -U postgres -v ON_ERROR_STOP=1 -f /sql/03_fact.sql
docker compose exec -T db psql -U postgres -v ON_ERROR_STOP=1 -f /sql/04_validation.sql
```

- Masuk ke `psql`: `docker compose exec db psql -U postgres`
- Adminer (GUI opsional): http://localhost:8080 (System: `PostgreSQL`, Server: `db`, Username: `postgres`, Password: `contoh123`)

## Struktur Repository

| Path | Isi |
|---|---|
| `docker-compose.yml` | PostgreSQL 16 + Adminer dengan mount `./data` dan `./sql` (read-only) |
| `data/service_requests_raw.csv` | 1.500 baris permohonan layanan tahun 2024 (tidak diubah) |
| `data/unit_mapping.csv` | 6 baris master unit termasuk pergantian nama `U05` (tidak diubah) |
| `scripts/load_staging.sh` | Script idempotent untuk memuat kedua CSV ke tabel staging |
| `sql/00_staging.sql` | Definisi tabel `stg_service_requests` & `stg_unit_mapping` (semua kolom `TEXT`) |
| `sql/01_clean.sql` | Pembersihan data ke `clean_service_requests` |
| `sql/02_dim.sql` | Pembentukan `dim_unit` (SCD Type 2) dan `dim_service_type` |
| `sql/03_fact.sql` | Pembentukan `fact_service_request` dengan lookup SCD2 & `processing_days` |
| `sql/04_validation.sql` | 3 query validasi (row count per layer, rata-rata per unit, rata-rata per service type) |

## Arsitektur Data & Star Schema

Grain `fact_service_request`: **1 baris = 1 permohonan layanan (`request_id` unik)**.

```mermaid
erDiagram
    dim_unit ||--o{ fact_service_request : "unit_key (SCD2 lookup)"
    dim_service_type ||--o{ fact_service_request : "service_type_key"

    dim_unit {
        int unit_key PK "surrogate key"
        varchar unit_code "natural key (U01-U05)"
        text unit_name
        text parent_unit
        date valid_from
        date valid_to
        boolean is_current
    }

    dim_service_type {
        int service_type_key PK "surrogate key"
        text service_type "UNIQUE"
    }

    fact_service_request {
        text request_id PK "grain: 1 permohonan"
        int unit_key FK
        int service_type_key FK
        date date_received
        date date_completed "NULL jika Diproses"
        text status
        text submission_channel
        int processing_days "date_completed - date_received"
    }
```

## Temuan Data & Keputusan Cleaning (`sql/01_clean.sql`)

File CSV mentah di folder `data/` **tidak diubah**. Seluruh perbaikan dilakukan di SQL:

| Masalah yang Ditemukan | Bukti di Staging | Solusi di SQL | Alasan |
|---|---|---|---|
| Baris duplikat | `1.500` baris, `1.450` `request_id` unik (`50` duplikat persis, 0 konflik) | `ROW_NUMBER() OVER (PARTITION BY request_id ...)` ambil `rn = 1` | Menjaga grain 1 baris per permohonan |
| Penulisan `status` tidak konsisten | 9 variasi (`'Selesai'`, `'selesai'`, `'SELESAI'`, `' Selesai'`, `'Diproses'`, `'diproses'`, `'DIPROSES'`, `'Ditolak'`, `'ditolak'`) | `INITCAP(TRIM(status))` | Seragam menjadi `Selesai`, `Diproses`, `Ditolak` |
| `date_completed` kosong | `206` baris kosong di raw (`198` setelah dedup), seluruhnya berstatus `Diproses` | `NULLIF(TRIM(date_completed), '')::DATE` | Permohonan masih berjalan; **jangan dihapus** |
| Tipe tanggal masih `TEXT` | `date_received` & `date_completed` bertipe `TEXT` di staging | Cast ke `DATE` | Memungkinkan pengurangan tanggal (`processing_days`) dan filter rentang SCD2 |

## Keputusan Modeling (`sql/02_dim.sql` & `sql/03_fact.sql`)

- **Kenapa SCD Type 2 untuk `dim_unit`?**
  Unit `U05` berganti nama pada `2024-07-01` dari **Pusat Data dan Informasi** (`2024-01-01` s/d `2024-06-30`, `is_current = FALSE`) menjadi **Pusat Data dan Teknologi Informasi** (`2024-07-01` s/d `9999-12-31`, `is_current = TRUE`). Dengan SCD Type 2 dan surrogate key (`unit_key`), histori tetap utuh.
- **Lookup point-in-time di `fact_service_request`:**
  Join ke `dim_unit` menggunakan `d.unit_name = u.unit_name AND d.date_received BETWEEN u.valid_from AND u.valid_to` sehingga setiap permohonan menunjuk ke versi unit yang berlaku saat permohonan diterima.
- **Measure `processing_days`:**
  Dihitung dari `date_completed - date_received`. Otomatis bernilai `NULL` untuk permohonan yang masih `Diproses` sehingga `AVG(processing_days)` tidak bias.

## Hasil Validasi (`sql/04_validation.sql`)

### 1. Jumlah Baris per Layer

| Layer | Jumlah Baris | Selisih | Keterangan |
|---|---:|---:|---|
| `stg_service_requests` | 1.500 | 0 | Data mentah hasil load CSV (termasuk 50 baris duplikat) |
| `clean_service_requests` | 1.450 | -50 | 50 baris duplikat dibuang; 198 `Diproses` tetap disimpan |
| `fact_service_request` | 1.450 | 0 | 0 baris dibuang; seluruh baris cocok ke dimensi |

### 2. Rata-rata `processing_days` per Unit

| `unit_code` | `unit_name` | `valid_from` | `valid_to` | `is_current` | Total | Selesai/Ditolak | Diproses | Avg Days |
|---|---|---|---|---|---:|---:|---:|---:|
| U01 | Biro Umum | 2024-01-01 | 9999-12-31 | `true` | 450 | 391 | 59 | 6.96 |
| U02 | Biro Hukum | 2024-01-01 | 9999-12-31 | `true` | 190 | 163 | 27 | 6.82 |
| U03 | Biro Kepegawaian | 2024-01-01 | 9999-12-31 | `true` | 285 | 245 | 40 | 7.40 |
| U04 | Biro Keuangan | 2024-01-01 | 9999-12-31 | `true` | 218 | 193 | 25 | 7.03 |
| U05 | Pusat Data dan Informasi | 2024-01-01 | 2024-06-30 | `false` | 153 | 139 | 14 | 6.88 |
| U05 | Pusat Data dan Teknologi Informasi | 2024-07-01 | 9999-12-31 | `true` | 154 | 121 | 33 | 7.00 |

### 3. Rata-rata `processing_days` per `service_type`

| `service_type` | Total | Selesai/Ditolak | Diproses | Avg Days |
|---|---:|---:|---:|---:|
| Rekomendasi Izin | 303 | 262 | 41 | 12.32 |
| Pengaduan Layanan | 268 | 231 | 37 | 7.86 |
| Permohonan Informasi Publik | 305 | 265 | 40 | 6.78 |
| Permohonan Data | 276 | 237 | 39 | 4.98 |
| Legalisasi Dokumen | 298 | 257 | 41 | 3.05 |

## Alur Git

Seluruh tugas dikerjakan pada branch `feature/dwh` (satu commit per tugas), lalu di-merge ke `main` menggunakan `git merge --no-ff`.

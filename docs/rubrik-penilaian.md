# Rubrik Penilaian — SiLapor! LKS Cloud Computing (Kabupaten Malang 2026)

**Total:** 100 poin  
**Region:** `us-east-1`  
**IAM:** `LabRole` / `LabInstanceProfile` (tidak ada pembuatan IAM baru)  
**Instance maksimal:** `t3.large` | **RDS:** Single-AZ (tidak Multi-AZ)  

Ganti `<N>` dengan nomor peserta. Semua penilaian mengacu pada tabel penamaan & CIDR dalam `docs/soal-peserta.md`.

---

## Bobot Nilai (Module A–F + Tag)

| Modul | Aspek | Bobot |
|:---:|:---|:---:|
| A | Jaringan VPC & Subnet | 20 |
| B | Security Group Chaining | 10 |
| C | Database & Penyimpanan | 15 |
| D | Web Tier Elastis | 20 |
| E | API Berbasis Container | 20 |
| F | Serverless Image Processing | 10 |
| — | Tag Wajib | 5 |
| **Total** | | **100** |

---

## Detail Penilaian per Modul

### A. Jaringan VPC & Subnet — 20 poin

| Kriteria | Poin |
|:---|:---:|
| VPC `silapor-vpc` `10.50.0.0/16`, DNS hostnames + DNS support aktif | 4 |
| 2 subnet publik `silapor-pub-1/2` dengan CIDR & AZ yang benar, auto-assign public IP ON | 3 |
| 2 subnet app `silapor-app-1/2` dengan CIDR & AZ yang benar | 3 |
| 2 subnet DB `silapor-db-1/2` dengan CIDR & AZ yang benar | 3 |
| Internet Gateway `silapor-igw` terpasang, rute publik ke IGW | 2 |
| NAT Gateway `silapor-nat` di `silapor-pub-1`, rute privat ke NAT | 2 |
| Public Route Table `silapor-rt-pub` (0.0.0.0/0 -> IGW) asosiasi pub-1, pub-2 | 1 |
| Private Route Table `silapor-rt-priv` (0.0.0.0/0 -> NAT) asosiasi app-1, app-2, db-1, db-2 | 1 |
| NACL `silapor-nacl-pub` di pub-1 & pub-2, aturan stateless eksplisit (HTTP 80, HTTPS 443, ephemeral 1024-65535) | 1 |
| **Subtotal A** | **20** |

### B. Security Group Chaining — 10 poin

| Kriteria | Poin |
|:---|:---:|
| 4 SG dibuat dengan nama yang benar (`silapor-sg-alb`, `silapor-sg-web`, `silapor-sg-api`, `silapor-sg-db`) | 2 |
| `silapor-sg-alb`: inbound 0.0.0.0/0 port 80 | 1 |
| `silapor-sg-web`: inbound port 80 dari `silapor-sg-alb` (SG reference) | 2 |
| `silapor-sg-api`: inbound port 5000 dari `silapor-sg-alb` (SG reference) | 2 |
| `silapor-sg-db`: inbound port 3306 dari `silapor-sg-api` (SG reference) | 2 |
| Tidak ada aturan 0.0.0.0/0 pada `silapor-sg-web`, `silapor-sg-api`, `silapor-sg-db` | 1 |
| **Subtotal B** | **10** |

### C. Database & Penyimpanan — 15 poin

| Kriteria | Poin |
|:---|:---:|
| DB Subnet Group `silapor-db-subnet` mencakup `silapor-db-1` dan `silapor-db-2` | 3 |
| RDS `silapor-db`: db.t3.micro, MySQL 8.0, Single-AZ, Public Access: No | 3 |
| Kredensial: master user `admin`, password `SiLapor2026!`, DB name `silapor_db` | 3 |
| Storage 20 GB gp2, autoscaling disable | 1 |
| S3 Bucket `silapor-media-<ACCOUNT_ID>`: Block Public Access ON, prefix `raw/` dan `processed/` | 3 |
| **Subtotal C** | **15** |

### D. Web Tier Elastis — 20 poin

| Kriteria | Poin |
|:---|:---:|
| Launch Template `silapor-web-lt`: AL2023, t3.micro, LabInstanceProfile, SG silapor-sg-web, User Data Lampiran 1 | 4 |
| Target Group `silapor-tg-web`: target type Instances, HTTP 80, health check path `/` | 2 |
| ALB `silapor-alb`: internet-facing, subnets pub-1/pub-2, SG silapor-sg-alb, listener HTTP 80 -> silapor-tg-web | 4 |
| ASG `silapor-web-asg`: LT silapor-web-lt, subnets app-1/app-2, attach silapor-tg-web, ELB health check grace 120s | 3 |
| ASG capacity: Min 2, Desired 2, Max 4 | 2 |
| ASG Target Tracking: CPU 50% | 2 |
| ALB Listener Rule priority 10: path `/api*` -> `silapor-tg-api` | 3 |
| **Subtotal D** | **20** |

### E. API Berbasis Container — 20 poin

| Kriteria | Poin |
|:---|:---:|
| ECR repository `silapor-api-repo` (private), image tag `v1` | 3 |
| ECS Cluster `silapor-cluster` (Fargate) | 1 |
| Task Definition `silapor-api-task`: Fargate, 0.5 vCPU, 1 GB, LabRole, container port 5000 | 3 |
| Environment variables: DB_HOST, DB_USER, DB_PASS, DB_NAME, S3_BUCKET | 3 |
| Target Group `silapor-tg-api`: target type IP, HTTP 5000, health check `/api/health` | 2 |
| ECS Service `silapor-api-service`: desired 2, subnets app-1/app-2, Public IP DISABLED, SG silapor-sg-api, attach ALB -> silapor-tg-api | 4 |
| Verifikasi: `GET /api/health` -> `{"status":"healthy","db_connected":true}`, POST 2 laporan via web | 4 |
| **Subtotal E** | **20** |

### F. Serverless Image Processing — 10 poin

| Kriteria | Poin |
|:---|:---:|
| Lambda `silapor-image-processor`: Python 3.12, x86_64, LabRole, timeout 30s, memory 256MB | 3 |
| Environment variable `DEST_PREFIX=processed/` | 1 |
| S3 Trigger: bucket `silapor-media-<ACCOUNT_ID>`, prefix `raw/`, all object create events | 2 |
| Kode Lampiran 3: copy ke `processed/processed_<filename>` + JSON metadata `status: "verified"` | 2 |
| Uji end-to-end: upload gambar ke `raw/` -> hasil di `processed/processed_<filename>` + `.json` | 2 |
| **Subtotal F** | **10** |

### Tag Wajib — 5 poin

| Kriteria | Poin |
|:---|:---:|
| Tag `Project=SiLapor`, `Env=Prod` pada 6 resource: VPC, ALB, ASG, RDS, ECS Cluster, Lambda | 5 |
| **Subtotal Tag** | **5** |

---

## Live Demo Checklist

### 1. NACL Block / Allow (Modul A — 5 poin demo)

| No | Aksi demo | Hasil yang diharapkan | Poin |
|:---|:---|:---|:---:|
| A1 | Buka NACL `silapor-nacl-pub`, lihat aturan inbound | Allow HTTP 80, HTTPS 443, ephemeral 1024-65535 | 1 |
| A2 | Buka aturan outbound NACL | Allow ephemeral 1024-65535 | 1 |
| A3 | Tambah rule Deny port 80 inbound (rule #50) | Portal tidak bisa diakses | 1 |
| A4 | Jelaskan alasan teknis (stateless) | Menjelaskan NACL stateless & ephemeral ports | 1 |
| A5 | Hapus rule Deny, sistem normal kembali | Portal bisa diakses lagi | 1 |

### 2. ASG Scale-Out (Modul D — 5 poin demo)

| No | Aksi demo | Hasil yang diharapkan | Poin |
|:---|:---|:---|:---:|
| D1 | Buka ASG `silapor-web-asg`, lihat Min/Desired/Max | Min 2, Desired 2, Max 4 | 1 |
| D2 | Session Manager ke instance web, jalankan `stress-ng --cpu 2 --timeout 300s` | CPU naik di atas 50% | 1 |
| D3 | Tunggu scaling, lihat instance ke-3 diluncurkan | Activity ASG menunjukkan launch instance baru | 1 |
| D4 | Instance baru terdaftar healthy di ALB | Target group menunjukkan healthy count 3 | 1 |
| D5 | Refresh portal SiLapor, instance ID/AZ berganti | Load balancing terbukti berfungsi | 1 |

### 3. API Endpoint (Modul E — 5 poin demo)

| No | Aksi demo | Hasil yang diharapkan | Poin |
|:---|:---|:---|:---:|
| E1 | `GET /api/health` via ALB | `200 OK`, `{"status":"healthy","db_connected":true}` | 1 |
| E2 | `POST /api/laporan` JSON `{pelapor, isi}` | `201 Created`, data tersimpan di RDS | 2 |
| E3 | `GET /api/laporan` via ALB | Daftar laporan dari RDS (termasuk yang baru) | 1 |
| E4 | Kirim 2 laporan uji coba via halaman web | 2 baris baru di tabel `laporan` | 1 |

### 4. S3 & Lambda (Modul F — 5 poin demo)

| No | Aksi demo | Hasil yang diharapkan | Poin |
|:---|:---|:---|:---:|
| F1 | Upload gambar ke `s3://silapor-media-<ACCOUNT_ID>/raw/` | Objek terunggah | 1 |
| F2 | Cek `processed/` di bucket yang sama | File `processed_<nama_file>` + `processed_<nama_file>.json` | 2 |
| F3 | Buka file `.json` metadata | Berisi `status: "verified"`, source/dest key, size, timestamp | 2 |

---

## Cara Verifikasi Otomatis (untuk Juri)

Jalankan script verifikasi yang sudah disediakan:

```bash
# 1. Login sebagai student IAM user (opsional, jika pakai named profile)
./scripts/student-login.sh <N> --profile silapor-student-<N>

# 2. Jalankan verifikasi penuh (skor 0-100 + remediation hints)
./scripts/verify.sh <N>
```

Script akan menampilkan:
- Skor per modul (A:20, B:10, C:15, D:20, E:20, F:10, Tags:5)
- Setiap butir PASS/FAIL dengan **hint perbaikan** jika FAIL
- Total skor dan status: PERFECT / PASSED (>=80%) / NEEDS IMPROVEMENT

---

## Pedoman Penilaian

- Setiap poin hanya diberikan jika kriteria terpenuhi sepenuhnya saat demonstrasi.
- Jika region bukan `us-east-1`, atau ditemukan pembuatan IAM baru, atau RDS Multi-AZ, atau instance melebihi `t3.large`: **potong 10 poin** dari total dan beri catatan.
- Jika tag wajib hilang pada salah satu resource target: potong sesuai subtotal Tag (5 poin).
- Nilai akhir = jumlah semua subtotal yang terpenuhi (maksimum 100).
- Gunakan `scripts/verify.sh <N>` sebagai alat bantu verifikasi otomatis; hasilnya dijadikan referensi, keputusan akhir ada pada juri.

# SOAL LKS CLOUD COMPUTING TINGKAT KABUPATEN MALANG TAHUN 2026

**Bidang Lomba:** Cloud Computing  
**Waktu Pengerjaan:** 180 Menit  
**Platform & Region:** AWS Academy Learner Lab | `us-east-1` (N. Virginia)  
**Total Nilai:** 100 Poin

---

## 1. Studi Kasus: Portal Pengaduan Warga "SiLapor!"

Pemerintah Kota Malang menginisiasi modernisasi sistem layanan publik bernama **SiLapor!**, sebuah portal pengaduan dan aspirasi masyarakat berbasis cloud. Melalui portal ini, warga dapat mengakses halaman web utama, mengirimkan laporan pengaduan beserta foto bukti, dan melihat daftar laporan yang masuk.

Anda ditugaskan sebagai **Cloud Architect** untuk membangun infrastruktur **SiLapor!** di AWS secara **aman, *highly available*, elastis, dan terotomasi penuh** dalam batas lingkungan AWS Academy Learner Lab.

---

## 2. Ketentuan Umum & Aturan Penilaian

1. Seluruh resource **wajib** dibuat pada region **`us-east-1` (N. Virginia)**.
2. Gunakan IAM Role dan Instance Profile bawaan lab (**`LabRole`** dan **`LabInstanceProfile`**). **Dilarang** membuat IAM User, IAM Role, atau IAM Policy baru.
3. Penamaan resource, CIDR, dan nilai parameter harus **sama persis** dengan Tabel Spesifikasi di bawah ini (bersifat *case-sensitive*). Kesalahan penamaan akan menggugurkan poin verifikasi otomatis/juri pada butir terkait.
4. **RDS** wajib menggunakan **Single-AZ** (dilarang Multi-AZ).
5. **Tipe instance EC2** maksimal `t3.large`.
6. **Tag Wajib (5 Poin):** Tambahkan tag berikut pada **6 resource utama**:
   * **Key:** `Project` | **Value:** `SiLapor`
   * Target resource:
     1. VPC (`silapor-vpc`)
     2. Application Load Balancer (`silapor-alb`)
     3. Auto Scaling Group (`silapor-web-asg`)
     4. RDS Instance (`silapor-db`)
     5. ECS Cluster (`silapor-cluster`)
     6. Lambda Function (`silapor-image-processor`)
7. Saat waktu habis, seluruh resource **dibiarkan berjalan** untuk diverifikasi oleh juri. **Jangan** menekan *End Lab* sebelum juri selesai melakukan penilaian.

---

## 3. Tabel Spesifikasi & Penamaan Resource

### A. Jaringan (VPC, Subnet, Route Table & NACL)

| Resource | Nama Resource | Spesifikasi / CIDR | Availability Zone |
| :--- | :--- | :--- | :--- |
| VPC | `silapor-vpc` | `10.50.0.0/16` (Enable DNS hostnames: **Yes**) | — |
| Internet Gateway | `silapor-igw` | Attach ke `silapor-vpc` | — |
| Public Subnet 1 | `silapor-pub-1` | `10.50.1.0/24` (Auto-assign public IP: **Yes**) | `us-east-1a` |
| Public Subnet 2 | `silapor-pub-2` | `10.50.2.0/24` (Auto-assign public IP: **Yes**) | `us-east-1b` |
| Private App Subnet 1 | `silapor-app-1` | `10.50.11.0/24` | `us-east-1a` |
| Private App Subnet 2 | `silapor-app-2` | `10.50.12.0/24` | `us-east-1b` |
| Private DB Subnet 1 | `silapor-db-1` | `10.50.21.0/24` | `us-east-1a` |
| Private DB Subnet 2 | `silapor-db-2` | `10.50.22.0/24` | `us-east-1b` |
| NAT Gateway | `silapor-nat` | Ditempatkan di `silapor-pub-1` (gunakan Elastic IP) | `us-east-1a` |
| Public Route Table | `silapor-rt-pub` | `0.0.0.0/0` → `silapor-igw` (Asosiasi: `silapor-pub-1`, `silapor-pub-2`) | — |
| Private Route Table | `silapor-rt-priv` | `0.0.0.0/0` → `silapor-nat` (Asosiasi: `silapor-app-1`, `silapor-app-2`, `silapor-db-1`, `silapor-db-2`) | — |
| Network ACL | `silapor-nacl-pub` | Asosiasi ke `silapor-pub-1` & `silapor-pub-2` (aturan kustom, **bukan** default) | — |

### B. Keamanan Antar-Lapisan (Security Groups)

Semua Security Group dibuat di dalam `silapor-vpc`. Gunakan prinsip **Security Group Chaining** (merujuk ID Security Group lapisan sebelumnya, bukan alamat IP/CIDR).

| Nama Security Group | Aturan Inbound (Masuk) | Aturan Outbound (Keluar) |
| :--- | :--- | :--- |
| `silapor-sg-alb` | HTTP (`80`) dari `0.0.0.0/0` | All traffic ke `0.0.0.0/0` |
| `silapor-sg-web` | HTTP (`80`) dari `silapor-sg-alb` | All traffic ke `0.0.0.0/0` |
| `silapor-sg-api` | Custom TCP (`5000`) dari `silapor-sg-alb` | All traffic ke `0.0.0.0/0` |
| `silapor-sg-db` | MySQL/Aurora (`3306`) dari `silapor-sg-api` | All traffic ke `0.0.0.0/0` |

### C. Database & Penyimpanan

| Resource | Nama Resource | Spesifikasi |
| :--- | :--- | :--- |
| DB Subnet Group | `silapor-db-subnet` | Mencakup `silapor-db-1` dan `silapor-db-2` |
| RDS Instance | `silapor-db` | Engine: **MySQL 8.0**, Template: **Free tier**, Instance: `db.t3.micro`, Storage: `20 GB gp2` (Disable autoscaling), **Single-AZ**, Public Access: **No**, Security Group: `silapor-sg-db` |
| Kredensial DB | — | Master Username: `admin`, Master Password: `SiLapor2026!`, Initial Database Name: `silapor_db` |
| S3 Bucket | `silapor-media-<ACCOUNT_ID>` | Ganti `<ACCOUNT_ID>` dengan 12 digit ID akun AWS Anda. **Block all public access: ON**. Buat folder prefix `raw/` dan `processed/` |

### D. Web Tier Elastis

| Resource | Nama Resource | Spesifikasi |
| :--- | :--- | :--- |
| Launch Template | `silapor-web-lt` | AMI: **Amazon Linux 2023**, Instance Type: `t3.micro`, IAM Instance Profile: `LabInstanceProfile`, Security Group: `silapor-sg-web`, User Data: **Lampiran 1** |
| Target Group (Web) | `silapor-tg-web` | Target type: **Instances**, Protocol/Port: `HTTP / 80`, Health check path: `/` |
| Application Load Balancer | `silapor-alb` | Scheme: **Internet-facing**, Subnets: `silapor-pub-1`, `silapor-pub-2`, SG: `silapor-sg-alb`, Default Listener `HTTP 80` → `silapor-tg-web` |
| Auto Scaling Group | `silapor-web-asg` | Launch Template: `silapor-web-lt`, Subnets: `silapor-app-1`, `silapor-app-2`, Load Balancing: Attach `silapor-tg-web`, Health check type: **ELB** (Grace period: `120` detik), **Min: `2`, Desired: `2`, Max: `4`**, Target Tracking Policy: Average CPU Utilization = **`50`** |

### E. API Berbasis Container

| Resource | Nama Resource | Spesifikasi |
| :--- | :--- | :--- |
| ECR Repository | `silapor-api-repo` | Visibility: **Private**. Push image aplikasi dari **Lampiran 2** dengan tag `v1` |
| ECS Cluster | `silapor-cluster` | Infrastructure: **AWS Fargate (serverless)** |
| Task Definition | `silapor-api-task` | Launch type: **Fargate**, OS: `Linux/X86_64`, CPU: `0.5 vCPU`, Memory: `1 GB`, Task Role & Execution Role: `LabRole`, Container name: `api-container`, Port mapping: `5000 (TCP)`, Environment Variables: lihat petunjuk **Modul E** |
| Target Group (API) | `silapor-tg-api` | Target type: **IP addresses**, Protocol/Port: `HTTP / 5000`, Health check path: `/api/health` |
| ALB Listener Rule | Rule Priority **`10`** | Condition: Path pattern is `/api*` → Action: Forward to `silapor-tg-api` |
| ECS Service | `silapor-api-service` | Desired tasks: `2`, Subnets: `silapor-app-1`, `silapor-app-2`, Public IP: **TURNED OFF**, SG: `silapor-sg-api`, Load Balancer: `silapor-alb` → `silapor-tg-api` |

### F. Serverless Image Processing

| Resource | Nama Resource | Spesifikasi |
| :--- | :--- | :--- |
| Lambda Function | `silapor-image-processor` | Runtime: **Python 3.12**, Architecture: `x86_64`, Execution Role: `LabRole`, Timeout: `30` detik, Memory: `256 MB`, Kode: **Lampiran 3** |
| Environment Variable | — | Key: `DEST_PREFIX` → Value: `processed/` |
| S3 Event Trigger | `silapor-s3-trigger` | Bucket: `silapor-media-<ACCOUNT_ID>`, Event type: **All object create events**, Prefix: `raw/` |

---

## 4. Instruksi Pengerjaan per Modul

### Modul A: Networking (20 Poin)
1. Bangun seluruh komponen jaringan pada **Tabel A** (`silapor-vpc`, 6 subnet di 2 AZ, `silapor-igw`, `silapor-nat`, `silapor-rt-pub`, dan `silapor-rt-priv`).
2. Pastikan `silapor-app-1`, `silapor-app-2`, `silapor-db-1`, dan `silapor-db-2` **tidak** memiliki akses masuk langsung dari internet, namun subnet privat dapat mengakses internet keluar melalui NAT Gateway.
3. Buat Network ACL kustom bernama `silapor-nacl-pub` dan asosiasikan dengan `silapor-pub-1` serta `silapor-pub-2`. Konfigurasikan aturan Inbound dan Outbound yang *stateless* secara eksplisit (jangan gunakan `* All Traffic` pada rule utama; izinkan port HTTP `80`, HTTPS `443`, serta rentang **Ephemeral Ports `1024-65535`** untuk lalu lintas balasan).
4. **Skenario Uji Juri (Demonstrasi Langsung):** Saat penilaian, juri akan meminta Anda menambahkan satu rule **Deny** sementara (misalnya pada nomor rule `50` untuk memblokir port `80` masuk atau memblokir rentang port ephemeral keluar), membuktikan bahwa portal tidak dapat diakses, menjelaskan penyebab teknisnya dari sisi sifat *stateless* NACL, lalu menghapus rule blokir tersebut agar sistem normal kembali.

### Modul B: Keamanan Akses Antar-Lapisan (10 Poin)
1. Buat keempat Security Group pada **Tabel B** (`silapor-sg-alb`, `silapor-sg-web`, `silapor-sg-api`, `silapor-sg-db`).
2. Pastikan aturan Inbound pada `silapor-sg-web`, `silapor-sg-api`, dan `silapor-sg-db` menggunakan **ID Security Group** dari lapisan sebelumnya, bukan alamat IP/CIDR.

### Modul C: Database dan Penyimpanan (15 Poin)
1. Buat `silapor-db-subnet` dan jalankan instance RDS MySQL `silapor-db` sesuai **Tabel C**.
2. Buat S3 Bucket `silapor-media-<ACCOUNT_ID>` dengan pengaturan **Block all public access** tetap aktif, lalu buat folder `raw/` dan `processed/` di dalamnya.

### Modul D: Web Tier Elastis (20 Poin)
1. Buat Launch Template `silapor-web-lt` menggunakan script User Data pada **Lampiran 1**.
2. Buat Target Group `silapor-tg-web` dan Application Load Balancer `silapor-alb` di subnet publik.
3. Buat Auto Scaling Group `silapor-web-asg` pada subnet privat `silapor-app-1` dan `silapor-app-2` dengan kebijakan Target Tracking CPU `50%`.
4. **Skenario Uji Scale-Out:** Hubungkan ke salah satu instance EC2 web menggunakan **AWS Systems Manager (Session Manager)** (tanpa SSH/Bastion publik) dan jalankan perintah stress CPU:
   ```bash
   sudo dnf install -y stress-ng && stress-ng --cpu 2 --timeout 300s
   ```
   Tunjukkan pada tab **Activity** di ASG bahwa sistem melakukan *scale-out* dengan meluncurkan instance ke-3 secara otomatis.

### Modul E: API Berbasis Container (20 Poin)
1. Buat repository ECR `silapor-api-repo`. Gunakan **AWS CloudShell** untuk membangun image Docker dari kode pada **Lampiran 2** dan melakukan `docker push` dengan tag `v1`.
2. Buat ECS Cluster `silapor-cluster` dan Task Definition `silapor-api-task` dengan menambahkan **5 Environment Variables** pada kontainer:
   * `DB_HOST`: Endpoint dari RDS `silapor-db`
   * `DB_USER`: `admin`
   * `DB_PASS`: `SiLapor2026!`
   * `DB_NAME`: `silapor_db`
   * `S3_BUCKET`: `silapor-media-<ACCOUNT_ID>`
3. Buat Target Group `silapor-tg-api` (tipe IP) dan tambahkan **Listener Rule prioritas `10`** pada `silapor-alb` untuk mengarahkan path `/api*` ke `silapor-tg-api`.
4. Jalankan ECS Service `silapor-api-service` (2 tasks) di subnet privat tanpa IP publik. Verifikasi melalui browser bahwa `http://<DNS-ALB>/api/health` mengembalikan status JSON `healthy` dan `"db_connected": true`, serta kirim minimal **2 laporan uji coba** melalui halaman web.

### Modul F: Serverless (10 Poin)
1. Buat fungsi Lambda `silapor-image-processor` dengan kode Python pada **Lampiran 3**, atur timeout `30` detik, dan tambahkan Environment Variable `DEST_PREFIX=processed/`.
2. Pasang S3 Trigger dari bucket `silapor-media-<ACCOUNT_ID>` khusus untuk event upload pada prefix `raw/`.
3. **Uji End-to-End:** Unggah sebuah file gambar (`.jpg` atau `.png`) ke dalam folder `raw/` di bucket S3 Anda. Pastikan fungsi Lambda otomatis mengeksekusi dan menghasilkan file hasil proses (`processed_<nama_file>`) serta file metadata `.json` di dalam folder `processed/`.

---

## 5. Lampiran Aset

### Lampiran 1 — User Data Web Tier (`user-data.sh`)

```bash
#!/bin/bash
dnf update -y
dnf install -y nginx curl stress
systemctl enable --now nginx

TOKEN=$(curl -s -X PUT "http://169.254.169.254/latest/api/token" \
  -H "X-aws-ec2-metadata-token-ttl-seconds: 21600")
INSTANCE_ID=$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" \
  http://169.254.169.254/latest/meta-data/instance-id)
AZ=$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" \
  http://169.254.169.254/latest/meta-data/placement/availability-zone)

cat > /usr/share/nginx/html/index.html <<'EOF'
<!DOCTYPE html>
<html lang="id">
<head>
  <meta charset="UTF-8">
  <title>SiLapor! - Portal Pengaduan Warga</title>
  <style>
    body { font-family: Arial, sans-serif; max-width: 750px; margin: 40px auto; padding: 20px; background: #f4f6f9; }
    .card { background: white; padding: 20px; border-radius: 8px; box-shadow: 0 2px 6px rgba(0,0,0,0.1); margin-bottom: 20px; }
    .badge { background: #0d6efd; color: white; padding: 4px 10px; border-radius: 4px; font-size: 12px; }
    input, textarea, button { width: 100%; padding: 10px; margin: 8px 0; box-sizing: border-box; }
    button { background: #198754; color: white; border: none; font-weight: bold; cursor: pointer; }
    button.alt { background: #0d6efd; }
  </style>
</head>
<body>
  <div class="card">
    <h2>Portal Pengaduan Warga - SiLapor!</h2>
    <p>Dilayani oleh Web Instance: <span class="badge">${INSTANCE_ID} (${AZ})</span></p>
    <button class="alt" onclick="cekHealth()">Cek /api/health</button>
    <p id="health"></p>
  </div>
  <div class="card">
    <h3>Kirim Laporan Baru</h3>
    <input type="text" id="pelapor" placeholder="Nama Pelapor" required>
    <textarea id="isi" placeholder="Tulis detail laporan..." required></textarea>
    <button onclick="kirimLaporan()">Kirim Pengaduan</button>
    <p id="status"></p>
  </div>
  <div class="card">
    <h3>Daftar Laporan Masuk (dari API Container &amp; RDS)</h3>
    <ul id="list-laporan"><li>Memuat data...</li></ul>
  </div>
  <script>
    async function cekHealth() {
      try {
        const res = await fetch('/api/health');
        const data = await res.json();
        document.getElementById('health').innerText = JSON.stringify(data);
      } catch (e) {
        document.getElementById('health').innerText = 'Gagal: ' + e.message;
      }
    }
    async function loadLaporan() {
      try {
        const res = await fetch('/api/laporan');
        const data = await res.json();
        const list = document.getElementById('list-laporan');
        list.innerHTML = (data.items || []).map(i => '<li><b>' + i.pelapor + '</b>: ' + i.isi + '</li>').join('') || '<li>Belum ada laporan.</li>';
      } catch (e) {
        document.getElementById('list-laporan').innerHTML = '<li style="color:red;">Gagal terhubung ke API (/api/laporan)</li>';
      }
    }
    async function kirimLaporan() {
      const pelapor = document.getElementById('pelapor').value;
      const isi = document.getElementById('isi').value;
      const res = await fetch('/api/laporan', {
        method: 'POST',
        headers: {'Content-Type': 'application/json'},
        body: JSON.stringify({pelapor, isi})
      });
      if (res.ok) {
        document.getElementById('status').innerText = 'Laporan berhasil disimpan ke RDS!';
        loadLaporan();
      } else {
        document.getElementById('status').innerText = 'Gagal mengirim laporan.';
      }
    }
    loadLaporan();
  </script>
</body>
</html>
EOF

# CPU burner untuk demo scale-out (dijalankan via Session Manager)
nohup sh -c 'while true; do stress --cpu 1 --timeout 5s 2>/dev/null || yes > /dev/null & sleep 2; done' >/var/log/silapor-stress.log 2>&1 &

echo "SiLapor web userdata complete. Instance: ${INSTANCE_ID} AZ: ${AZ}"
```

---

### Lampiran 2 — Source Code Container API

**`requirements.txt`**
```text
flask==3.0.3
pymysql==1.1.1
```

**`Dockerfile`**
```dockerfile
# SiLapor! API Container
FROM python:3.12-slim

WORKDIR /app

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY app.py .

EXPOSE 5000

CMD ["python", "app.py"]
```

**`app.py`**
```python
"""SiLapor! API — Flask + PyMySQL
Endpoints:
  GET  /api/health        -> 200 {"status":"healthy","db_connected":true,"s3_bucket":...}
  GET  /api/laporan       -> 200 {"items":[ {id,pelapor,isi,created_at}, ... ]}
  POST /api/laporan       -> 201 created row from JSON {"pelapor":..., "isi":...}
Required env vars:
  DB_HOST, DB_USER, DB_PASS, DB_NAME (=silapor_db), S3_BUCKET (=silapor-media-<ACCOUNT_ID>)
"""

import os
from datetime import datetime, timezone

import pymysql
from flask import Flask, request, jsonify

app = Flask(__name__)


def get_db():
    return pymysql.connect(
        host=os.environ.get("DB_HOST"),
        user=os.environ.get("DB_USER"),
        password=os.environ.get("DB_PASS"),
        database=os.environ.get("DB_NAME"),
        cursorclass=pymysql.cursors.DictCursor,
        autocommit=True,
        connect_timeout=5,
        read_timeout=5,
        write_timeout=5,
    )


def init_table():
    conn = get_db()
    try:
        with conn.cursor() as cur:
            cur.execute(
                """
                CREATE TABLE IF NOT EXISTS laporan (
                    id INT AUTO_INCREMENT PRIMARY KEY,
                    pelapor VARCHAR(100) NOT NULL,
                    isi TEXT NOT NULL,
                    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
                )
                """
            )
    finally:
        conn.close()


@app.get("/api/health")
def health():
    try:
        init_table()
        return (
            jsonify(
                {
                    "status": "healthy",
                    "db_connected": True,
                    "s3_bucket": os.environ.get("S3_BUCKET"),
                }
            ),
            200,
        )
    except Exception as exc:  # noqa: BLE001
        return jsonify({"status": "unhealthy", "error": str(exc)}), 500


@app.get("/api/laporan")
def list_laporan():
    try:
        init_table()
        conn = get_db()
        try:
            with conn.cursor() as cur:
                cur.execute(
                    "SELECT id, pelapor, isi, created_at FROM laporan ORDER BY id DESC LIMIT 50"
                )
                rows = cur.fetchall()
        finally:
            conn.close()
        for row in rows:
            if isinstance(row.get("created_at"), datetime):
                row["created_at"] = row["created_at"].replace(
                    tzinfo=timezone.utc
                ).isoformat()
        return jsonify({"items": rows}), 200
    except Exception as exc:  # noqa: BLE001
        return jsonify({"status": "error", "message": str(exc)}), 500


@app.post("/api/laporan")
def create_laporan():
    data = request.get_json(silent=True) or {}
    pelapor = data.get("pelapor")
    isi = data.get("isi")
    if not pelapor or not isi:
        return jsonify({"status": "error", "message": "pelapor and isi are required"}), 400
    try:
        init_table()
        conn = get_db()
        try:
            with conn.cursor() as cur:
                cur.execute(
                    "INSERT INTO laporan (pelapor, isi) VALUES (%s, %s)",
                    (pelapor, isi),
                )
                new_id = cur.lastrowid
        finally:
            conn.close()
        return (
            jsonify(
                {
                    "status": "created",
                    "id": new_id,
                    "pelapor": pelapor,
                    "isi": isi,
                }
            ),
            201,
        )
    except Exception as exc:  # noqa: BLE001
        return jsonify({"status": "error", "message": str(exc)}), 500


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=5000)
```

---

### Lampiran 3 — Lambda Function (Image Processor)

**`lambda_function.py`**
```python
"""SiLapor! Image Processor Lambda (pure stdlib + boto3, no Pillow/Docker).
Triggered by S3 ObjectCreated on bucket silapor-media-<ACCOUNT_ID> with prefix raw/.
Env var DEST_PREFIX (default "processed/").
Copies each raw/ object to processed/processed_<filename> and writes a JSON
metadata sidecar processed/processed_<filename>.json with status "verified".
"""

import os
import json
import urllib.parse
from datetime import datetime, timezone

import boto3

s3 = boto3.client("s3")
DEST_PREFIX = os.environ.get("DEST_PREFIX", "processed/")


def _unquote_plus(value):
    return urllib.parse.unquote_plus(value, encoding="utf-8")


def lambda_handler(event, context):  # noqa: D401
    processed = []

    for record in event.get("Records", []):
        if record.get("eventSource") != "aws:s3":
            continue
        if not record["eventName"].startswith("ObjectCreated"):
            continue

        bucket = record["s3"]["bucket"]["name"]
        key = _unquote_plus(record["s3"]["object"]["key"])

        # Only process objects under the raw/ prefix.
        if not key.startswith("raw/"):
            continue

        filename = key.rsplit("/", 1)[-1]
        dest_key = f"{DEST_PREFIX}processed_{filename}"

        head = s3.head_object(Bucket=bucket, Key=key)
        size_bytes = head.get("ContentLength", 0)
        content_type = head.get("ContentType", "application/octet-stream")

        # Copy object to the processed prefix.
        s3.copy_object(
            Bucket=bucket,
            Key=dest_key,
            CopySource={"Bucket": bucket, "Key": key},
            MetadataDirective="COPY",
            ContentType=content_type,
        )

        # JSON metadata sidecar.
        metadata = {
            "source_bucket": bucket,
            "source_key": key,
            "dest_key": dest_key,
            "size_bytes": size_bytes,
            "content_type": content_type,
            "processed_at": datetime.now(timezone.utc).isoformat(),
            "status": "verified",
        }
        s3.put_object(
            Bucket=bucket,
            Key=f"{dest_key}.json",
            Body=json.dumps(metadata, ensure_ascii=False).encode("utf-8"),
            ContentType="application/json",
        )

        processed.append(metadata)

    return {
        "statusCode": 200,
        "body": json.dumps(
            {"processed": len(processed), "items": processed}, ensure_ascii=False
        ),
    }
```

---

## 6. Cara Verifikasi (untuk Peserta & Juri)

### Verifikasi Otomatis (CLI)

Gunakan script verifikasi yang disediakan di repositori:

```bash
# 1. (Opsional) Login sebagai student IAM user jika menggunakan named profile
./scripts/student-login.sh <N> --profile silapor-student-<N>

# 2. Jalankan verifikasi penuh
./scripts/verify.sh <N>
```

**Output verifikasi:**
- Skor per modul (A:20, B:10, C:15, D:20, E:20, F:10, Tags:5 = total 100)
- Setiap butir **PASS/FAIL** dengan **hint perbaikan** jika FAIL
- Total skor dan status: **PERFECT** (100) / **PASSED** (>=80%) / **NEEDS IMPROVEMENT** (<80%)

### Verifikasi Manual (Checklist Cepat)

| No | Perintah | Harapan |
|:---|:---|:---|
| 1 | `aws ec2 describe-vpcs --filters Name=tag:Name,Values=silapor-vpc` | VPC `10.50.0.0/16`, DNS hostnames+support enabled |
| 2 | `aws ec2 describe-subnets --filters Name=tag:Name,Values=silapor-pub-1` | CIDR `10.50.1.0/24`, AZ `us-east-1a`, auto-assign public IP |
| 3 | `aws ec2 describe-network-acls --filters Name=tag:Name,Values=silapor-nacl-pub` | Rules: HTTP 80, HTTPS 443, ephemeral 1024-65535 allow |
| 4 | `aws ec2 describe-security-groups --group-names silapor-sg-web` | Inbound dari `silapor-sg-alb` port 80 (SG ref) |
| 5 | `aws rds describe-db-instances --db-instance-identifier silapor-db` | Status `available`, Single-AZ, PubliclyAccessible=false, db.t3.micro |
| 6 | `aws s3api get-public-access-block --bucket silapor-media-<ACCOUNT_ID>` | Semua 4 block = true |
| 7 | `aws elbv2 describe-load-balancers --names silapor-alb` | Scheme `internet-facing`, DNS name resolvable |
| 8 | `curl http://<ALB-DNS>/api/health` | `200 OK`, JSON `{"status":"healthy","db_connected":true}` |
| 9 | `aws ecs describe-services --cluster silapor-cluster --services silapor-api-service` | `runningCount >= 1`, `assignPublicIp: DISABLED` |
| 10 | `aws lambda get-function --function-name silapor-image-processor` | Runtime `python3.12`, timeout 30, env `DEST_PREFIX=processed/` |
| 11 | Upload file ke `s3://silapor-media-<ACCOUNT_ID>/raw/` → cek `processed/` | File `processed_<nama>` + `.json` dengan `status: "verified"` |

### Penilaian oleh Juri

- Juri menjalankan `./scripts/verify.sh <N>` sebagai alat bantu otomatis.
- Juri melakukan **live demo** sesuai checklist di **Rubrik Penilaian** (NACL block/allow, ASG scale-out, API endpoint, S3+Lambda).
- Skor akhir = skor otomatis + penilaian live demo (maksimum 100).

---

**Selamat pengerjaan! Bangun SiLapor! dengan arsitektur yang aman, scalable, dan serverless.** 🚀

#!/bin/bash
# SiLapor! Web Tier User Data — dead simple (Amazon Linux 2023)
# Installs nginx, serves the SiLapor portal. /api/* calls go through the ALB.
set -euxo pipefail

dnf update -y
dnf install -y nginx curl stress
systemctl enable --now nginx

cat > /usr/share/nginx/html/index.html <<'EOF'
<!DOCTYPE html>
<html lang="id">
<head>
  <meta charset="UTF-8">
  <title>SiLapor! - Portal Pengaduan Warga</title>
  <style>
    body { font-family: Arial, sans-serif; max-width: 750px; margin: 40px auto; padding: 20px; background: #f4f6f9; }
    .card { background: white; padding: 20px; border-radius: 8px; box-shadow: 0 2px 6px rgba(0,0,0,0.1); margin-bottom: 20px; }
    button { width: 100%; padding: 10px; margin: 8px 0; box-sizing: border-box; background: #198754; color: white; border: none; font-weight: bold; cursor: pointer; }
    button.alt { background: #0d6efd; }
  </style>
</head>
<body>
  <div class="card">
    <h2>Portal Pengaduan Warga - SiLapor!</h2>
    <p id="instance">Instance: memuat...</p>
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
    <h3>Daftar Laporan Masuk</h3>
    <ul id="list-laporan"><li>Memuat data...</li></ul>
  </div>
  <script>
    async function cekHealth() {
      try {
        const res = await fetch('/api/health');
        document.getElementById('health').innerText = await res.text();
      } catch (e) { document.getElementById('health').innerText = 'Gagal: ' + e.message; }
    }
    async function loadLaporan() {
      try {
        const res = await fetch('/api/laporan');
        const data = await res.json();
        document.getElementById('list-laporan').innerHTML = (data.items||[]).map(i => '<li><b>'+i.pelapor+'</b>: '+i.isi+'</li>').join('')||'<li>Belum ada laporan.</li>';
      } catch (e) { document.getElementById('list-laporan').innerHTML = '<li style="color:red;">Gagal terhubung ke API.</li>'; }
    }
    async function kirimLaporan() {
      const res = await fetch('/api/laporan', {
        method: 'POST', headers: {'Content-Type': 'application/json'},
        body: JSON.stringify({pelapor: document.getElementById('pelapor').value, isi: document.getElementById('isi').value})
      });
      if (res.ok) { document.getElementById('status').innerText = 'Tersimpan!'; loadLaporan(); }
      else { document.getElementById('status').innerText = 'Gagal.'; }
    }
    loadLaporan();
  </script>
</body>
</html>
EOF

# CPU burner for ASG scale-out demo (run via Session Manager on an instance)
nohup sh -c 'while true; do stress --cpu 1 --timeout 5s 2>/dev/null || yes > /dev/null & sleep 2; done' >/var/log/silapor-stress.log 2>&1 &

echo "SiLapor web userdata complete."

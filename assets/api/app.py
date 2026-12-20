"""SiLapor! API — Flask + PyMySQL (+ Boto3 for S3 passthrough).

Endpoints (per Lampiran 2 of docs/soal-peserta.md):
  GET  /api/health        -> 200 {"status":"healthy","db_connected":true,"s3_bucket":...}
                            500 {"status":"unhealthy","error":...}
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

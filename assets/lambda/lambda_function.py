"""SiLapor! Image Processor Lambda (pure stdlib + boto3, no Pillow/Docker).

Per docs/soal-peserta.md Modul F / Lampiran 3:
  - Triggered by S3 ObjectCreated on bucket silapor-media-<ACCOUNT_ID> with prefix raw/.
  - Env var DEST_PREFIX (default "processed/").
  - Copies each raw/ object to processed/processed_<filename> and writes a JSON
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

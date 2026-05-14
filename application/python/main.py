import os
import time
from pathlib import Path

import boto3

endpoint = os.environ.get("AWS_ENDPOINT_URL", "http://localstack:4566")
region = os.environ.get("AWS_REGION", "us-east-1")
bucket = os.environ["BUCKET"]
prefix = os.environ.get("PREFIX", "processed/")
output_dir = Path(os.environ.get("OUTPUT_DIR", "/output"))
poll_seconds = int(os.environ.get("POLL_SECONDS", "5"))

output_dir.mkdir(parents=True, exist_ok=True)

s3 = boto3.client("s3", endpoint_url=endpoint, region_name=region)
seen: set[str] = set()

print(f"[py] polling s3://{bucket}/{prefix} -> {output_dir}", flush=True)

while True:
    try:
        resp = s3.list_objects_v2(Bucket=bucket, Prefix=prefix)
        for obj in resp.get("Contents", []) or []:
            key = obj["Key"]
            if key in seen:
                continue
            body = s3.get_object(Bucket=bucket, Key=key)["Body"].read()
            dst = output_dir / key
            dst.parent.mkdir(parents=True, exist_ok=True)
            dst.write_bytes(body)
            seen.add(key)
            print(f"[py] wrote {dst} ({len(body)} bytes)", flush=True)
    except Exception as e:
        print(f"[py] error: {e}", flush=True)
    time.sleep(poll_seconds)

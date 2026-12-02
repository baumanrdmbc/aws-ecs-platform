"""HTTP probe and one-time PostgreSQL login bootstrap for the release lab."""
import json
import logging
import os
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import boto3
import psycopg


def connect(*, bootstrap=False):
    host = os.environ["DB_HOST"]
    region = os.getenv("AWS_REGION", "us-east-2")
    options = dict(host=host, port=5432, dbname="platform", connect_timeout=4,
                   options="-c statement_timeout=4000", sslmode="verify-full",
                   sslrootcert="/etc/ssl/rds-bundle.pem")
    if bootstrap:
        value = boto3.client("secretsmanager", region_name=region).get_secret_value(
            SecretId=os.environ["ADMIN_SECRET"])
        secret = json.loads(value["SecretString"])
        return psycopg.connect(**options, user=secret["username"], password=secret["password"])
    user = "platform_probe"
    if os.getenv("LOCAL_POSTGRES_PASSWORD"):
        options.update(sslmode="disable")
        password = os.environ["LOCAL_POSTGRES_PASSWORD"]
    else:
        password = boto3.client("rds", region_name=region).generate_db_auth_token(
            DBHostname=host, Port=5432, DBUsername=user)
    return psycopg.connect(**options, user=user, password=password)


def bootstrap_login():
    with connect(bootstrap=True) as db:
        db.execute("""DO $$ BEGIN IF NOT EXISTS (
          SELECT 1 FROM pg_roles WHERE rolname = 'platform_probe'
        ) THEN CREATE ROLE platform_probe LOGIN; END IF; END $$""")
        db.execute("GRANT rds_iam TO platform_probe")
        db.execute("GRANT CONNECT ON DATABASE platform TO platform_probe")


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        status, fields = 200, {"release": os.getenv("RELEASE", "local")}
        if self.path not in ("/", "/health"):
            status = 404
        elif os.getenv("FAIL_HEALTH") == "1":
            status = 503
        elif self.path == "/":
            try:
                with connect() as db:
                    fields["database"] = db.execute("SELECT current_database()").fetchone()[0]
            except psycopg.Error as exc:
                logging.error("Database check failed (%s)", type(exc).__name__)
                status = 503
            except Exception as exc:
                logging.error("Credential or connection error (%s)", type(exc).__name__)
                status = 503
        body = json.dumps(fields).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


if __name__ == "__main__":
    if sys.argv[1:] == ["bootstrap"]:
        bootstrap_login()
    else:
        ThreadingHTTPServer(("0.0.0.0", 8080), Handler).serve_forever()

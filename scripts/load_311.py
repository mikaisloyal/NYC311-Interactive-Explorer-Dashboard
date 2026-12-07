"""Stream the downloaded records and the submission SQL to the local MySQL client."""
import argparse
import re
import shutil
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MYSQL = "/usr/local/mysql/bin/mysql"
BATCH_SIZE = 500
ESCAPES = {"t": "\t", "r": "\r", "n": "\n", "\\": "\\"}


def decode_field(field):
    if field == r"\N":
        return None
    return re.sub(r"\\(.)", lambda match: ESCAPES[match[1]], field)


def sql_value(value):
    if value is None:
        return "NULL"
    # Hex encoding keeps apostrophes, backslashes, and Unicode out of SQL syntax.
    return f"CONVERT(X'{value.encode('utf-8').hex()}' USING utf8mb4)"


def insert_batches(file, table, columns, rows):
    batch = []
    for row in rows:
        if len(row) != len(columns):
            raise ValueError(f"Expected {len(columns)} fields in {table}, got {len(row)}")
        batch.append("(" + ", ".join(map(sql_value, row)) + ")")
        if len(batch) == BATCH_SIZE:
            write_batch(file, table, columns, batch)
            batch.clear()
    if batch:
        write_batch(file, table, columns, batch)


def write_batch(file, table, columns, batch):
    file.write(f"INSERT INTO {table} ({', '.join(columns)}) VALUES\n")
    file.write(",\n".join(batch) + ";\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--export", type=Path, help="Write standalone SQL without running it")
    args = parser.parse_args()
    before, after = (ROOT / "nyc311_explorer.sql").read_text().split("-- IMPORT SAMPLE DATA")
    with tempfile.TemporaryFile(mode="w+", encoding="utf-8") as sql:
        sql.write(before)
        with (ROOT / "data/nyc311_2025_sample.tsv").open(encoding="utf-8") as sample:
            rows = ([decode_field(field) for field in line.rstrip("\n").split("\t")]
                    for line in sample)
            insert_batches(sql, "request_import", (
                "request_id", "created_at", "closed_at", "agency_code", "agency_name",
                "problem", "detail", "borough", "zip_code", "incident_address",
                "latitude", "longitude", "source_status",
            ), rows)
        sql.write(after)
        sql.seek(0)
        if args.export:
            with args.export.open("x", encoding="utf-8") as output:
                shutil.copyfileobj(sql, output)
            return
        subprocess.run([MYSQL, "--login-path=nyc311", "--default-character-set=utf8mb4"],
                       stdin=sql, check=True)


if __name__ == "__main__":
    main()

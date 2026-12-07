"""Download real service requests from the 15th of each month in 2025."""
import csv
import io
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from time import sleep
from urllib.error import URLError
from urllib.parse import urlencode
from urllib.request import urlopen

ENDPOINT = "https://data.cityofnewyork.us/resource/erm2-nwe9.csv"
FIELDS = (
    "unique_key", "created_date", "closed_date", "agency", "agency_name",
    "complaint_type", "descriptor", "borough", "incident_zip",
    "incident_address", "latitude", "longitude", "status",
)


def download(month):
    query = urlencode({
        "$select": ",".join(FIELDS),
        "$where": f"created_date >= '2025-{month:02}-15T00:00:00' "
                  f"AND created_date < '2025-{month:02}-16T00:00:00'",
        "$order": "created_date,unique_key",
        "$limit": 50000,
    })
    with urlopen(f"{ENDPOINT}?{query}", timeout=90) as response:
        rows = list(csv.DictReader(io.TextIOWrapper(response, encoding="utf-8-sig")))
    if not rows or len(rows) == 50000:
        raise RuntimeError(f"Unexpected row count for month {month}: {len(rows)}")
    return rows


def fetch(month):
    for attempt in range(3):
        try:
            return download(month)
        except (URLError, TimeoutError):
            if attempt == 2:
                raise
            sleep(2 ** attempt)


def mysql_field(value):
    if not value:
        return r"\N"
    return (value.replace("\\", "\\\\").replace("\t", r"\t")
            .replace("\r", r"\r").replace("\n", r"\n"))


def main():
    output = Path(__file__).resolve().parents[1] / "data" / "nyc311_2025_sample.tsv"
    output.parent.mkdir(exist_ok=True)
    temporary = output.with_suffix(".partial")
    monthly_files = [output.with_name(f"nyc311_2025_{month:02}.tsv")
                     for month in range(1, 13)]
    missing = [(month, path) for month, path in enumerate(monthly_files, start=1)
               if not path.exists()]
    with ThreadPoolExecutor(max_workers=3) as pool:
        for (month, path), rows in zip(missing, pool.map(fetch, [m for m, _ in missing])):
            pending = path.with_suffix(".partial")
            with pending.open("w", encoding="utf-8") as file:
                for row in rows:
                    file.write("\t".join(mysql_field(row[field]) for field in FIELDS) + "\n")
            pending.replace(path)
            print(f"2025-{month:02}-15: {len(rows):,} requests", flush=True)
    with temporary.open("wb") as file:
        for path in monthly_files:
            file.write(path.read_bytes())
    temporary.replace(output)


if __name__ == "__main__":
    main()

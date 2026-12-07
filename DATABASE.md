# NYC 311 Explorer database

The schema for the CSCI 300 project is in `nyc311_explorer.sql`. It creates a separate MySQL database named `nyc311_explorer`. The team's original 44-column import script and `nyc311db` database can still be used independently.

## Load and run

From the repository root on macOS:

```bash
python3 scripts/download_311.py
python3 scripts/load_311.py
```

The loader uses the `nyc311` MySQL login path. For a new machine, configure it with the MySQL account that can create this schema. Enter the password at the prompt.

```bash
/usr/local/mysql/bin/mysql_config_editor set --login-path=nyc311 --host=127.0.0.1 --port=3306 --user=root --password
```

The loader inserts batches into temporary staging tables, then runs the SQL file's transaction and verification queries. Re-running it preserves existing requests and saved reports. To produce a single self-contained SQL submission with the downloaded data included:

```bash
python3 scripts/load_311.py --export data/nyc311_submission.sql
```

The download and export files stay in the ignored `data/` directory.

## Data and metric definitions

The complaint dataset is drawn from [NYC Open Data's 311 Service Requests from 2020 to Present](https://data.cityofnewyork.us/d/erm2-nwe9). It includes requests created on the 15th of every month in 2025. The monthly counts and other statistics describe those twelve days. Fifteen agencies appear in those requests. Five additional agency reference rows come from the [New York State Comptroller's agency appendix](https://www.osc.ny.gov/files/reports/pdf/report-19-2025.pdf#page=9) and have zero requests in this sample. Demo users and reports are classroom records. Their reserved email addresses and null password hashes disable login through an app that enforces the account rules.

Open means the source record has no closure timestamp. Average closure time uses records with a closure timestamp at or after creation. Unusable durations remain visible as requests but contribute no duration to the average. ZIP codes are stored as strings. A location represents the same observed combination of borough, ZIP, address, latitude, and longitude. Missing location fields remain SQL NULL.

## ER diagram

```mermaid
erDiagram
    AGENCIES ||--o{ REQUESTS : handles
    PROBLEM_TYPES ||--o{ REQUESTS : classifies
    LOCATIONS ||--o{ REQUESTS : describes
    USERS ||--o{ SAVED_REPORTS : owns

    AGENCIES {
        varchar agency_code PK
        varchar agency_name
    }
    PROBLEM_TYPES {
        int problem_type_id PK
        varchar problem
        varchar detail
    }
    LOCATIONS {
        bigint location_id PK
        binary location_key UK
        varchar borough
        varchar zip_code
        varchar incident_address
        decimal latitude
        decimal longitude
    }
    REQUESTS {
        bigint request_id PK
        datetime created_at
        datetime closed_at
        varchar source_status
        varchar agency_code FK
        int problem_type_id FK
        bigint location_id FK
    }
    USERS {
        int user_id PK
        varchar email UK
        varchar password_hash
        boolean is_demo
        timestamp created_at
    }
    SAVED_REPORTS {
        int report_id PK
        int user_id FK
        varchar report_name
        json filters
        timestamp created_at
    }
```

Every request has exactly one agency, problem type, and location record. Each one can be shared by zero or more requests. Each saved report belongs to one user, and a user can have zero or more reports. The SQL additionally enforces unique problem/detail pairs and unique report names per user.

The detailed view joins requests to their descriptive tables. The monthly view groups requests in MySQL. The seven example queries cover KPIs, search, hourly counts, monthly counts, closure times by borough, map results, and saved filters.

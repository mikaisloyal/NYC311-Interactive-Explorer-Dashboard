-- CSCI 300 | NYC 311 Explorer
-- Run via scripts/load_311.py after scripts/download_311.py creates the TSV.
-- This schema sits alongside the team's original nyc311db database.
CREATE DATABASE IF NOT EXISTS nyc311_explorer CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
USE nyc311_explorer;

CREATE TABLE IF NOT EXISTS agencies (
    agency_code VARCHAR(20) PRIMARY KEY,
    agency_name VARCHAR(255) NOT NULL
);

CREATE TABLE IF NOT EXISTS problem_types (
    problem_type_id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    problem VARCHAR(255) NOT NULL,
    detail VARCHAR(255) NOT NULL DEFAULT '',
    UNIQUE KEY uq_problem_detail (problem, detail)
);

CREATE TABLE IF NOT EXISTS locations (
    location_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    location_key BINARY(32) NOT NULL UNIQUE,
    borough VARCHAR(40),
    zip_code VARCHAR(20),
    incident_address VARCHAR(255),
    latitude DECIMAL(17,14),
    longitude DECIMAL(17,14),
    CHECK (latitude BETWEEN -90 AND 90),
    CHECK (longitude BETWEEN -180 AND 180),
    INDEX idx_locations_zip (zip_code),
    INDEX idx_locations_borough (borough)
);

CREATE TABLE IF NOT EXISTS requests (
    request_id BIGINT UNSIGNED PRIMARY KEY,
    created_at DATETIME NOT NULL,
    closed_at DATETIME,
    source_status VARCHAR(50),
    agency_code VARCHAR(20) NOT NULL,
    problem_type_id INT UNSIGNED NOT NULL,
    location_id BIGINT UNSIGNED NOT NULL,
    FOREIGN KEY (agency_code) REFERENCES agencies (agency_code),
    FOREIGN KEY (problem_type_id) REFERENCES problem_types (problem_type_id),
    FOREIGN KEY (location_id) REFERENCES locations (location_id),
    INDEX idx_requests_date (created_at),
    INDEX idx_requests_agency_date (agency_code, created_at),
    INDEX idx_requests_problem_date (problem_type_id, created_at)
);

CREATE TABLE IF NOT EXISTS users (
    user_id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    email VARCHAR(254) NOT NULL UNIQUE,
    password_hash VARCHAR(255),
    is_demo BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CHECK (
        (is_demo = TRUE AND password_hash IS NULL)
        OR (is_demo = FALSE AND password_hash IS NOT NULL)
    )
);

CREATE TABLE IF NOT EXISTS saved_reports (
    report_id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    user_id INT UNSIGNED NOT NULL,
    report_name VARCHAR(100) NOT NULL,
    filters JSON NOT NULL,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (user_id) REFERENCES users (user_id),
    UNIQUE KEY uq_owner_report_name (user_id, report_name),
    CHECK (JSON_TYPE(filters) = 'OBJECT')
);

-- The staging table is scoped to this MySQL session.
CREATE TEMPORARY TABLE request_import (
    request_id BIGINT UNSIGNED PRIMARY KEY,
    created_at DATETIME(3) NOT NULL,
    closed_at DATETIME(3),
    agency_code VARCHAR(20) NOT NULL,
    agency_name VARCHAR(255) NOT NULL,
    problem VARCHAR(255) NOT NULL,
    detail VARCHAR(255),
    borough VARCHAR(40),
    zip_code VARCHAR(20),
    incident_address VARCHAR(255),
    latitude DECIMAL(17,14),
    longitude DECIMAL(17,14),
    source_status VARCHAR(50),
    location_key BINARY(32)
);

-- IMPORT SAMPLE DATA

-- A hash gives the same key to repeated locations, even when some fields are NULL.
UPDATE request_import
SET location_key = UNHEX(SHA2(JSON_ARRAY(
    borough, zip_code, incident_address, latitude, longitude
), 256));

START TRANSACTION;

-- An agency can have multiple NYC Open Data labels. Pick one consistently per code.
INSERT INTO agencies (agency_code, agency_name)
SELECT agency_code, MAX(agency_name)
FROM request_import
GROUP BY agency_code
ON DUPLICATE KEY UPDATE agency_name = agencies.agency_name;

-- Official agency reference entries. These agencies have no sampled requests.
-- Source: NYS Comptroller, New York City Agency Services, Appendix A.
-- https://www.osc.ny.gov/files/reports/pdf/report-19-2025.pdf#page=9
INSERT INTO agencies (agency_code, agency_name) VALUES
    ('ACS', 'Administration for Children’s Services'),
    ('DDC', 'Department of Design and Construction'),
    ('DCP', 'Department of City Planning'),
    ('FDNY', 'Fire Department of New York'),
    ('NYCHA', 'New York City Housing Authority')
ON DUPLICATE KEY UPDATE agency_name = agencies.agency_name;

INSERT INTO problem_types (problem, detail)
SELECT DISTINCT problem, COALESCE(detail, '')
FROM request_import
ON DUPLICATE KEY UPDATE problem_type_id = problem_types.problem_type_id;

INSERT INTO locations (location_key, borough, zip_code, incident_address, latitude, longitude)
SELECT DISTINCT location_key, borough, zip_code, incident_address, latitude, longitude
FROM request_import
ON DUPLICATE KEY UPDATE location_id = locations.location_id;

INSERT INTO requests (request_id, created_at, closed_at, source_status,
                      agency_code, problem_type_id, location_id)
SELECT i.request_id, i.created_at, i.closed_at, i.source_status,
       i.agency_code, p.problem_type_id, l.location_id
FROM request_import AS i
JOIN problem_types AS p ON p.problem = i.problem AND p.detail = COALESCE(i.detail, '')
JOIN locations AS l ON l.location_key = i.location_key
ON DUPLICATE KEY UPDATE request_id = requests.request_id;

-- Classroom examples use reserved addresses and have no login passwords.
INSERT INTO users (email, is_demo)
WITH RECURSIVE demo_numbers AS (
    SELECT 1 AS n
    UNION ALL
    SELECT n + 1 FROM demo_numbers WHERE n < 20
)
SELECT CONCAT('demo', LPAD(n, 2, '0'), '@example.invalid'), TRUE
FROM demo_numbers
ON DUPLICATE KEY UPDATE user_id = users.user_id;

INSERT INTO saved_reports (user_id, report_name, filters)
SELECT user_id, '2025 borough overview',
       JSON_OBJECT(
           'borough', ELT(1 + MOD(CAST(SUBSTRING(email, 5, 2) AS UNSIGNED) - 1, 5),
                          'BRONX', 'BROOKLYN', 'MANHATTAN', 'QUEENS', 'STATEN ISLAND'),
           'start_date', '2025-01-01',
           'end_date_exclusive', '2026-01-01'
       )
FROM users
WHERE is_demo = TRUE AND email REGEXP '^demo(0[1-9]|1[0-9]|20)@example[.]invalid$'
ON DUPLICATE KEY UPDATE report_id = saved_reports.report_id;

COMMIT;

CREATE OR REPLACE VIEW v_request_details AS
SELECT r.request_id, r.created_at, r.closed_at, r.source_status,
       a.agency_code, a.agency_name, p.problem, p.detail,
       l.borough, l.zip_code, l.incident_address, l.latitude, l.longitude,
       CASE WHEN r.closed_at >= r.created_at
            THEN TIMESTAMPDIFF(SECOND, r.created_at, r.closed_at) / 3600.0
       END AS closure_hours
FROM requests AS r
JOIN agencies AS a ON a.agency_code = r.agency_code
JOIN problem_types AS p ON p.problem_type_id = r.problem_type_id
JOIN locations AS l ON l.location_id = r.location_id;

CREATE OR REPLACE VIEW v_monthly_complaints AS
SELECT CAST(DATE_FORMAT(created_at, '%Y-%m-01') AS DATE) AS month_start,
       COUNT(*) AS request_count
FROM requests
GROUP BY month_start;

-- Query 1. Dashboard KPIs. "Open" means the source has no closure timestamp.
SET @start_date = '2025-01-01';
SET @end_date = '2026-01-01';
SET @borough = NULL;
SET @problem = NULL;
SET @agency = NULL;

SELECT COUNT(*) AS total_complaints,
       ROUND(AVG(closure_hours), 2) AS average_closure_hours,
       ROUND(100 * AVG(closed_at IS NULL), 2) AS percent_open
FROM v_request_details
WHERE created_at >= @start_date AND created_at < @end_date
  AND (@borough IS NULL OR borough = @borough)
  AND (@problem IS NULL OR problem = @problem)
  AND (@agency IS NULL OR agency_code = @agency);

-- Query 2. Search by exact ZIP and optional address and complaint text.
SET @zip = '11201';
SET @address = NULL;
SET @keyword = 'noise';

SELECT request_id, created_at, borough, zip_code, incident_address, problem, detail
FROM v_request_details
WHERE created_at >= @start_date AND created_at < @end_date
  AND (@zip IS NULL OR zip_code = @zip)
  AND (@address IS NULL OR LOCATE(@address, incident_address) > 0)
  AND (@keyword IS NULL OR LOCATE(@keyword, CONCAT_WS(' ', problem, detail)) > 0)
ORDER BY created_at DESC, request_id DESC
LIMIT 50;

-- Query 3. Sample complaint volume by hour of day.
SELECT HOUR(created_at) AS hour_of_day, COUNT(*) AS request_count
FROM requests
WHERE created_at >= @start_date AND created_at < @end_date
GROUP BY hour_of_day
ORDER BY hour_of_day;

-- Query 4. Monthly sample counts using the rollup view.
SELECT month_start, request_count
FROM v_monthly_complaints
ORDER BY month_start;

-- Query 5. Average time to close by borough, using valid closure durations.
SELECT borough, COUNT(closure_hours) AS valid_closures,
       ROUND(AVG(closure_hours), 2) AS average_closure_hours
FROM v_request_details
WHERE created_at >= @start_date AND created_at < @end_date
  AND borough IN ('BRONX', 'BROOKLYN', 'MANHATTAN', 'QUEENS', 'STATEN ISLAND')
GROUP BY borough
ORDER BY average_closure_hours DESC;

-- Query 6. Aggregate map points into a grid before sending results to a client.
SELECT ROUND(latitude, 3) AS map_latitude, ROUND(longitude, 3) AS map_longitude,
       COUNT(*) AS request_count
FROM v_request_details
WHERE created_at >= @start_date AND created_at < @end_date
  AND latitude IS NOT NULL AND longitude IS NOT NULL
GROUP BY map_latitude, map_longitude
ORDER BY request_count DESC, map_latitude, map_longitude
LIMIT 100;

-- Query 7. Load saved filter settings for a single user.
SELECT u.email, s.report_name, s.filters
FROM users AS u
JOIN saved_reports AS s ON s.user_id = u.user_id
WHERE u.email = 'demo01@example.invalid'
ORDER BY s.report_name;

-- Row counts for the course requirement and an import reconciliation.
SELECT 'agencies' AS table_name, COUNT(*) AS row_count FROM agencies
UNION ALL SELECT 'problem_types', COUNT(*) FROM problem_types
UNION ALL SELECT 'locations', COUNT(*) FROM locations
UNION ALL SELECT 'requests', COUNT(*) FROM requests
UNION ALL SELECT 'users', COUNT(*) FROM users
UNION ALL SELECT 'saved_reports', COUNT(*) FROM saved_reports;

SELECT COUNT(*) AS staged_requests, COUNT(r.request_id) AS requests_loaded
FROM request_import AS i
LEFT JOIN requests AS r ON r.request_id = i.request_id;

-- 02_link_tables.sql
-- Turns the raw table nyc311table (made by 01_load_raw.sql) into LINKED tables:
--
--   agencies      1 --- many  requests
--   problem_types 1 --- many  requests
--   locations     1 --- many  requests
--   users         1 --- many  saved_reports
--
-- Run 01_load_raw.sql first (it also builds the date index on the raw table that this script uses).
-- In the lookup tables an empty string '' (or 0 for council_district)
-- means "unknown", so every request still links to exactly one row in each lookup table.
-- Running this script again rebuilds agencies, problem_types, locations and requests from the raw table.
-- It keeps users and saved_reports.

USE nyc311db;

-- STEP 1. Size check. Every number must be no bigger than the size in the CREATE TABLE statements below.
-- (agency 30, agency_name 200, problem 150, problem_detail 250, borough 30, incident_zip 20, city 60,
--  community_board 60, police_precinct 40, status 40, channel 40, location_type 150, address_type 30, bbl 20)
-- If a number is bigger, make that column wider below before you continue.
SELECT
  MAX(CHAR_LENGTH(agency))                 AS agency,
  MAX(CHAR_LENGTH(agency_name))            AS agency_name,
  MAX(CHAR_LENGTH(problem))                AS problem,
  MAX(CHAR_LENGTH(problem_detail))         AS problem_detail,
  MAX(CHAR_LENGTH(borough))                AS borough,
  MAX(CHAR_LENGTH(incident_zip))           AS incident_zip,
  MAX(CHAR_LENGTH(city))                   AS city,
  MAX(CHAR_LENGTH(community_board))        AS community_board,
  MAX(CHAR_LENGTH(police_precinct))        AS police_precinct,
  MAX(CHAR_LENGTH(status))                 AS status_len,
  MAX(CHAR_LENGTH(open_data_channel_type)) AS channel,
  MAX(CHAR_LENGTH(location_type))          AS location_type_len,
  MAX(CHAR_LENGTH(address_type))           AS address_type_len,
  MAX(CHAR_LENGTH(bbl))                    AS bbl_len
FROM nyc311table;

-- STEP 2. Rebuild the tables (children first, because of the links between them).
DROP TABLE IF EXISTS requests;
DROP TABLE IF EXISTS locations;
DROP TABLE IF EXISTS problem_types;
DROP TABLE IF EXISTS agencies;

CREATE TABLE agencies (
  agency_id    INT NOT NULL AUTO_INCREMENT,
  agency_code  VARCHAR(30)  NOT NULL,
  agency_name  VARCHAR(200) NOT NULL,
  PRIMARY KEY (agency_id),
  UNIQUE KEY uq_agencies (agency_code, agency_name)
) DEFAULT CHARSET = utf8mb4;

CREATE TABLE problem_types (
  problem_type_id INT NOT NULL AUTO_INCREMENT,
  problem         VARCHAR(150) NOT NULL,
  problem_detail  VARCHAR(250) NOT NULL,
  PRIMARY KEY (problem_type_id),
  UNIQUE KEY uq_problem_types (problem, problem_detail)
) DEFAULT CHARSET = utf8mb4;

CREATE TABLE locations (
  location_id      INT NOT NULL AUTO_INCREMENT,
  borough          VARCHAR(30) NOT NULL,
  incident_zip     VARCHAR(20) NOT NULL,
  city             VARCHAR(60) NOT NULL,
  community_board  VARCHAR(60) NOT NULL,
  council_district INT NOT NULL,
  police_precinct  VARCHAR(40) NOT NULL,
  PRIMARY KEY (location_id),
  UNIQUE KEY uq_locations (borough, incident_zip, city, community_board, council_district, police_precinct)
) DEFAULT CHARSET = utf8mb4;

CREATE TABLE requests (
  unique_key                 INT NOT NULL,
  created_date               DATETIME NOT NULL,
  closed_date                DATETIME NULL,
  due_date                   DATETIME NULL,
  resolution_action_updated  DATETIME NULL,
  agency_id                  INT NOT NULL,
  problem_type_id            INT NOT NULL,
  location_id                INT NOT NULL,
  status                     VARCHAR(40),
  open_data_channel_type     VARCHAR(40),
  location_type              VARCHAR(150),
  address_type               VARCHAR(30),
  additional_details         TEXT,
  resolution_description     TEXT,
  incident_address           TEXT,
  street_name                TEXT,
  cross_street_1             TEXT,
  cross_street_2             TEXT,
  intersection_street_1      TEXT,
  intersection_street_2      TEXT,
  landmark                   TEXT,
  facility_type              TEXT,
  bbl                        VARCHAR(20),
  x_coordinate               INT,
  y_coordinate               INT,
  latitude                   DECIMAL(14,11),
  longitude                  DECIMAL(14,11),
  park_facility_name         TEXT,
  park_borough               TEXT,
  vehicle_type               TEXT,
  taxi_company_borough       TEXT,
  taxi_pick_up_location      TEXT,
  bridge_highway_name        TEXT,
  bridge_highway_direction   TEXT,
  road_ramp                  TEXT,
  bridge_highway_segment     TEXT,
  PRIMARY KEY (unique_key),
  CONSTRAINT fk_requests_agency  FOREIGN KEY (agency_id)       REFERENCES agencies (agency_id),
  CONSTRAINT fk_requests_problem FOREIGN KEY (problem_type_id) REFERENCES problem_types (problem_type_id),
  CONSTRAINT fk_requests_loc     FOREIGN KEY (location_id)     REFERENCES locations (location_id)
) DEFAULT CHARSET = utf8mb4;

-- STEP 3. Fill the three lookup tables with each distinct value from the raw table.
INSERT INTO agencies (agency_code, agency_name)
SELECT DISTINCT COALESCE(agency, ''), COALESCE(agency_name, '')
FROM nyc311table;

INSERT INTO problem_types (problem, problem_detail)
SELECT DISTINCT COALESCE(problem, ''), COALESCE(problem_detail, '')
FROM nyc311table;

INSERT INTO locations (borough, incident_zip, city, community_board, council_district, police_precinct)
SELECT DISTINCT COALESCE(borough, ''), COALESCE(incident_zip, ''), COALESCE(city, ''),
                COALESCE(community_board, ''), COALESCE(council_district, 0), COALESCE(police_precinct, '')
FROM nyc311table;

-- STEP 4. Copy every request into the linked table, one quarter at a time
-- (shorter statements are safer: Workbench gives up on a single statement that runs too long).
-- Each statement links the request to its agency, problem type and location.
-- A request that cannot be linked stops the script with an error instead of being skipped.
-- Q1 (Jan-Mar)
INSERT INTO requests (
    unique_key,
    created_date,
    closed_date,
    due_date,
    resolution_action_updated,
    agency_id,
    problem_type_id,
    location_id,
    status,
    open_data_channel_type,
    location_type,
    address_type,
    additional_details,
    resolution_description,
    incident_address,
    street_name,
    cross_street_1,
    cross_street_2,
    intersection_street_1,
    intersection_street_2,
    landmark,
    facility_type,
    bbl,
    x_coordinate,
    y_coordinate,
    latitude,
    longitude,
    park_facility_name,
    park_borough,
    vehicle_type,
    taxi_company_borough,
    taxi_pick_up_location,
    bridge_highway_name,
    bridge_highway_direction,
    road_ramp,
    bridge_highway_segment
)
SELECT
    s.unique_key,
    s.created_date,
    s.closed_date,
    s.due_date,
    s.resolution_action_updated,
    a.agency_id,
    p.problem_type_id,
    l.location_id,
    s.status,
    s.open_data_channel_type,
    s.location_type,
    s.address_type,
    s.additional_details,
    s.resolution_description,
    s.incident_address,
    s.street_name,
    s.cross_street_1,
    s.cross_street_2,
    s.intersection_street_1,
    s.intersection_street_2,
    s.landmark,
    s.facility_type,
    s.bbl,
    s.x_coordinate,
    s.y_coordinate,
    s.latitude,
    s.longitude,
    s.park_facility_name,
    s.park_borough,
    s.vehicle_type,
    s.taxi_company_borough,
    s.taxi_pick_up_location,
    s.bridge_highway_name,
    s.bridge_highway_direction,
    s.road_ramp,
    s.bridge_highway_segment
FROM nyc311table s
LEFT JOIN agencies a
       ON a.agency_code = COALESCE(s.agency, '')
      AND a.agency_name = COALESCE(s.agency_name, '')
LEFT JOIN problem_types p
       ON p.problem = COALESCE(s.problem, '')
      AND p.problem_detail = COALESCE(s.problem_detail, '')
LEFT JOIN locations l
       ON l.borough = COALESCE(s.borough, '')
      AND l.incident_zip = COALESCE(s.incident_zip, '')
      AND l.city = COALESCE(s.city, '')
      AND l.community_board = COALESCE(s.community_board, '')
      AND l.council_district = COALESCE(s.council_district, 0)
      AND l.police_precinct = COALESCE(s.police_precinct, '')
WHERE s.created_date >= '2025-01-01' AND s.created_date < '2025-04-01';

-- Q2 (Apr-Jun)
INSERT INTO requests (
    unique_key,
    created_date,
    closed_date,
    due_date,
    resolution_action_updated,
    agency_id,
    problem_type_id,
    location_id,
    status,
    open_data_channel_type,
    location_type,
    address_type,
    additional_details,
    resolution_description,
    incident_address,
    street_name,
    cross_street_1,
    cross_street_2,
    intersection_street_1,
    intersection_street_2,
    landmark,
    facility_type,
    bbl,
    x_coordinate,
    y_coordinate,
    latitude,
    longitude,
    park_facility_name,
    park_borough,
    vehicle_type,
    taxi_company_borough,
    taxi_pick_up_location,
    bridge_highway_name,
    bridge_highway_direction,
    road_ramp,
    bridge_highway_segment
)
SELECT
    s.unique_key,
    s.created_date,
    s.closed_date,
    s.due_date,
    s.resolution_action_updated,
    a.agency_id,
    p.problem_type_id,
    l.location_id,
    s.status,
    s.open_data_channel_type,
    s.location_type,
    s.address_type,
    s.additional_details,
    s.resolution_description,
    s.incident_address,
    s.street_name,
    s.cross_street_1,
    s.cross_street_2,
    s.intersection_street_1,
    s.intersection_street_2,
    s.landmark,
    s.facility_type,
    s.bbl,
    s.x_coordinate,
    s.y_coordinate,
    s.latitude,
    s.longitude,
    s.park_facility_name,
    s.park_borough,
    s.vehicle_type,
    s.taxi_company_borough,
    s.taxi_pick_up_location,
    s.bridge_highway_name,
    s.bridge_highway_direction,
    s.road_ramp,
    s.bridge_highway_segment
FROM nyc311table s
LEFT JOIN agencies a
       ON a.agency_code = COALESCE(s.agency, '')
      AND a.agency_name = COALESCE(s.agency_name, '')
LEFT JOIN problem_types p
       ON p.problem = COALESCE(s.problem, '')
      AND p.problem_detail = COALESCE(s.problem_detail, '')
LEFT JOIN locations l
       ON l.borough = COALESCE(s.borough, '')
      AND l.incident_zip = COALESCE(s.incident_zip, '')
      AND l.city = COALESCE(s.city, '')
      AND l.community_board = COALESCE(s.community_board, '')
      AND l.council_district = COALESCE(s.council_district, 0)
      AND l.police_precinct = COALESCE(s.police_precinct, '')
WHERE s.created_date >= '2025-04-01' AND s.created_date < '2025-07-01';

-- Q3 (Jul-Sep)
INSERT INTO requests (
    unique_key,
    created_date,
    closed_date,
    due_date,
    resolution_action_updated,
    agency_id,
    problem_type_id,
    location_id,
    status,
    open_data_channel_type,
    location_type,
    address_type,
    additional_details,
    resolution_description,
    incident_address,
    street_name,
    cross_street_1,
    cross_street_2,
    intersection_street_1,
    intersection_street_2,
    landmark,
    facility_type,
    bbl,
    x_coordinate,
    y_coordinate,
    latitude,
    longitude,
    park_facility_name,
    park_borough,
    vehicle_type,
    taxi_company_borough,
    taxi_pick_up_location,
    bridge_highway_name,
    bridge_highway_direction,
    road_ramp,
    bridge_highway_segment
)
SELECT
    s.unique_key,
    s.created_date,
    s.closed_date,
    s.due_date,
    s.resolution_action_updated,
    a.agency_id,
    p.problem_type_id,
    l.location_id,
    s.status,
    s.open_data_channel_type,
    s.location_type,
    s.address_type,
    s.additional_details,
    s.resolution_description,
    s.incident_address,
    s.street_name,
    s.cross_street_1,
    s.cross_street_2,
    s.intersection_street_1,
    s.intersection_street_2,
    s.landmark,
    s.facility_type,
    s.bbl,
    s.x_coordinate,
    s.y_coordinate,
    s.latitude,
    s.longitude,
    s.park_facility_name,
    s.park_borough,
    s.vehicle_type,
    s.taxi_company_borough,
    s.taxi_pick_up_location,
    s.bridge_highway_name,
    s.bridge_highway_direction,
    s.road_ramp,
    s.bridge_highway_segment
FROM nyc311table s
LEFT JOIN agencies a
       ON a.agency_code = COALESCE(s.agency, '')
      AND a.agency_name = COALESCE(s.agency_name, '')
LEFT JOIN problem_types p
       ON p.problem = COALESCE(s.problem, '')
      AND p.problem_detail = COALESCE(s.problem_detail, '')
LEFT JOIN locations l
       ON l.borough = COALESCE(s.borough, '')
      AND l.incident_zip = COALESCE(s.incident_zip, '')
      AND l.city = COALESCE(s.city, '')
      AND l.community_board = COALESCE(s.community_board, '')
      AND l.council_district = COALESCE(s.council_district, 0)
      AND l.police_precinct = COALESCE(s.police_precinct, '')
WHERE s.created_date >= '2025-07-01' AND s.created_date < '2025-10-01';

-- Q4 (Oct-Dec)
INSERT INTO requests (
    unique_key,
    created_date,
    closed_date,
    due_date,
    resolution_action_updated,
    agency_id,
    problem_type_id,
    location_id,
    status,
    open_data_channel_type,
    location_type,
    address_type,
    additional_details,
    resolution_description,
    incident_address,
    street_name,
    cross_street_1,
    cross_street_2,
    intersection_street_1,
    intersection_street_2,
    landmark,
    facility_type,
    bbl,
    x_coordinate,
    y_coordinate,
    latitude,
    longitude,
    park_facility_name,
    park_borough,
    vehicle_type,
    taxi_company_borough,
    taxi_pick_up_location,
    bridge_highway_name,
    bridge_highway_direction,
    road_ramp,
    bridge_highway_segment
)
SELECT
    s.unique_key,
    s.created_date,
    s.closed_date,
    s.due_date,
    s.resolution_action_updated,
    a.agency_id,
    p.problem_type_id,
    l.location_id,
    s.status,
    s.open_data_channel_type,
    s.location_type,
    s.address_type,
    s.additional_details,
    s.resolution_description,
    s.incident_address,
    s.street_name,
    s.cross_street_1,
    s.cross_street_2,
    s.intersection_street_1,
    s.intersection_street_2,
    s.landmark,
    s.facility_type,
    s.bbl,
    s.x_coordinate,
    s.y_coordinate,
    s.latitude,
    s.longitude,
    s.park_facility_name,
    s.park_borough,
    s.vehicle_type,
    s.taxi_company_borough,
    s.taxi_pick_up_location,
    s.bridge_highway_name,
    s.bridge_highway_direction,
    s.road_ramp,
    s.bridge_highway_segment
FROM nyc311table s
LEFT JOIN agencies a
       ON a.agency_code = COALESCE(s.agency, '')
      AND a.agency_name = COALESCE(s.agency_name, '')
LEFT JOIN problem_types p
       ON p.problem = COALESCE(s.problem, '')
      AND p.problem_detail = COALESCE(s.problem_detail, '')
LEFT JOIN locations l
       ON l.borough = COALESCE(s.borough, '')
      AND l.incident_zip = COALESCE(s.incident_zip, '')
      AND l.city = COALESCE(s.city, '')
      AND l.community_board = COALESCE(s.community_board, '')
      AND l.council_district = COALESCE(s.council_district, 0)
      AND l.police_precinct = COALESCE(s.police_precinct, '')
WHERE s.created_date >= '2025-10-01' AND s.created_date < '2026-01-01';

-- STEP 5. Indexes for fast searching, added after the load because that is quicker.
ALTER TABLE requests
  ADD INDEX idx_requests_created (created_date),
  ADD INDEX idx_requests_status (status);

ANALYZE TABLE agencies, problem_types, locations, requests;

-- STEP 6. Accounts and saved reports (the dashboard's "sign in and save a report" feature).
-- IF NOT EXISTS, so re-running this script never deletes real users.
CREATE TABLE IF NOT EXISTS users (
  user_id        INT NOT NULL AUTO_INCREMENT,
  username       VARCHAR(50)  NOT NULL,
  password_hash  VARCHAR(255) NOT NULL,
  created_at     TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (user_id),
  UNIQUE KEY uq_users_username (username)
) DEFAULT CHARSET = utf8mb4;

CREATE TABLE IF NOT EXISTS saved_reports (
  report_id    INT NOT NULL AUTO_INCREMENT,
  user_id      INT NOT NULL,
  report_name  VARCHAR(100) NOT NULL,
  filters_json JSON NOT NULL,
  created_at   TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (report_id),
  CONSTRAINT fk_reports_user FOREIGN KEY (user_id) REFERENCES users (user_id) ON DELETE CASCADE
) DEFAULT CHARSET = utf8mb4;

-- CHECKS. Run these last.
-- 1) The two counts must be equal (3654957 for the full file).
SELECT (SELECT COUNT(*) FROM nyc311table) AS raw_rows,
       (SELECT COUNT(*) FROM requests)    AS linked_rows;

-- 2) How big each lookup table is.
SELECT (SELECT COUNT(*) FROM agencies)      AS agencies,
       (SELECT COUNT(*) FROM problem_types) AS problem_types,
       (SELECT COUNT(*) FROM locations)     AS locations;

-- 3) Borough counts through the link must match the raw table ('' = unknown borough).
SELECT l.borough, COUNT(*) AS n
FROM requests r JOIN locations l USING (location_id)
GROUP BY l.borough ORDER BY n DESC;

SELECT COALESCE(borough, '') AS borough, COUNT(*) AS n
FROM nyc311table GROUP BY COALESCE(borough, '') ORDER BY n DESC;

-- 4) A query that uses all the links: the 10 most recent requests with their agency, problem and borough.
SELECT r.unique_key, r.created_date, a.agency_code, p.problem, p.problem_detail, l.borough
FROM requests r
JOIN agencies a      USING (agency_id)
JOIN problem_types p USING (problem_type_id)
JOIN locations l     USING (location_id)
ORDER BY r.created_date DESC
LIMIT 10;

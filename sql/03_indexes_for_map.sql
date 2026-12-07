-- 03_indexes_for_map.sql  (run once in Workbench, after 02_link_tables.sql)
-- Makes the map queries faster. Optional but recommended: without these, "All complaints" over a long
-- date range can be slow. Each ALTER may take a minute or two on 3.6 million rows.
-- (Not timed on your machine: tell me how long they take.)

USE nyc311db;

-- "All complaints": filter by date, read the coordinates straight from the index.
ALTER TABLE requests ADD INDEX idx_requests_time_geo (created_date, latitude, longitude);

-- One complaint type: filter by type and date, read the coordinates straight from the index.
ALTER TABLE requests ADD INDEX idx_requests_type_time_geo (problem_type_id, created_date, latitude, longitude);

ANALYZE TABLE requests;

-- Check: both new indexes should be listed.
SHOW INDEX FROM requests;

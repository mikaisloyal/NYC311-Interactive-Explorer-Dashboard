"""
All SQL for the NYC 311 Explorer lives here, so the team can read, test and present the queries
without touching the website code.

Every function returns (sql, params). app.py sends them to MySQL; nothing here talks to a database.
Tables used (created by 02_link_tables.sql):
    requests(unique_key, created_date, problem_type_id, location_id, latitude, longitude, ...)
    problem_types(problem_type_id, problem, problem_detail)
    locations(location_id, borough, ...)
"""
from datetime import date, datetime, timedelta

ALL_TYPES = "All complaints"

# Rough bounding box around New York City. Drops rows with garbage coordinates (e.g. 0,0).
LAT_MIN, LAT_MAX = 40.40, 41.00
LON_MIN, LON_MAX = -74.30, -73.60

# Map grid: ROUND(..., 3) snaps each complaint to a cell of about 110 m x 85 m.
# MySQL does the counting, so the browser only receives a few thousand cells, not millions of rows.
GRID_DECIMALS = 3


def _scope(problem, with_borough=False):
    """Build the FROM and WHERE parts shared by the map, trend and borough queries."""
    frm = "requests r"
    where = "r.created_date >= :start AND r.created_date < :end"
    params = {}
    if problem and problem != ALL_TYPES:
        frm += " JOIN problem_types p ON p.problem_type_id = r.problem_type_id"
        where += " AND p.problem = :problem"
        params["problem"] = problem
    if with_borough:
        frm += " JOIN locations l ON l.location_id = r.location_id"
    return frm, where, params


def date_bounds():
    """First and last complaint date in the database (used to set the slider's ends)."""
    return "SELECT MIN(created_date) AS first_day, MAX(created_date) AS last_day FROM requests", {}


def top_problem_types(limit=10):
    """The most common complaint types over the whole year (fills the dropdown)."""
    sql = f"""
SELECT p.problem, COUNT(*) AS n
FROM requests r
JOIN problem_types p ON p.problem_type_id = r.problem_type_id
WHERE p.problem <> ''
GROUP BY p.problem
ORDER BY n DESC
LIMIT {int(limit)}""".strip()
    return sql, {}


def heat_cells(problem, start, end):
    """Complaint counts per map grid cell in [start, end). This is what the heatmap draws."""
    frm, where, params = _scope(problem)
    sql = f"""
SELECT ROUND(r.latitude, {GRID_DECIMALS})  AS lat,
       ROUND(r.longitude, {GRID_DECIMALS}) AS lon,
       COUNT(*)                            AS n
FROM {frm}
WHERE {where}
  AND r.latitude  BETWEEN {LAT_MIN} AND {LAT_MAX}
  AND r.longitude BETWEEN {LON_MIN} AND {LON_MAX}
GROUP BY lat, lon""".strip()
    params.update(start=start, end=end)
    return sql, params


def daily_counts(problem, start, end):
    """Complaints per day in [start, end), including requests that have no coordinates."""
    frm, where, params = _scope(problem)
    sql = f"""
SELECT DATE(r.created_date) AS complaint_day, COUNT(*) AS n
FROM {frm}
WHERE {where}
GROUP BY complaint_day
ORDER BY complaint_day""".strip()
    params.update(start=start, end=end)
    return sql, params


def borough_counts(problem, start, end):
    """Complaints per borough in [start, end). Uses the locations table through location_id."""
    frm, where, params = _scope(problem, with_borough=True)
    sql = f"""
SELECT l.borough AS borough, COUNT(*) AS n
FROM {frm}
WHERE {where}
GROUP BY l.borough
ORDER BY n DESC""".strip()
    params.update(start=start, end=end)
    return sql, params


# ---- small helpers that need no database ----------------------------------------------------

def day_start(d):
    """date -> datetime at 00:00 (start of that day)."""
    return datetime(d.year, d.month, d.day)


def range_to_bounds(first_day, last_day):
    """Slider dates (inclusive) -> [start, end) datetimes for the SQL, so the last day is included."""
    return day_start(first_day), day_start(last_day) + timedelta(days=1)


def play_windows(first_day, last_day, step_days):
    """Split first_day..last_day (inclusive) into consecutive windows of step_days for the Play button.
    Returns a list of (window_first_day, window_last_day), the last one clipped to last_day."""
    windows = []
    cur = first_day
    while cur <= last_day:
        stop = min(cur + timedelta(days=step_days - 1), last_day)
        windows.append((cur, stop))
        cur = stop + timedelta(days=1)
    return windows

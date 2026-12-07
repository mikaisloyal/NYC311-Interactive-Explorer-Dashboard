"""
NYC 311 Explorer - heatmap of 2025 complaints with a time slider and a complaint-type dropdown.

Run:  streamlit run app.py
All SQL is in queries.py. MySQL does the counting; this file only draws the results.
"""
import os
import time
from datetime import timedelta

import pandas as pd
import pydeck as pdk
import streamlit as st
from sqlalchemy import create_engine, text
from sqlalchemy.engine import URL

import queries as q

st.set_page_config(page_title="NYC 311 Explorer", layout="wide")

# ---------------------------------------------------------------- database connection

@st.cache_resource
def get_engine():
    """Connection settings come from .streamlit/secrets.toml ([mysql] section) or MYSQL_* environment variables."""
    if os.environ.get("DB_URL"):  # full URL override (handy for testing)
        return create_engine(os.environ["DB_URL"], pool_pre_ping=True)
    cfg = {}
    try:
        cfg = dict(st.secrets["mysql"])
    except Exception:
        pass

    def pick(key, env, default=None):
        return cfg.get(key) or os.environ.get(env) or default

    url = URL.create(
        "mysql+pymysql",
        username=pick("user", "MYSQL_USER", "root"),
        password=pick("password", "MYSQL_PASSWORD"),
        host=pick("host", "MYSQL_HOST", "127.0.0.1"),
        port=int(pick("port", "MYSQL_PORT", 3306)),
        database=pick("database", "MYSQL_DATABASE", "nyc311db"),
    )
    return create_engine(url, pool_pre_ping=True, pool_recycle=3600)


def fetch(sql_and_params):
    sql, params = sql_and_params
    with get_engine().connect() as conn:
        return pd.read_sql(text(sql), conn, params=params)


# ---------------------------------------------------------------- cached queries

@st.cache_data(ttl=3600)
def load_bounds():
    df = fetch(q.date_bounds())
    return pd.Timestamp(df.iloc[0, 0]).date(), pd.Timestamp(df.iloc[0, 1]).date()


@st.cache_data(ttl=3600, show_spinner="Finding the top complaint types...")
def load_top_types():
    return fetch(q.top_problem_types(10))


@st.cache_data(ttl=3600, show_spinner="Asking MySQL for the map...")
def load_heat(problem, first_day, last_day):
    start, end = q.range_to_bounds(first_day, last_day)
    df = fetch(q.heat_cells(problem, start, end))
    for col in ("lat", "lon", "n"):
        df[col] = pd.to_numeric(df[col])
    return df


@st.cache_data(ttl=3600)
def load_daily(problem, first_day, last_day):
    start, end = q.range_to_bounds(first_day, last_day)
    df = fetch(q.daily_counts(problem, start, end))
    df["complaint_day"] = pd.to_datetime(df["complaint_day"])
    df["n"] = pd.to_numeric(df["n"])
    return df


@st.cache_data(ttl=3600)
def load_boroughs(problem, first_day, last_day):
    start, end = q.range_to_bounds(first_day, last_day)
    df = fetch(q.borough_counts(problem, start, end))
    df["borough"] = df["borough"].replace("", "Unknown")
    df["n"] = pd.to_numeric(df["n"])
    return df


# ---------------------------------------------------------------- map

HEAT_COLORS = [
    [255, 255, 178], [254, 217, 118], [254, 178, 76],
    [253, 141, 60], [240, 59, 32], [189, 0, 38],
]


def make_deck(df):
    layer = pdk.Layer(
        "HeatmapLayer",
        data=df,
        get_position="[lon, lat]",
        get_weight="n",
        radius_pixels=30,
        intensity=1,
        threshold=0.03,
        color_range=HEAT_COLORS,
        opacity=0.8,
    )
    view = pdk.ViewState(latitude=40.71, longitude=-73.97, zoom=10, pitch=0)
    return pdk.Deck(layers=[layer], initial_view_state=view, map_style="light", height=620)


# ---------------------------------------------------------------- page

try:
    first_day, last_day = load_bounds()
except Exception as err:
    st.error(
        "Could not read the database. Check .streamlit/secrets.toml (host, user, password, database) "
        "and that MySQL is running and 02_link_tables.sql has been run."
    )
    st.exception(err)
    st.stop()

top = load_top_types()
choices = [q.ALL_TYPES] + top["problem"].tolist()

# Title on the left, complaint-type dropdown at the top right (just above the map).
left, right = st.columns([3, 1])
left.title("NYC 311 Explorer")
left.caption("Where New Yorkers reported problems in 2025. Pick a complaint type, then drag the time slider.")
problem = right.selectbox("Complaint type", choices, help="'All complaints' plus the 10 most common types.")

default_start = max(first_day, last_day - timedelta(days=29))
start_day, end_day = st.slider(
    "Time range",
    min_value=first_day,
    max_value=last_day,
    value=(default_start, last_day),
    format="YYYY-MM-DD",
)

c1, c2, c3 = st.columns([1, 2, 4])
play = c1.button("Play", help="Steps through the chosen range one window at a time.")
step_label = c2.selectbox(
    "Play step", ["1 day", "1 week", "1 month"], index=1, label_visibility="collapsed"
)
step_days = {"1 day": 1, "1 week": 7, "1 month": 30}[step_label]

heat = load_heat(problem, start_day, end_day)
daily = load_daily(problem, start_day, end_day)

m1, m2, m3 = st.columns(3)
m1.metric("Complaints in range", f"{int(daily['n'].sum()):,}")
m2.metric("Shown on the map (have coordinates)", f"{int(heat['n'].sum()):,}")
m3.metric("Map cells", f"{len(heat):,}")

map_slot = st.empty()
caption_slot = st.empty()

if play:
    for w_start, w_end in q.play_windows(start_day, end_day, step_days):
        frame = load_heat(problem, w_start, w_end)
        if len(frame):
            map_slot.pydeck_chart(make_deck(frame))
        caption_slot.caption(
            f"{problem}: {w_start:%b %d, %Y} to {w_end:%b %d, %Y}  |  {int(frame['n'].sum()):,} mapped complaints"
        )
        time.sleep(0.6)
    caption_slot.caption("Play finished. Showing the full chosen range.")

if len(heat):
    map_slot.pydeck_chart(make_deck(heat))
else:
    map_slot.info("No mapped complaints for this type and date range.")

st.caption(
    "Colors are relative: the hottest area in the current view is always the darkest red, "
    "so compare the 'Complaints in range' number above, not just the colors, between time ranges."
)

with st.expander("Show the SQL behind this map"):
    sql, _ = q.heat_cells(problem, "<start>", "<end>")
    st.code(sql, language="sql")
    st.caption("MySQL groups complaints into ~100 m map cells and counts them. The app only draws the cells.")

col_a, col_b = st.columns(2)
with col_a:
    st.subheader("Complaints per day")
    if len(daily):
        st.line_chart(daily.set_index("complaint_day")["n"])
with col_b:
    st.subheader("By borough")
    boroughs = load_boroughs(problem, start_day, end_day)
    if len(boroughs):
        st.bar_chart(boroughs.set_index("borough")["n"])

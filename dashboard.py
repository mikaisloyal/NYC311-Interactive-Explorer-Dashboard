"""Local Streamlit dashboard for the CSCI 300 NYC 311 sample."""
import json
import subprocess
from datetime import date, timedelta
from time import monotonic

import pandas as pd
import pydeck as pdk
import streamlit as st

HEAT_COLORS = [
    [255, 255, 178], [254, 217, 118], [254, 178, 76],
    [253, 141, 60], [240, 59, 32], [189, 0, 38],
]

MYSQL_COMMAND = (
    "/usr/local/mysql/bin/mysql", "--login-path=nyc311", "--database=nyc311_explorer",
    "--default-character-set=utf8mb4", "--batch", "--raw", "--skip-column-names",
)


def text_value(value):
    """Encode filter text as a MySQL literal without interpolating SQL syntax."""
    return f"CONVERT(X'{value.encode('utf-8').hex()}' USING utf8mb4)"


@st.cache_data(ttl=120, max_entries=128, show_spinner=False)
def query(sql, columns):
    fields = ", ".join(f"'{name}', result.`{name}`" for name in columns)
    result = subprocess.run(
        MYSQL_COMMAND,
        input=f"SELECT JSON_OBJECT({fields}) FROM ({sql}) AS result;",
        text=True, encoding="utf-8", capture_output=True, check=True,
    )
    return pd.DataFrame(
        (json.loads(line) for line in result.stdout.splitlines()), columns=columns
    )


def options(column):
    values = query(
        f"SELECT DISTINCT {column} FROM v_request_details "
        f"WHERE {column} IS NOT NULL ORDER BY {column}",
        (column,),
    )
    return [None, *values[column]]



def reset_map_playback():
    st.session_state.map_playing = False
    st.session_state.map_frame = None


def heatmap(filters, start, end, timer_active):
    st.subheader("Complaint heat map")
    months = [date(2025, month, 1).strftime("%b %Y") for month in range(1, 13)]
    available = months[start.month - 1:end.month]
    if st.session_state.get("map_available_months") != available:
        reset_map_playback()
        st.session_state.map_available_months = available
        st.session_state.pop("map_month_range", None)

    if len(available) > 1:
        first, last = st.select_slider(
            "Map month range", options=available, value=(available[0], available[-1]),
            key="map_month_range", on_change=reset_map_playback,
        )
    else:
        first = last = available[0]

    first_index, last_index = months.index(first), months.index(last)
    playing = st.session_state.get("map_playing", False)
    if timer_active != playing:
        st.rerun()
    frame = st.session_state.get("map_frame")
    play_button, range_button = st.columns(2)
    if play_button.button("Pause" if playing else "▶ Play by month", disabled=first == last):
        if playing:
            st.session_state.map_playing = False
        else:
            st.session_state.map_playing = True
            st.session_state.map_frame = first_index
            st.session_state.map_started = monotonic()
        st.rerun()
    if range_button.button("Show full selected range", disabled=frame is None):
        reset_map_playback()
        st.rerun()

    if playing:
        elapsed_frames = int((monotonic() - st.session_state.map_started) / 1.25)
        st.session_state.map_frame = min(first_index + elapsed_frames, last_index)
        if first_index + elapsed_frames > last_index:
            st.session_state.map_playing = False
            st.rerun()
        frame = st.session_state.map_frame

    map_first, map_last = (first_index, last_index) if frame is None else (frame, frame)
    lower = date(2025, map_first + 1, 1)
    upper = date(2025, map_last + 2, 1) if map_last < 11 else date(2026, 1, 1)
    where = " AND ".join([
        *filters,
        f"created_at >= {text_value(lower.isoformat())}",
        f"created_at < {text_value(upper.isoformat())}",
        "latitude IS NOT NULL",
        "longitude IS NOT NULL",
    ])
    points = query(
        f"""SELECT ROUND(latitude, 3) AS latitude, ROUND(longitude, 3) AS longitude,
                   COUNT(*) AS complaints
            FROM v_request_details WHERE {where}
            GROUP BY ROUND(latitude, 3), ROUND(longitude, 3)""",
        ("latitude", "longitude", "complaints"),
    )
    period = months[map_first] if map_first == map_last else f"{months[map_first]} – {months[map_last]}"
    st.caption(f"{period} · {int(points.complaints.sum()):,} geocoded complaints · Sampled on the 15th of each month")
    if points.empty:
        st.info("No geocoded complaints for this map period.")
    layer = pdk.Layer(
        "HeatmapLayer", data=points, id="complaint-heatmap",
        get_position=["longitude", "latitude"], get_weight="complaints",
        radius_pixels=30, intensity=1, threshold=0.03,
        color_range=HEAT_COLORS, opacity=0.8,
    )
    st.pydeck_chart(pdk.Deck(
        layers=[layer], map_provider="carto", map_style=pdk.map_styles.LIGHT,
        initial_view_state=pdk.ViewState(latitude=40.7128, longitude=-73.98, zoom=9.5),
    ), height=490)

def dashboard():
    st.set_page_config(page_title="NYC 311 Explorer", page_icon="🗽", layout="wide")
    st.title("NYC 311 Explorer")
    st.caption("2025 sample · Requests created on the 15th of each month")
    with st.sidebar:
        st.header("Filters")
        start = st.date_input("From", date(2025, 1, 1),
                              min_value=date(2025, 1, 1), max_value=date(2025, 12, 31))
        end = st.date_input("Through", date(2025, 12, 31),
                            min_value=date(2025, 1, 1), max_value=date(2025, 12, 31))
        borough = st.selectbox("Borough", options("borough"), format_func=lambda v: v or "All")
        problem = st.selectbox("Complaint type", options("problem"), format_func=lambda v: v or "All")
        agency = st.selectbox("Agency", options("agency_code"), format_func=lambda v: v or "All")
        st.header("Search")
        address = st.text_input("Address contains")
        zip_code = st.text_input("ZIP code", max_chars=20)
        keyword = st.text_input("Complaint keyword")

    if end < start:
        st.warning("Choose an end date on or after the start date.")
        return

    filters = [
        f"created_at >= {text_value(start.isoformat())}",
        f"created_at < {text_value((end + timedelta(days=1)).isoformat())}",
    ]
    for column, value in (("borough", borough), ("problem", problem),
                          ("agency_code", agency), ("zip_code", zip_code.strip())):
        if value:
            filters.append(f"{column} = {text_value(value)}")
    for expression, value in (("incident_address", address),
                              ("CONCAT_WS(' ', problem, detail)", keyword)):
        if value.strip():
            filters.append(f"LOCATE({text_value(value.strip())}, {expression}) > 0")

    source = "FROM v_request_details WHERE " + " AND ".join(filters)
    metrics = query(
        f"""SELECT COUNT(*) AS total, ROUND(AVG(closure_hours), 1) AS closure,
                   ROUND(100 * AVG(closed_at IS NULL), 1) AS open_percent
            {source}""",
        ("total", "closure", "open_percent"),
    ).iloc[0]
    total, close, opened = st.columns(3)
    total.metric("Total complaints", f"{int(metrics.total):,}")
    close.metric("Average closure time", "—" if pd.isna(metrics.closure) else f"{metrics.closure:,.1f} hr")
    opened.metric("Open requests", "—" if pd.isna(metrics.open_percent) else f"{metrics.open_percent:.1f}%")
    st.caption("Open requests have no recorded closure time. The closure average uses valid durations.")

    if not metrics.total:
        st.info("No complaints match these filters.")
        return

    hourly, monthly = st.columns(2)
    with hourly:
        st.subheader("Complaints by hour")
        hours = query(
            f"SELECT HOUR(created_at) AS hour, COUNT(*) AS complaints {source} GROUP BY hour",
            ("hour", "complaints"),
        ).set_index("hour").reindex(range(24), fill_value=0)
        st.bar_chart(hours, color="#147d73")
    with monthly:
        st.subheader("Complaints by month")
        months = query(
            f"""SELECT DATE_FORMAT(created_at, '%Y-%m') AS month, COUNT(*) AS complaints
                {source} GROUP BY month ORDER BY month""",
            ("month", "complaints"),
        ).set_index("month")
        st.bar_chart(months, color="#3268a8")

    st.subheader("Average closure time by borough")
    closures = query(
        f"""SELECT borough, ROUND(AVG(closure_hours), 1) AS hours {source}
            AND borough IN ('BRONX', 'BROOKLYN', 'MANHATTAN', 'QUEENS', 'STATEN ISLAND')
            AND closure_hours IS NOT NULL GROUP BY borough""",
        ("borough", "hours"),
    )
    if closures.empty:
        st.info("No recorded closure durations for the selected boroughs.")
    else:
        st.bar_chart(closures, x="borough", y="hours", horizontal=True, color="#147d73")

    timer_active = st.session_state.get("map_playing", False)
    st.fragment(heatmap, run_every=1.25 if timer_active else None)(filters, start, end, timer_active)

    st.subheader("Matching complaints")
    results = query(
        f"""SELECT request_id, created_at, problem, borough, incident_address, zip_code, source_status
            {source} ORDER BY created_at DESC, request_id DESC LIMIT 100""",
        ("request_id", "created_at", "problem", "borough", "incident_address", "zip_code", "source_status"),
    )
    st.caption("Most recent 100 matches")
    st.dataframe(results, hide_index=True)


try:
    dashboard()
except (OSError, subprocess.CalledProcessError) as error:
    st.error("Could not read the local MySQL database. Check the nyc311 login path and project schema.")
    st.code(getattr(error, "stderr", None) or str(error))

# NYC 311 Explorer - how to run the map (Mac)

## What you get
A website on your own computer with a heatmap of 2025 complaints.
- Dropdown (top right): "All complaints" + the 10 most common complaint types.
- Time slider: drag both ends to choose a date range. "Play" steps through the range.
- Under the map: complaints per day, and complaints by borough.

Files: `app.py` (the website), `queries.py` (ALL the SQL), `03_indexes_for_map.sql` (speed-up, optional).

## One-time setup
1. Unzip this folder, open Terminal, and go into it:
   `cd ~/Downloads/nyc311_app`   (use your real folder path)
2. Create a private Python environment and install the tools:
   ```
   python3 -m venv .venv
   source .venv/bin/activate
   pip install -r requirements.txt
   ```
3. Create your password file:
   ```
   cp .streamlit/secrets.toml.example .streamlit/secrets.toml
   open -e .streamlit/secrets.toml
   ```
   Put your MySQL password after `password =`, save, close. Never upload this file to GitHub (`.gitignore` already blocks it).
4. (Optional, recommended) In Workbench, open and run `03_indexes_for_map.sql`. It may take a few minutes.

## Every time
```
cd ~/Downloads/nyc311_app
source .venv/bin/activate
streamlit run app.py
```
Your browser opens at http://localhost:8501. If Terminal asks for an email the first time, press Enter to skip.
Stop the app with Control+C in Terminal.

## If something goes wrong
- "Could not read the database": wrong password/host in `secrets.toml`, MySQL not running, or `02_link_tables.sql` not run.
- `pip install` fails: send me the last 10 lines of the error.
- Map is slow: run step 4, and avoid "All complaints" over the whole year (pick a month first).
- Map colors are relative to the busiest area on screen, so compare the "Complaints in range" number between ranges.

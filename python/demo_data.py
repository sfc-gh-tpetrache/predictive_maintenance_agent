"""Synthetic data generation for the predictive-maintenance demo.

Modular so it can be imported both by the training notebook (in a git-backed
Snowflake Workspace) and by local scripts. Adapted from
michaelgorkow/snowflake-ai-demos (parametrized on database/schema; does not
recreate the schema, so an existing stage survives regeneration).
"""

from __future__ import annotations

from datetime import datetime, timedelta, date

import numpy as np
import pandas as pd
from snowflake.snowpark import functions as F


def create_timeseries_dataframe(start_date: str, end_date: str, feature_drift_date: str):
    """Hourly sensor series with monthly anomaly build-ups ending in failures.

    Sensors sit in [0, 1] before ``feature_drift_date`` and drift to [1, 3] after.
    Returns (sensor_df, anomaly_periods_df).
    """
    start = datetime.strptime(start_date, "%Y-%m-%d")
    end = datetime.strptime(end_date, "%Y-%m-%d")
    drift = datetime.strptime(feature_drift_date, "%Y-%m-%d")

    timestamps = []
    current = start.replace(minute=0, second=0, microsecond=0)
    while current <= end:
        timestamps.append(current.replace(minute=np.random.randint(0, 60)))
        current += timedelta(hours=1)
    n = len(timestamps)

    s1, s2, s3 = np.zeros(n), np.zeros(n), np.zeros(n)
    s1[0], s2[0], s3[0] = np.random.uniform(0, 1), np.random.uniform(0, 1), np.random.uniform(0, 1)
    noise = 0.05

    def bound(v, lo, hi):
        if v < lo:
            return 2 * lo - v
        if v > hi:
            return 2 * hi - v
        return v

    for i in range(1, n):
        lo, hi = (0, 1) if timestamps[i] < drift else (1, 3)
        s1[i] = bound(s1[i - 1] + np.random.normal(0, noise), lo, hi)
        s2[i] = bound(s2[i - 1] + np.random.normal(0, noise), lo, hi)
        s3[i] = bound(s3[i - 1] + np.random.normal(0, noise), lo, hi)

    periods = []
    month = start.replace(day=1, hour=0, minute=0, second=0, microsecond=0)
    while month <= end:
        nxt = month.replace(year=month.year + 1, month=1) if month.month == 12 else month.replace(month=month.month + 1)
        last_day = (nxt - timedelta(days=1)).day
        a_start = month.replace(day=np.random.randint(1, last_day + 1))
        a_end = min(a_start + timedelta(days=int(np.random.choice([3, 4]))), end)
        if a_start <= end:
            periods.append((a_start, a_end))
        month = nxt

    for a_start, a_end in periods:
        idxs = [i for i, ts in enumerate(timestamps) if a_start <= ts <= a_end]
        if not idxs:
            continue
        before = a_start < drift
        m = len(idxs)
        for j, idx in enumerate(idxs):
            prog = j / (m - 1) if m > 1 else 1.0
            lo, hi = (0, 1) if timestamps[idx] < drift else (1, 3)
            if before:
                s1[idx] = np.clip((1 - prog) * 0.5 + np.random.normal(0, 0.1), lo, hi)
                s2[idx] = np.clip((1 - prog) * 0.5 + np.random.normal(0, 0.1), lo, hi)
                s3[idx] = np.clip(0.5 + prog * 0.5 + np.random.normal(0, 0.1), lo, hi)
            else:
                s1[idx] = np.clip(3 - prog * 2 + np.random.normal(0, 0.2), lo, hi)
                s2[idx] = np.clip(1 + prog * 2 + np.random.normal(0, 0.2), lo, hi)
                s3[idx] = np.clip(1 + prog * 2 + np.random.normal(0, 0.2), lo, hi)

    df = pd.DataFrame({"SENSOR_TIMESTAMP": timestamps, "SENSOR_1": s1, "SENSOR_2": s2, "SENSOR_3": s3})
    df = df.sort_values("SENSOR_TIMESTAMP").reset_index(drop=True)
    return df, pd.DataFrame(periods, columns=["ANOMALY_START", "ANOMALY_END"])


def materialize_window(session, database, schema, start_date, end_date, mode="overwrite"):
    """Materialize MACHINE_SENSORS / MACHINE_FAILURES for a date window."""
    (session.table(f"{database}.{schema}._MACHINE_SENSORS_DEMO_DATA")
        .filter(F.col("SENSOR_TIMESTAMP").between(start_date, end_date))
        .write.save_as_table(f"{database}.{schema}.MACHINE_SENSORS", mode=mode))
    (session.table(f"{database}.{schema}._MACHINE_FAILURES_DEMO_DATA")
        .filter(F.col("DATE").between(start_date, end_date))
        .write.save_as_table(f"{database}.{schema}.MACHINE_FAILURES", mode=mode))


def generate_demo_data(session, database, schema, machines=200,
                       start_date="2025-01-01", feature_drift_date="2025-06-01",
                       initial_end_date="2025-04-01"):
    """Generate DIM_MACHINES + sensor/failure demo tables into database.schema.

    Does not create/replace the schema, so a pre-existing stage is preserved.
    """
    end_date = date.today().isoformat()
    machine_ids = [f"MACHINE_{i:04d}" for i in range(machines)]

    session.write_pandas(pd.DataFrame(machine_ids, columns=["MACHINE_ID"]),
                         database=database, schema=schema, table_name="DIM_MACHINES",
                         auto_create_table=True, overwrite=True)
    session.sql(f"ALTER TABLE {database}.{schema}.DIM_MACHINES ADD PRIMARY KEY (MACHINE_ID);").collect()

    sensors, targets = [], []
    print(f"Generating {machines} machines ({start_date} -> {end_date}) ...")
    for mid in machine_ids:
        df, periods = create_timeseries_dataframe(start_date, end_date, feature_drift_date)
        df["MACHINE_ID"] = mid
        sensors.append(df)
        periods["MACHINE_ID"] = mid
        targets.append(periods)

    sensors_df = pd.concat(sensors)[["MACHINE_ID", "SENSOR_TIMESTAMP", "SENSOR_1", "SENSOR_2", "SENSOR_3"]].reset_index(drop=True)
    targets_df = pd.concat(targets)[["MACHINE_ID", "ANOMALY_END"]].rename(columns={"ANOMALY_END": "DATE"})
    targets_df["DATE"] = targets_df["DATE"].dt.date
    targets_df["FAILURE"] = 1
    targets_df = targets_df.reset_index(drop=True)

    session.write_pandas(sensors_df, database=database, schema=schema, table_name="_MACHINE_SENSORS_DEMO_DATA",
                         auto_create_table=True, use_logical_type=True, overwrite=True)
    session.write_pandas(targets_df, database=database, schema=schema, table_name="_MACHINE_FAILURES_DEMO_DATA",
                         auto_create_table=True, use_logical_type=True, overwrite=True)

    materialize_window(session, database, schema, start_date, initial_end_date)
    print("Demo data ready.")

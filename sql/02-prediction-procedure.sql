-- ---------------------------------------------------------
-- Custom tool - PREDICT_MACHINE_FAILURE stored procedure
-- ---------------------------------------------------------
-- Runs in the warehouse (AI_WH). Given an exact MACHINE_ID, it:
--   1. builds the 3-day lag features for the machine's latest date,
--   2. loads PREDICTIVE_MAINTENANCE_MODEL @ PRODUCTION from the Model
--      Registry and runs inference,
--   3. returns a small JSON string the agent interprets and relays as text.
--
-- No external dependencies: uses Snowflake Anaconda packages only.
-- The agent calls this as a custom (generic) tool with MACHINE_ID resolved
-- by the machine-lookup Cortex Search tool.
-- ---------------------------------------------------------

USE SCHEMA PREDICTIVE_MAINTENANCE_DEMO.IOT;

CREATE OR REPLACE PROCEDURE PREDICTIVE_MAINTENANCE_DEMO.IOT.PREDICT_MACHINE_FAILURE(MACHINE_ID STRING)
  RETURNS STRING
  LANGUAGE PYTHON
  RUNTIME_VERSION = '3.10'
  PACKAGES = ('snowflake-snowpark-python', 'snowflake-ml-python', 'xgboost', 'pandas')
  HANDLER = 'main'
AS
$$
import json
from snowflake.snowpark import functions as F

DATABASE = "PREDICTIVE_MAINTENANCE_DEMO"
SCHEMA = "IOT"
MODEL_NAME = "PREDICTIVE_MAINTENANCE_MODEL"
MODEL_ALIAS = "PRODUCTION"
SENSOR_COLS = ["SENSOR_1", "SENSOR_2", "SENSOR_3"]
DAILY_COLS = [f"{c}_DAILY_AVERAGE" for c in SENSOR_COLS]
N_LAGS = 3
MIN_HISTORY_DAYS = N_LAGS + 1


def main(session, machine_id):
    daily = (
        session.table(f"{DATABASE}.{SCHEMA}.MACHINE_SENSORS")
        .filter(F.col("MACHINE_ID") == machine_id)
        .with_column("DATE", F.date_trunc("DAY", "SENSOR_TIMESTAMP").cast("date"))
        .group_by("MACHINE_ID", "DATE")
        .agg(*[F.avg(c).alias(f"{c}_DAILY_AVERAGE") for c in SENSOR_COLS])
    )

    n_days = daily.count()
    if n_days == 0:
        return json.dumps({"machine_id": machine_id, "status": "not_found"})
    if n_days < MIN_HISTORY_DAYS:
        return json.dumps({"machine_id": machine_id, "status": "insufficient_history",
                           "days_available": int(n_days), "days_required": MIN_HISTORY_DAYS})

    lagged = (
        daily.analytics.compute_lag(
            cols=DAILY_COLS, lags=list(range(1, N_LAGS + 1)),
            order_by=["DATE"], group_by=["MACHINE_ID"],
        )
        .drop(DAILY_COLS)
    )
    as_of_date = lagged.agg(F.max("DATE").alias("D")).collect()[0]["D"]
    feature_row = lagged.filter(F.col("DATE") == F.lit(as_of_date))

    from snowflake.ml.registry import Registry
    registry = Registry(session=session, database_name=DATABASE, schema_name=SCHEMA)
    model = registry.get_model(MODEL_NAME).version(MODEL_ALIAS)
    prediction = model.run(feature_row, function_name="predict")
    verdict = int(prediction.select("FAILURE_IN_1_DAY_PREDICTION").collect()[0][0])

    return json.dumps({
        "machine_id": machine_id,
        "as_of_date": str(as_of_date),
        "failure_in_1_day": verdict,
        "meaning": (f"As of {as_of_date} (the latest available sensor date, which may be "
                    f"earlier than today), the model predicts this machine is likely to "
                    f"FAIL within the following day."
                    if verdict == 1 else
                    f"As of {as_of_date} (the latest available sensor date, which may be "
                    f"earlier than today), the model predicts no failure for this machine "
                    f"within the following day."),
        "status": "ok",
    })
$$;

-- Sanity check
SHOW PROCEDURES LIKE 'PREDICT_MACHINE_FAILURE' IN SCHEMA PREDICTIVE_MAINTENANCE_DEMO.IOT;

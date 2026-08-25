# Predictive Maintenance Agent

A Snowflake Cortex Agent for IoT predictive maintenance. It combines:

- **Cortex Analyst** over a semantic view (`MACHINE_MAINTENANCE`) for natural-language
  questions about machines, sensors, and failures.
- A **`machine-lookup` Cortex Search tool** that resolves/validates a `MACHINE_ID`.
- A **custom tool** (`PREDICT_MACHINE_FAILURE` stored procedure) that runs the trained
  XGBoost model (`PREDICTIVE_MAINTENANCE_MODEL`, `PRODUCTION` alias) **in the warehouse**
  and returns a small JSON result.
- An **instructions-only skill** (`predictive-maintenance-prediction`) that tells the
  agent how to resolve the machine, call the custom tool, and explain the result in text.

Everything is created in a single schema: `PREDICTIVE_MAINTENANCE_DEMO.IOT`.

## Architecture

```mermaid
flowchart TD
    User["User in Cowork / Snowsight Agents"] --> Agent["PREDICTIVE_MAINTENANCE_AGENT"]

    Agent -->|"data Q and A"| Analyst["Cortex Analyst tool: machine-maintenance-data"]
    Agent -->|"resolve exact MACHINE_ID"| Lookup["Cortex Search tool: machine-lookup"]
    Agent -->|"failure risk / health check"| Skill["Skill: predictive-maintenance-prediction"]

    Analyst --> SV["Semantic view: MACHINE_MAINTENANCE"]
    SV --> Tables[("MACHINE_SENSORS / MACHINE_FAILURES / DIM_MACHINES")]

    Lookup --> Search["Cortex Search service: MACHINE_ID_SEARCH"]
    Search --> Dim[("DIM_MACHINES")]

    Skill -->|"calls with resolved MACHINE_ID"| Proc["Custom tool: PREDICT_MACHINE_FAILURE (stored procedure, AI_WH)"]
    Proc -->|"reads latest readings, builds 3-day lag features"| Sensors[("MACHINE_SENSORS")]
    Proc -->|"model.run in AI_WH"| Model[("Model Registry: PREDICTIVE_MAINTENANCE_MODEL @ PRODUCTION")]

    Notebook["train.ipynb (offline, one-time)"] -->|"registers"| Model
    Notebook -->|"builds"| FS[("Feature Store: MACHINE_SENSORS_LAG_FEATURES")]
```

Flow: the agent routes data questions to Cortex Analyst; for a specific machine it first
resolves the exact `MACHINE_ID` via `machine-lookup`, then the prediction skill calls the
`PREDICT_MACHINE_FAILURE` stored procedure, which builds the lag features and runs the
registered model in the warehouse and returns a plain-text verdict.


## Prerequisites

- A Snowflake connection in `~/.snowflake/connections.toml`. Scripts default to the
  connection named `oregon_tp`; override with `SNOWFLAKE_CONNECTION_NAME`.
- Warehouse `AI_WH`.
- Role with `SNOWFLAKE.CORTEX_USER`.
- Python packages (local runs): `snowflake-snowpark-python[pandas]`,
  `snowflake-ml-python`, `pandas`, `numpy`, `xgboost`. In a Snowflake notebook, select
  these from the Anaconda package picker instead. The `PREDICT_MACHINE_FAILURE` procedure
  uses Snowflake Anaconda packages (no external/PyPI dependencies).

No packaging/install step is needed. The notebook and scripts import the local
`demo_data` / `session` modules by adding `python/` to `sys.path`.

## Run order

1. `sql/00-setup.sql` — database, schema, skill stage, grants.
2. `notebooks/train.ipynb` — generate data, build features, train + register the
   `PRODUCTION` model. Runs in Snowsight or locally (Jupyter).
3. `sql/01-semantic-view.sql` — `MACHINE_ID_SEARCH` service + `MACHINE_MAINTENANCE`
   semantic view.
4. `sql/02-prediction-procedure.sql` — `PREDICT_MACHINE_FAILURE` custom-tool procedure.
5. `sql/03-upload-skill.sql` — upload the instructions-only skill to the stage. This uses
   `PUT`, which is **client-side**, so run it with SnowSQL or the Snowflake CLI
   (`snow sql -f sql/03-upload-skill.sql -c oregon_tp`), not the Snowsight worksheet.
   (Adjust the `file://` path if your repo lives elsewhere.)
6. `sql/04-agent.sql` — create the agent wiring all three tools + the skill.

## Layout

```
sql/00-setup.sql
sql/01-semantic-view.sql
sql/02-prediction-procedure.sql
sql/03-upload-skill.sql
sql/04-agent.sql
notebooks/train.ipynb
python/session.py              # shared dual auto-detect session (used by the notebook)
python/demo_data.py            # data generation (imported by the notebook)
agent-skills/predictive-maintenance-prediction/SKILL.md
```

## Testing the agent

After step 6, open the agent (Snowsight → AI & ML → Agents, or Cowork) and
try these three questions. Together they exercise every tool:

1. **Semantic view (Cortex Analyst):**
   > How many machine failures happened in 2025, and which 5 machines had the most?

   Should route to the `machine-maintenance-data` tool and return SQL-backed numbers over
   `MACHINE_MAINTENANCE`.

2. **Machine lookup + prediction skill/custom tool:**
   > Will machine 12 fail in the next day?

   Should use `machine-lookup` to resolve `machine 12` → `MACHINE_0012`, call the
   `predict_machine_failure` custom tool, then follow the
   `predictive-maintenance-prediction` skill to answer in plain text.

3. **Both tools in one turn:**
   > Give me a health check for MACHINE_0185 and how many times has it failed historically?

   Should call `predict_machine_failure` (via the skill) for the failure-risk verdict AND
   the `machine-maintenance-data` semantic view for the historical failure count.

4. **Follow-up (multi-turn) — what drives the prediction:**
   > Now give me the recent sensor readings for that machine so I can see what's driving the prediction.

   A follow-up to the prediction. Should use the `machine-maintenance-data` (Cortex
   Analyst) tool to return recent `SENSOR_1/2/3` readings (or their daily averages) for the
   machine, showing the sensor drift behind the failure verdict.

   Example output:

   ![Recent sensor readings driving the prediction](image.png)

5. **A machine that should be predicted to fail:**
   > Will MACHINE_0185 fail in the next day?

   `MACHINE_0185` has a failure on 2025-04-01 (the day after the latest loaded sensor
   date), so once the model is registered the tool should return a failure prediction
   (`failure_in_1_day = 1`) as of 2025-03-31. Good positive-case demo. Other such machines:
   MACHINE_0040, MACHINE_0074, MACHINE_0115, MACHINE_0141, MACHINE_0144.





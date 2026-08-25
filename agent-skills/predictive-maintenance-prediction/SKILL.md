---
name: predictive-maintenance-prediction
description: "Answer machine failure-risk and health-check questions for a specific machine. Resolves the machine to an exact MACHINE_ID, calls the PREDICT_MACHINE_FAILURE custom tool (which runs the trained model in the warehouse), and explains the result in plain text. Triggers: failure risk, will machine X fail, predict maintenance, predict failure, machine health, machine health check, health check, healthcheck, check the health of machine X, is machine X going to fail, is machine X ok, maintenance prediction, failure prediction."
---

# Predictive Maintenance — Machine Failure Prediction

## Purpose
Give a plain-text answer to "will this machine fail?" style questions for a single
machine. The actual model call is done by the **`predict_machine_failure` custom tool**
(a stored procedure that runs in the warehouse and calls the trained
`PREDICTIVE_MAINTENANCE_MODEL`). This skill only tells the agent how to resolve the
machine, invoke that tool, and interpret its result. There is no code to run here and no
report file — the answer is text only.

## Instructions
When a user asks whether a machine will fail, or for a machine's failure risk / health:

1. **Resolve the exact machine id.** Use the `machine-lookup` tool (Cortex Search over
   `MACHINE_ID`) to turn the user's reference (e.g. "machine 12") into the exact stored id
   (e.g. `MACHINE_0012`). **Do NOT guess.** If no match is found, tell the user the machine
   was not found and stop.
2. **Call the prediction tool.** Invoke the `predict_machine_failure` custom tool with the
   resolved `MACHINE_ID`.
3. **Interpret the JSON result** and reply in plain text:
   - `status = "ok"`: state whether a failure is predicted in the next day
     (`failure_in_1_day` = 1 means a failure is likely; 0 means no failure predicted).
     **Always state the `as_of_date` and make clear the prediction is based on the latest
     available sensor data, which may be earlier than today** (the model looks 1 day ahead
     of `as_of_date`, i.e. the most recent date with sensor readings — not the current
     calendar date). Keep it to 1-2 sentences.
   - `status = "not_found"`: tell the user that machine id has no data; ask them to
     re-check the machine.
   - `status = "insufficient_history"`: explain there isn't enough recent sensor history
     (fewer than `days_required` days) to make a prediction.
4. Do not expose raw JSON, SQL, or internal identifiers unless the user asks for detail.

## Output
A short, plain-text verdict for the machine (failure likely / no failure predicted within
1 day of the `as_of_date`), explicitly stating the `as_of_date` and that it reflects the
latest available sensor data rather than necessarily today. No files or charts.

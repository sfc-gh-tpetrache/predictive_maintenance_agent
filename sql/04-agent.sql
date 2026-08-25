-- ---------------------------------------------------------
-- Cortex Agent - Predictive Maintenance Agent
-- ---------------------------------------------------------
-- Run LAST, after:
--   sql/00-setup.sql, notebooks/train.ipynb, sql/01-semantic-view.sql,
--   sql/02-prediction-procedure.sql, python/03_upload_skill.py
-- (the spec references the semantic view, search service, procedure, and
--  the skill on the stage, which must already exist).
--
-- Tools:
--   * machine-maintenance-data (Cortex Analyst) -> semantic view MACHINE_MAINTENANCE
--   * machine-lookup (Cortex Search) -> resolve exact MACHINE_ID
--   * predict_machine_failure (custom/generic) -> PREDICT_MACHINE_FAILURE stored proc
-- Skill:
--   * predictive-maintenance-prediction -> interpret the prediction as plain text
-- ---------------------------------------------------------

USE SCHEMA PREDICTIVE_MAINTENANCE_DEMO.IOT;

CREATE OR REPLACE AGENT PREDICTIVE_MAINTENANCE_DEMO.IOT.PREDICTIVE_MAINTENANCE_AGENT
  COMMENT = 'Predictive maintenance agent: data Q&A, machine lookup, and failure prediction.'
  PROFILE = '{"display_name": "Predictive Maintenance Agent"}'
  FROM SPECIFICATION
$$
{
  "models": { "orchestration": "auto" },
  "instructions": {
    "orchestration": "You help with industrial machine predictive maintenance.\n- For questions about the data (counts of failures, sensor averages, machines, trends over time), use the machine-maintenance-data (Cortex Analyst) tool.\n- Whenever a question refers to a specific machine, first use the machine-lookup tool to resolve the exact MACHINE_ID (e.g. 'machine 12' -> 'MACHINE_0012'). Do not guess the id.\n- For failure-risk / 'will it fail' / machine-health questions, call the predict_machine_failure custom tool with the resolved MACHINE_ID, then follow the predictive-maintenance-prediction skill to explain the result in plain text.",
    "response": "Be concise and use plain text. Do not show raw JSON, SQL, or internal ids unless asked.",
    "sample_questions": [
      { "question": "How many machine failures happened in 2025?" },
      { "question": "Will machine 12 fail in the next day?" },
      { "question": "Will MACHINE_0185 fail in the next day?" },
      { "question": "Give me a health check for MACHINE_0001." }
    ]
  },
  "tools": [
    {
      "tool_spec": {
        "type": "cortex_analyst_text_to_sql",
        "name": "machine-maintenance-data",
        "description": "Answers questions about machines, sensor readings, and failure events."
      }
    },
    {
      "tool_spec": {
        "type": "cortex_search",
        "name": "machine-lookup",
        "description": "Resolves a user's machine reference to the exact MACHINE_ID stored in the system."
      }
    },
    {
      "tool_spec": {
        "type": "generic",
        "name": "predict_machine_failure",
        "description": "Predict whether a specific machine will fail within the next day using the trained model (runs in the warehouse). Input: the exact MACHINE_ID.",
        "input_schema": {
          "type": "object",
          "properties": {
            "MACHINE_ID": {
              "type": "string",
              "description": "Exact machine identifier, e.g. MACHINE_0001."
            }
          },
          "required": ["MACHINE_ID"]
        }
      }
    }
  ],
  "tool_resources": {
    "machine-maintenance-data": {
      "semantic_view": "PREDICTIVE_MAINTENANCE_DEMO.IOT.MACHINE_MAINTENANCE",
      "execution_environment": { "type": "warehouse", "warehouse": "AI_WH" }
    },
    "machine-lookup": {
      "search_service": "PREDICTIVE_MAINTENANCE_DEMO.IOT.MACHINE_ID_SEARCH",
      "id_column": "MACHINE_ID",
      "title_column": "MACHINE_ID",
      "max_results": 5,
      "columns_and_descriptions": {
        "MACHINE_ID": {
          "description": "Machine identifier, e.g. MACHINE_0001.",
          "type": "string",
          "searchable": true,
          "filterable": false
        }
      }
    },
    "predict_machine_failure": {
      "type": "procedure",
      "identifier": "PREDICTIVE_MAINTENANCE_DEMO.IOT.PREDICT_MACHINE_FAILURE",
      "name": "PREDICT_MACHINE_FAILURE(VARCHAR)",
      "execution_environment": { "type": "warehouse", "warehouse": "AI_WH" }
    }
  },
  "skills": [
    {
      "name": "predictive-maintenance-prediction",
      "description": "Answer machine failure-risk and health-check questions for a specific machine. Resolves the machine to an exact MACHINE_ID, calls the predict_machine_failure custom tool (which runs the trained model in the warehouse), and explains the result in plain text. Triggers: failure risk, will machine X fail, predict maintenance, predict failure, machine health, machine health check, health check, healthcheck, is machine X going to fail, is machine X ok, maintenance prediction, failure prediction.",
      "source": {
        "type": "STAGE",
        "path": "@PREDICTIVE_MAINTENANCE_DEMO.IOT.SKILL_STAGE/skills/predictive-maintenance-prediction"
      }
    }
  ]
}
$$;

-- Sanity check
DESCRIBE AGENT PREDICTIVE_MAINTENANCE_DEMO.IOT.PREDICTIVE_MAINTENANCE_AGENT;

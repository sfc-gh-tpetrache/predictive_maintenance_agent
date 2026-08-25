-- ---------------------------------------------------------
-- Upload the instructions-only skill to the skill stage
-- ---------------------------------------------------------
-- PUT is a SQL command, but it is executed CLIENT-SIDE: it reads a file from
-- the machine running the client, so it works from SnowSQL, the Snowflake CLI
-- (`snow sql -f sql/03-upload-skill.sql`), or the Python connector -- NOT from
-- the Snowsight worksheet UI (use the stage UI's Upload button there instead).
--
-- The file:// path below is absolute for this repo. If you cloned the repo
-- elsewhere, adjust the path (or run from the repo root and use the relative
-- form shown in the comment).
-- ---------------------------------------------------------

USE SCHEMA PREDICTIVE_MAINTENANCE_DEMO.IOT;

PUT file:///Users/tpetrache/dev/predictive_maintenance_agent/agent-skills/predictive-maintenance-prediction/SKILL.md
  @PREDICTIVE_MAINTENANCE_DEMO.IOT.SKILL_STAGE/skills/predictive-maintenance-prediction/
  AUTO_COMPRESS = FALSE
  OVERWRITE = TRUE;

-- Relative form (run from the repo root):
-- PUT file://agent-skills/predictive-maintenance-prediction/SKILL.md
--   @PREDICTIVE_MAINTENANCE_DEMO.IOT.SKILL_STAGE/skills/predictive-maintenance-prediction/
--   AUTO_COMPRESS = FALSE OVERWRITE = TRUE;

-- Verify
LS @PREDICTIVE_MAINTENANCE_DEMO.IOT.SKILL_STAGE/skills/predictive-maintenance-prediction/;

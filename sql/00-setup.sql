-- ============================================================
-- Predictive Maintenance Agent — Environment Setup
-- ------------------------------------------------------------
-- Creates the new project database, single schema, skill stage,
-- and grants required for Cortex Analyst / Cortex Search / the
-- prediction custom tool (a warehouse stored procedure).
--
-- Reuses existing account infrastructure: warehouse AI_WH.
-- ============================================================

USE ROLE ACCOUNTADMIN;

-- 1. Database + single schema -------------------------------------------------
CREATE DATABASE IF NOT EXISTS PREDICTIVE_MAINTENANCE_DEMO;
CREATE SCHEMA IF NOT EXISTS PREDICTIVE_MAINTENANCE_DEMO.IOT;

-- 2. Warehouse (reused; create if missing) ------------------------------------
CREATE WAREHOUSE IF NOT EXISTS AI_WH
  WITH WAREHOUSE_SIZE = 'X-SMALL'
  AUTO_SUSPEND = 60
  AUTO_RESUME = TRUE;

-- 3. Skill stage (hosts the instructions-only prediction skill) ---------------
CREATE STAGE IF NOT EXISTS PREDICTIVE_MAINTENANCE_DEMO.IOT.SKILL_STAGE
  DIRECTORY = (ENABLE = TRUE)
  ENCRYPTION = (TYPE = 'SNOWFLAKE_SSE');

-- 4. Grants for AI features ---------------------------------------------------
-- Cortex (Analyst / Search / LLM functions). The prediction custom tool runs as
-- a Snowpark stored procedure in the warehouse using Snowflake Anaconda packages
-- (snowflake-ml-python, xgboost) - no PyPI/external-access needed.
GRANT DATABASE ROLE SNOWFLAKE.CORTEX_USER TO ROLE ACCOUNTADMIN;

-- 5. Sanity check -------------------------------------------------------------
SHOW STAGES LIKE 'SKILL_STAGE' IN SCHEMA PREDICTIVE_MAINTENANCE_DEMO.IOT;

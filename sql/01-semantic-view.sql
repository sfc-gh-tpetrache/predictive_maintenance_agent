-- ---------------------------------------------------------
-- Cortex Search + Semantic View - Machine Maintenance
-- ---------------------------------------------------------
-- Run AFTER notebooks/train.ipynb (needs the MACHINE_* tables).
--
-- This script creates:
--   * MACHINE_ID_SEARCH - a Cortex Search Service over machine IDs
--     for fuzzy / literal resolution ("machine 12" -> MACHINE_0012).
--     It backs both the MACHINE_ID dimension below and the agent's
--     machine-lookup tool.
--   * MACHINE_MAINTENANCE - a business-friendly semantic view over
--     DIM_MACHINES, MACHINE_SENSORS, and MACHINE_FAILURES. It defines
--     tables, relationships, facts, dimensions, and metrics, and wires
--     the MACHINE_ID dimension to the Cortex Search Service. Used by
--     Cortex Analyst to translate natural-language questions into SQL.
-- ---------------------------------------------------------

use schema PREDICTIVE_MAINTENANCE_DEMO.IOT;

-- Cortex Search Service for machine-id resolution
create or replace cortex search service PREDICTIVE_MAINTENANCE_DEMO.IOT.MACHINE_ID_SEARCH
  on MACHINE_ID
  warehouse = AI_WH
  target_lag = '1 hour'
  as (
    select distinct MACHINE_ID
    from PREDICTIVE_MAINTENANCE_DEMO.IOT.DIM_MACHINES
  );

create or replace semantic view PREDICTIVE_MAINTENANCE_DEMO.IOT.MACHINE_MAINTENANCE
	tables (
		DIM_MACHINES as PREDICTIVE_MAINTENANCE_DEMO.IOT.DIM_MACHINES primary key (MACHINE_ID) comment='One row per industrial machine being monitored.',
		MACHINE_SENSORS as PREDICTIVE_MAINTENANCE_DEMO.IOT.MACHINE_SENSORS comment='Hourly readings for three sensors per machine.',
		MACHINE_FAILURES as PREDICTIVE_MAINTENANCE_DEMO.IOT.MACHINE_FAILURES comment='One row per machine failure event on a given date.'
	)
	relationships (
		SENSORS_TO_MACHINES as MACHINE_SENSORS(MACHINE_ID) references DIM_MACHINES(MACHINE_ID),
		FAILURES_TO_MACHINES as MACHINE_FAILURES(MACHINE_ID) references DIM_MACHINES(MACHINE_ID)
	)
	facts (
		MACHINE_SENSORS.SENSOR_1 as SENSOR_1 comment='Sensor 1 raw reading.',
		MACHINE_SENSORS.SENSOR_2 as SENSOR_2 comment='Sensor 2 raw reading.',
		MACHINE_SENSORS.SENSOR_3 as SENSOR_3 comment='Sensor 3 raw reading.',
		MACHINE_FAILURES.FAILURE as FAILURE comment='Failure flag (1 = a failure occurred on DATE).'
	)
	dimensions (
		DIM_MACHINES.MACHINE_ID as MACHINE_ID comment='Unique machine identifier (e.g. MACHINE_0001). Primary key of this dimension.' with cortex search service PREDICTIVE_MAINTENANCE_DEMO.IOT.MACHINE_ID_SEARCH,
		MACHINE_SENSORS.SENSOR_TIMESTAMP as SENSOR_TIMESTAMP comment='Timestamp (hourly) of a sensor reading.',
		MACHINE_FAILURES.FAILURE_DATE as DATE comment='Calendar date of a failure event.'
	)
	metrics (
		MACHINE_FAILURES.TOTAL_FAILURES as SUM(MACHINE_FAILURES.FAILURE) comment='Total number of failure events.',
		DIM_MACHINES.MACHINE_COUNT as COUNT(DISTINCT DIM_MACHINES.MACHINE_ID) comment='Number of distinct machines.',
		MACHINE_SENSORS.AVG_SENSOR_1 as AVG(MACHINE_SENSORS.SENSOR_1) comment='Average of sensor 1 readings.',
		MACHINE_SENSORS.AVG_SENSOR_2 as AVG(MACHINE_SENSORS.SENSOR_2) comment='Average of sensor 2 readings.',
		MACHINE_SENSORS.AVG_SENSOR_3 as AVG(MACHINE_SENSORS.SENSOR_3) comment='Average of sensor 3 readings.'
	)
	comment='Tracks machine sensor readings and failure events. Enables analysis of failures per machine over time and sensor behaviour, and supports predictive-maintenance questions.';

-- Sanity checks
show cortex search services like 'MACHINE_ID_SEARCH' in schema PREDICTIVE_MAINTENANCE_DEMO.IOT;
show semantic views like 'MACHINE_MAINTENANCE' in schema PREDICTIVE_MAINTENANCE_DEMO.IOT;

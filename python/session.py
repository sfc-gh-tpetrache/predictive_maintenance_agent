"""Shared Snowflake session bootstrap (dual auto-detect).

Order of resolution:
1. Try ``get_active_session()`` — works inside a Snowflake Notebook / Snowsight
   where a session already exists.
2. Fall back to a local Snowpark session built from ``connections.toml``.

The local connection name can be overridden with the ``SNOWFLAKE_CONNECTION_NAME``
environment variable; otherwise it defaults to ``oregon_tp``.
"""

from __future__ import annotations

import os

from snowflake.snowpark import Session

DEFAULT_CONNECTION_NAME = "oregon_tp"

# Project-wide object names, imported by the build scripts.
DATABASE = "PREDICTIVE_MAINTENANCE_DEMO"
SCHEMA = "IOT"
WAREHOUSE = "AI_WH"


def get_session() -> Session:
    """Return an active Snowpark session, in-Snowflake or local."""
    try:
        from snowflake.snowpark.context import get_active_session

        return get_active_session()
    except Exception:
        connection_name = os.environ.get(
            "SNOWFLAKE_CONNECTION_NAME", DEFAULT_CONNECTION_NAME
        )
        return Session.builder.config("connection_name", connection_name).create()


if __name__ == "__main__":
    session = get_session()
    row = session.sql(
        "SELECT CURRENT_ACCOUNT() AS account, CURRENT_ROLE() AS role, "
        "CURRENT_WAREHOUSE() AS warehouse"
    ).collect()[0]
    print(f"Connected. account={row['ACCOUNT']} role={row['ROLE']} "
          f"warehouse={row['WAREHOUSE']}")

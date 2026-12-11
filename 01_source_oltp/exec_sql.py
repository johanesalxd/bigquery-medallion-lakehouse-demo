#!/usr/bin/env python3
"""
exec_sql.py - Lightweight PostgreSQL SQL runner using psycopg2.
Used by bootstrap_db.sh to execute schema and DDL scripts without requiring native psql.
"""

import os
import sys
import psycopg2


def main():
    if len(sys.argv) < 2:
        print("Usage: exec_sql.py <sql_file_or_dash> [db_host] [db_port] [db_name] [db_user] [db_pass]")
        sys.exit(1)

    target = sys.argv[1]
    db_host = sys.argv[2] if len(sys.argv) > 2 else os.getenv("DB_HOST", "127.0.0.1")
    db_port = int(sys.argv[3]) if len(sys.argv) > 3 else int(os.getenv("DB_PORT", "5432"))
    db_name = sys.argv[4] if len(sys.argv) > 4 else os.getenv("DB_NAME", "booking_oltp")
    db_user = sys.argv[5] if len(sys.argv) > 5 else os.getenv("DB_USER", "postgres")
    db_pass = sys.argv[6] if len(sys.argv) > 6 else os.getenv("PGPASSWORD", "")

    if target == "-":
        sql = sys.stdin.read()
    else:
        with open(target, "r") as f:
            sql = f.read()

    conn = psycopg2.connect(
        host=db_host,
        port=db_port,
        dbname=db_name,
        user=db_user,
        password=db_pass
    )
    conn.autocommit = True
    cur = conn.cursor()
    cur.execute(sql)
    cur.close()
    conn.close()


if __name__ == "__main__":
    main()

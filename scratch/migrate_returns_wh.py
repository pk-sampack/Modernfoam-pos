import os
import psycopg2

DB_URL = os.getenv("DATABASE_URL")

def migrate():
    if not DB_URL:
        print("Error: DATABASE_URL environment variable not set.")
        return
    try:
        conn = psycopg2.connect(DB_URL)
        cur = conn.cursor()
        print("Adding warehouse_id to pending_returns...")
        cur.execute("ALTER TABLE pending_returns ADD COLUMN IF NOT EXISTS warehouse_id INTEGER DEFAULT 1;")
        conn.commit()
        print("Migration done.")
    except Exception as e:
        print(f"Error: {e}")
    finally:
        if 'conn' in locals(): conn.close()

if __name__ == "__main__":
    migrate()

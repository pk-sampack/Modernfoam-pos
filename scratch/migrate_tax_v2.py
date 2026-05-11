import os
import psycopg2
from psycopg2.extras import RealDictCursor

# DATABASE_URL = "postgres://user:pass@localhost:5432/db"
DB_URL = os.getenv("DATABASE_URL")

def migrate():
    if not DB_URL:
        print("Error: DATABASE_URL environment variable not set.")
        return

    try:
        conn = psycopg2.connect(DB_URL)
        cur = conn.cursor()

        print("Updating 'inventory' table...")
        cur.execute("ALTER TABLE inventory ADD COLUMN IF NOT EXISTS tax_rate FLOAT DEFAULT 0;")

        print("Updating 'sales' table...")
        cur.execute("ALTER TABLE sales ADD COLUMN IF NOT EXISTS tax_amount INTEGER DEFAULT 0;")

        print("Ensuring 'Sales Tax Payable' account exists...")
        # Check if 2100 exists
        cur.execute("SELECT id FROM chart_of_accounts WHERE account_code = '2100';")
        if not cur.fetchone():
            cur.execute("""
                INSERT INTO chart_of_accounts (account_code, account_name, account_type, is_active)
                VALUES ('2100', 'Sales Tax Payable', 'Liability', true);
            """)
            print("Created Account 2100: Sales Tax Payable")

        conn.commit()
        print("Migration completed successfully.")

    except Exception as e:
        print(f"Migration failed: {e}")
    finally:
        if 'cur' in locals(): cur.close()
        if 'conn' in locals(): conn.close()

if __name__ == "__main__":
    migrate()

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

        print("Creating 'warehouses' table...")
        cur.execute("""
            CREATE TABLE IF NOT EXISTS warehouses (
                id SERIAL PRIMARY KEY,
                name TEXT NOT NULL UNIQUE,
                address TEXT,
                is_active BOOLEAN DEFAULT true,
                created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
            );
        """)

        print("Creating 'stock_levels' table...")
        cur.execute("""
            CREATE TABLE IF NOT EXISTS stock_levels (
                id SERIAL PRIMARY KEY,
                warehouse_id INTEGER NOT NULL REFERENCES warehouses(id),
                product_id INTEGER NOT NULL REFERENCES inventory(id),
                quantity NUMERIC DEFAULT 0,
                UNIQUE(warehouse_id, product_id)
            );
        """)

        print("Creating 'stock_transfers' table...")
        cur.execute("""
            CREATE TABLE IF NOT EXISTS stock_transfers (
                id SERIAL PRIMARY KEY,
                from_warehouse_id INTEGER REFERENCES warehouses(id),
                to_warehouse_id INTEGER REFERENCES warehouses(id),
                product_id INTEGER NOT NULL REFERENCES inventory(id),
                qty NUMERIC NOT NULL,
                status TEXT DEFAULT 'Completed',
                created_by INTEGER REFERENCES users(id),
                created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
            );
        """)

        print("Adding default 'Main Warehouse'...")
        cur.execute("INSERT INTO warehouses (name) VALUES ('Main Warehouse') ON CONFLICT DO NOTHING;")
        
        # Seed stock_levels from existing inventory quantity for Main Warehouse
        cur.execute("SELECT id FROM warehouses WHERE name = 'Main Warehouse';")
        main_wh_id = cur.fetchone()[0]
        
        print("Seeding stock_levels for Main Warehouse...")
        cur.execute("""
            INSERT INTO stock_levels (warehouse_id, product_id, quantity)
            SELECT %s, id, quantity FROM inventory
            ON CONFLICT (warehouse_id, product_id) DO NOTHING;
        """, (main_wh_id,))

        conn.commit()
        print("Phase 7 Migration completed successfully.")

    except Exception as e:
        print(f"Migration failed: {e}")
    finally:
        if 'cur' in locals(): cur.close()
        if 'conn' in locals(): conn.close()

if __name__ == "__main__":
    migrate()

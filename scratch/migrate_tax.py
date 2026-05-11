from api import get_db

def migrate():
    conn = get_db()
    cur = conn.cursor()
    try:
        cur.execute('ALTER TABLE inventory ADD COLUMN IF NOT EXISTS tax_rate FLOAT DEFAULT 0;')
        conn.commit()
        print('DB Updated successfully')
    except Exception as e:
        print(f'Error: {e}')
    finally:
        cur.close()
        conn.close()

if __name__ == "__main__":
    migrate()

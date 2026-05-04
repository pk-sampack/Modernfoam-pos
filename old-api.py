from fastapi import FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel
from typing import List, Optional
import psycopg2
from psycopg2.extras import RealDictCursor
from datetime import datetime
import os # NEW IMPORT

app = FastAPI(title="Modern Foam Center API")

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"], 
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# 🚨 THE FIX: Pulls the database URL from the server safely, not the code!
DB_URL = os.getenv("DATABASE_URL")

def get_db_connection():
    return psycopg2.connect(DB_URL, cursor_factory=RealDictCursor)

# ... (Keep the rest of your api.py code exactly the same) ...
# ... (Keep all your data models and endpoints exactly the same below this) ...

# ==========================================
# 2. DATA MODELS (What the API expects to receive)
# ==========================================
class CartItem(BaseModel):
    id: int
    desc: str
    price: int
    cost_price: int
    qty: int

class CheckoutPayload(BaseModel):
    customer_phone: Optional[str] = ""
    discount_amount: int
    carriage_charge: int
    final_total: int
    cart_items: List[CartItem]


# ==========================================
# 3. API ENDPOINTS
# ==========================================

@app.get("/")
def health_check():
    return {"status": "Online", "message": "Modern Foam Center POS API is running."}

@app.get("/api/inventory")
def get_inventory():
    """Fetches all active inventory for the POS screen."""
    try:
        conn = get_db_connection()
        c = conn.cursor()
        
        # Fetch items that have stock
        c.execute("SELECT id, item_type, name, size, thickness, category, price, cost_price, quantity FROM inventory WHERE quantity > 0 ORDER BY name ASC")
        inventory_items = c.fetchall()
        
        conn.close()
        
        # Return as JSON to the Flutter App
        return {"status": "success", "data": inventory_items}
        
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

@app.post("/api/checkout")
def process_checkout(payload: CheckoutPayload):
    """Processes a sale, records items, and deducts inventory."""
    try:
        conn = get_db_connection()
        c = conn.cursor()
        
        date_now = datetime.now().strftime("%Y-%m-%d %H:%M:%S")
        
        # 1. Record the overall sale
        c.execute(
            "INSERT INTO sales (date, customer_phone, total_amount) VALUES (%s, %s, %s) RETURNING id",
            (date_now, payload.customer_phone, payload.final_total)
        )
        
        # RealDictCursor returns a dict, so we grab the 'id' by name, not by number!
        sale_result = c.fetchone()
        sale_id = sale_result['id']
        
        # 2. Record individual items & deduct stock
        for item in payload.cart_items:
            # Add to sale_items
            c.execute(
                "INSERT INTO sale_items (sale_id, item_desc, price, cost_price, qty, item_id) VALUES (%s, %s, %s, %s, %s, %s)",
                (sale_id, item.desc, item.price, item.cost_price, item.qty, item.id)
            )
            # Deduct from inventory
            c.execute(
                "UPDATE inventory SET quantity = quantity - %s WHERE id = %s",
                (item.qty, item.id)
            )
            
        conn.commit()
        conn.close()
        
        return {"status": "success", "message": "Sale completed!", "sale_id": sale_id}
        
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
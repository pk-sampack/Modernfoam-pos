from fastapi import FastAPI, HTTPException
from pydantic import BaseModel
from typing import List
import psycopg2
import os

# Initialize the API
app = FastAPI(title="Modern Foam Center API")

# Your Supabase Database Connection
DB_URL = "postgresql://postgres.bhtuuwiyncwifnxupgsl:SmwlmGPdChstQmwY@aws-1-ap-south-1.pooler.supabase.com:6543/postgres"

def get_db_connection():
    return psycopg2.connect(DB_URL)

# --- DATA MODELS ---
# These tell FastAPI what data to expect from the mobile app
class CartItem(BaseModel):
    id: int
    qty: int
    price: int
    cost_price: int
    desc: str

class CheckoutRequest(BaseModel):
    customer_phone: str
    discount_amount: int
    carriage_charge: int
    cart_items: List[CartItem]

# --- API ENDPOINTS ---

@app.get("/")
def read_root():
    return {"message": "Modern Foam Center POS API is running!"}

# 1. Get Inventory
@app.get("/api/inventory")
def get_inventory():
    try:
        conn = get_db_connection()
        c = conn.cursor()
        # Fetch all items where quantity is greater than 0
        c.execute("SELECT id, item_type, name, size, thickness, category, price, quantity FROM inventory WHERE quantity > 0 ORDER BY name ASC")
        rows = c.fetchall()
        
        # Convert database rows into a clean list of dictionaries for the mobile app
        inventory = []
        for row in rows:
            inventory.append({
                "id": row[0],
                "item_type": row[1],
                "name": row[2],
                "size": row[3],
                "thickness": row[4],
                "category": row[5],
                "price": row[6],
                "quantity": row[7]
            })
            
        conn.close()
        return {"status": "success", "data": inventory}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

# 2. Process Checkout
@app.post("/api/checkout")
def process_checkout(request: CheckoutRequest):
    try:
        conn = get_db_connection()
        c = conn.cursor()
        
        # Calculate Grand Total
        subtotal = sum(item.price * item.qty for item in request.cart_items)
        final_total = max(0, subtotal - request.discount_amount) + request.carriage_charge
        
        from datetime import datetime
        date_now = datetime.now().strftime("%Y-%m-%d %H:%M:%S")
        
        # 1. Record the Sale
        c.execute(
            "INSERT INTO sales (date, customer_phone, total_amount) VALUES (%s, %s, %s) RETURNING id", 
            (date_now, request.customer_phone, final_total)
        )
        sale_id = c.fetchone()[0]
        
        # 2. Record the Items & Deduct Inventory
        for item in request.cart_items:
            # Insert into sale_items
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
        
        return {"status": "success", "message": "Sale completed", "sale_id": sale_id, "final_total": final_total}
        
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
# api.py
from fastapi import FastAPI, HTTPException, Request
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel
from typing import List, Optional, Any
import psycopg2
from psycopg2.extras import RealDictCursor
from datetime import datetime
import os
import json
import uuid
import re
from dotenv import load_dotenv
import hashlib
import hmac
import secrets

load_dotenv()
DB_URL = os.getenv("DATABASE_URL")

app = FastAPI(title="Modern Foam Center ERP API")
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"], allow_credentials=False,
    allow_methods=["*"], allow_headers=["*"],
)

PASSWORD_SCHEME = "pbkdf2_sha256"
PBKDF2_ITERATIONS = int(os.getenv("PBKDF2_ITERATIONS", "210000"))


def hash_password(plain: str) -> str:
    if plain is None:
        raise ValueError("Password is required")
    salt = secrets.token_hex(16)
    dk = hashlib.pbkdf2_hmac("sha256", plain.encode("utf-8"), salt.encode("utf-8"), PBKDF2_ITERATIONS)
    return f"{PASSWORD_SCHEME}${PBKDF2_ITERATIONS}${salt}${dk.hex()}"


def verify_password(plain: str, stored: Optional[str]) -> bool:
    if not stored:
        return False
    if stored.startswith(f"{PASSWORD_SCHEME}$"):
        try:
            _, iters_s, salt, hash_hex = stored.split("$", 3)
            iters = int(iters_s)
            dk = hashlib.pbkdf2_hmac("sha256", plain.encode("utf-8"), salt.encode("utf-8"), iters)
            return hmac.compare_digest(dk.hex(), hash_hex)
        except Exception:
            return False
    return secrets.compare_digest(stored, plain)

def get_db():
    if not DB_URL:
        raise HTTPException(
            status_code=500,
            detail="DATABASE_URL is not set. Configure it in your Ubuntu environment/.env before starting the API.",
        )
    return psycopg2.connect(DB_URL, cursor_factory=RealDictCursor)

def now_str():
    return datetime.now().strftime("%Y-%m-%d %H:%M:%S")

def generate_voucher_no():
    return f"VOU-{datetime.now().strftime('%Y%m%d')}-{str(uuid.uuid4())[:6].upper()}"

def sku_part(value: Optional[str], fallback: str = "GEN", length: int = 4) -> str:
    cleaned = re.sub(r"[^A-Za-z0-9]+", "", (value or "").upper())
    return (cleaned or fallback)[:length]

def size_part(value: Optional[str]) -> str:
    cleaned = re.sub(r"[^A-Za-z0-9]+", "", (value or "").upper())
    return cleaned or "STD"

def clean_text(value: Optional[str]) -> str:
    return (value or "").strip()

def build_sku_prefix(category: str = "", item_type: str = "", name: str = "", size: str = "", thickness: str = "") -> str:
    prefix_parts = [
        sku_part(category or item_type, "CAT", 4),
        sku_part(item_type or name, "TYPE", 4),
        sku_part(name, "ITEM", 4),
        size_part(size),
    ]
    thick = size_part(thickness)
    if thick != "STD":
        prefix_parts.append(thick)
    return "-".join(prefix_parts)

def next_sku(cur, category: str = "", item_type: str = "", name: str = "", size: str = "", thickness: str = "") -> str:
    prefix = build_sku_prefix(category, item_type, name, size, thickness)
    cur.execute(
        "SELECT sku FROM inventory WHERE sku LIKE %s ORDER BY sku DESC LIMIT 1;",
        (f"{prefix}-%",),
    )
    row = cur.fetchone()
    next_seq = 1
    if row and row["sku"]:
        match = re.search(r"-(\d+)$", row["sku"])
        if match:
            next_seq = int(match.group(1)) + 1
    return f"{prefix}-{next_seq:04d}"


def log_inventory_movement(cur, product_id, qty_change, movement_type, description, reference_id=None, warehouse_id=1):
    # 1. Update total inventory (legacy/summary)
    cur.execute("SELECT quantity FROM inventory WHERE id = %s FOR UPDATE", (product_id,))
    row = cur.fetchone()
    if not row: return
    old_qty = float(row['quantity'] or 0)
    new_qty = old_qty + float(qty_change)
    cur.execute("UPDATE inventory SET quantity = %s WHERE id = %s", (new_qty, product_id))

    # 2. Update specific warehouse stock
    cur.execute("""
        INSERT INTO stock_levels (warehouse_id, product_id, quantity)
        VALUES (%s, %s, %s)
        ON CONFLICT (warehouse_id, product_id)
        DO UPDATE SET quantity = stock_levels.quantity + EXCLUDED.quantity
    """, (warehouse_id, product_id, qty_change))

    # 3. Log to ledger
    cur.execute("""
        INSERT INTO inventory_ledger (product_id, description, type, qty_change, balance_after, reference_id)
        VALUES (%s, %s, %s, %s, %s, %s)
    """, (product_id, f"[WH {warehouse_id}] {description}", movement_type, qty_change, new_qty, reference_id))


@app.on_event("startup")
def startup_db_init():
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("""
            CREATE TABLE IF NOT EXISTS inventory_ledger (
                id SERIAL PRIMARY KEY,
                product_id INTEGER NOT NULL REFERENCES inventory(id),
                date TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
                description TEXT,
                type VARCHAR(50),
                qty_change DECIMAL(12,2),
                balance_after DECIMAL(12,2),
                reference_id INTEGER
            );
        """)
        # Phase 3: Add vendor_id to purchase_orders if missing
        cur.execute("""
            DO $$ 
            BEGIN 
                IF NOT EXISTS (SELECT 1 FROM information_schema.columns 
                               WHERE table_name='purchase_orders' AND column_name='vendor_id') THEN
                    ALTER TABLE purchase_orders ADD COLUMN vendor_id INTEGER REFERENCES vendors(id);
                END IF;
            END $$;
        """)
        # Phase 6: Add tax_rate to inventory if missing
        cur.execute("""
            DO $$ 
            BEGIN 
                IF NOT EXISTS (SELECT 1 FROM information_schema.columns 
                               WHERE table_name='inventory' AND column_name='tax_rate') THEN
                    ALTER TABLE inventory ADD COLUMN tax_rate FLOAT DEFAULT 0;
                END IF;
                IF NOT EXISTS (SELECT 1 FROM information_schema.columns 
                               WHERE table_name='sales' AND column_name='tax_amount') THEN
                    ALTER TABLE sales ADD COLUMN tax_amount INTEGER DEFAULT 0;
                END IF;
            END $$;
        """)
        # Ensure Sales Tax Payable account exists
        get_default_account(cur, '2100', 'Sales Tax Payable', 'Liability')
        conn.commit()
    except:
        pass
    finally:
        cur.close(); conn.close()

@app.get("/api/accounting/balance-sheet")
def get_balance_sheet(date: str = None):
    conn = get_db(); cur = conn.cursor()
    try:
        date_filter = ""
        params = []
        if date:
            date_filter = "AND je.date::text <= %s || ' 23:59:59'"
            params.append(date)

        query = f"""
            SELECT c.account_code, c.account_name, c.account_type,
                   COALESCE(SUM(jl.debit_amount - jl.credit_amount), 0) as balance
            FROM chart_of_accounts c
            LEFT JOIN journal_entry_lines jl ON c.id = jl.account_id
            LEFT JOIN journal_entries je ON jl.journal_entry_id = je.id
            WHERE (c.account_code LIKE '1%%' OR c.account_code LIKE '2%%' OR c.account_code LIKE '3%%'
               OR LOWER(TRIM(c.account_type)) IN ('asset', 'liability', 'equity'))
            {date_filter}
            GROUP BY c.id, c.account_code, c.account_name, c.account_type
            HAVING COALESCE(SUM(jl.debit_amount - jl.credit_amount), 0) != 0
            ORDER BY c.account_code;
        """
        cur.execute(query, params)
        data = list(cur.fetchall())

        # Calculate Net Profit/Loss (Retained Earnings)
        pl_query = f"""
            SELECT COALESCE(SUM(jl.credit_amount - jl.debit_amount), 0) as profit
            FROM chart_of_accounts c
            JOIN journal_entry_lines jl ON c.id = jl.account_id
            JOIN journal_entries je ON jl.journal_entry_id = je.id
            WHERE (c.account_code LIKE '4%%' OR c.account_code LIKE '5%%'
               OR LOWER(TRIM(c.account_type)) IN ('revenue', 'expense'))
            {date_filter}
        """
        cur.execute(pl_query, params)
        profit_row = cur.fetchone()
        profit = profit_row["profit"] if profit_row else 0
        
        if profit != 0:
            data.append({
                "account_code": "3100",
                "account_name": "Retained Earnings (Net Profit)",
                "account_type": "Equity",
                "balance": -float(profit)
            })

        return {"data": data}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()


# ─────────────────────────────────────────────────────────────────
# PYDANTIC MODELS
# ─────────────────────────────────────────────────────────────────

class CartItem(BaseModel):
    product_id:   int
    product_desc: str
    unit_price:   int
    cost_price:   int
    qty:          float
    subtotal:     float
    tax_rate:     Optional[float] = 0

class CheckoutPayload(BaseModel):
    customer_phone:  Optional[str] = ""
    customer_id:     Optional[int] = None
    discount_type:   str   = "flat"
    discount_value:  float = 0.0
    carriage_charge: int   = 0
    payment_method:  str   = "Cash"
    payment_type:    Optional[str] = "Cash"
    warehouse_id:    Optional[int] = 1
    paid_amount:     int   = 0
    cart_items:      List[CartItem]

class ReturnItem(BaseModel):
    product_id:     int
    product_desc:   str
    unit_price:     int
    cost_price:     int
    qty:            float
    effective_price: int

class SaleReturnPayload(BaseModel):
    original_sale_id: int
    return_items:     List[ReturnItem]
    created_by:       int
    warehouse_id:     Optional[int] = 1

class ApproveReturnPayload(BaseModel):
    approved_by: int

class ProductCreate(BaseModel):
    sku:        Optional[str] = ""
    name:       str
    size:       Optional[str] = ""
    thickness:  Optional[str] = ""
    item_type:  Optional[str] = ""
    category:   Optional[str] = ""
    price:      int
    cost_price: int = 0
    quantity:   float = 0
    stock_qty:  float = 0
    barcode:    Optional[str] = ""
    tax_rate:   Optional[float] = 0
    allow_decimal: bool = False

class ProductUpdate(BaseModel):
    sku:        Optional[str]  = None
    name:       Optional[str]  = None
    size:       Optional[str]  = None
    thickness:  Optional[str]  = None
    item_type:  Optional[str]  = None
    category:   Optional[str]  = None
    price:      Optional[int]  = None
    cost_price: Optional[int]  = None
    quantity:   Optional[float] = None
    stock_qty:  Optional[float] = None
    barcode:    Optional[str]  = None
    tax_rate:   Optional[float]  = None
    allow_decimal: Optional[bool] = None

class BulkPriceUpdate(BaseModel):
    item_type:      Optional[str] = None
    update_type:    str           = "percentage"
    value:          float         = 0.0
    update_field:   str           = "price"

class AttributeRename(BaseModel):
    field: str
    old_value: str
    new_value: str

class WarehouseCreate(BaseModel):
    name: str
    address: Optional[str] = ""

class StockTransferPayload(BaseModel):
    product_id: int
    from_warehouse_id: int
    to_warehouse_id: int
    qty: float
    created_by: int

class POItem(BaseModel):
    item_id:    int
    item_desc:  str
    qty_ordered: float
    cost_price: int
    sale_price: int

class PurchaseOrderCreate(BaseModel):
    supplier:   str
    vendor_id:  Optional[int] = None
    details:    Optional[str] = ""
    items:      List[POItem]

class ReceiveStockItem(BaseModel):
    po_item_id:   int
    item_id:      int
    qty_received: float

class ReceiveStockPayload(BaseModel):
    po_id: int
    warehouse_id: Optional[int] = 1
    items: List[ReceiveStockItem]

class ExpenseCreate(BaseModel):
    date:        str
    description: str
    amount:      int

class SupplierPaymentCreate(BaseModel):
    po_id:  int
    date:   str
    amount: int
    method: str
    notes:  Optional[str] = ""

class LoginPayload(BaseModel):
    username: str
    password: str

class CustomerCreate(BaseModel):
    name:         str
    phone:        Optional[str] = ""
    address:      Optional[str] = ""
    city:         Optional[str] = ""
    credit_limit: int = 0

class CustomerUpdate(BaseModel):
    name:         Optional[str] = None
    phone:        Optional[str] = None
    address:      Optional[str] = None
    city:         Optional[str] = None
    credit_limit: Optional[int] = None

class CustomerPaymentCreate(BaseModel):
    date:   str
    amount: int
    method: str
    notes:  Optional[str] = ""

class PaymentVoucherCreate(BaseModel):
    date:           str
    customer_id:    Optional[int] = None
    customer_name:  Optional[str] = ""
    amount:         int
    payment_method: str = "Cash"
    reference_no:   Optional[str] = ""
    description:    Optional[str] = ""
    created_by:     int

class UserCreate(BaseModel):
    name:      str
    username:  str
    password:  str
    role:      str = "cashier"
    is_active: bool = True

class UserUpdate(BaseModel):
    name:      Optional[str] = None
    username:  Optional[str] = None
    password:  Optional[str] = None
    role:      Optional[str] = None
    is_active: Optional[bool] = None

class ChartOfAccountCreate(BaseModel):
    account_code: str
    account_name: str
    account_type: str 
    description: Optional[str] = ""

class BankAccountCreate(BaseModel):
    account_code: str
    bank_name: str
    account_number: Optional[str] = ""
    account_type: Optional[str] = ""
    opening_balance: int = 0

class VendorCreate(BaseModel):
    vendor_code: Optional[str] = ""
    name: str
    phone: Optional[str] = ""
    address: Optional[str] = ""
    opening_balance: int = 0

class VendorTransactionCreate(BaseModel):
    date: str
    transaction_type: str
    amount: int
    description: Optional[str] = ""
    bank_account_id: Optional[int] = None 


# ─────────────────────────────────────────────────────────────────
# HELPER FUNCTIONS & DOUBLE-ENTRY ENGINE
# ─────────────────────────────────────────────────────────────────

def get_user_role(user_id: int) -> str:
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("SELECT role FROM users WHERE id = %s", (user_id,))
        user = cur.fetchone()
        return user["role"] if user else "cashier"
    except:
        return "cashier"
    finally:
        cur.close(); conn.close()

def is_manager_or_admin(user_id: Optional[int]) -> bool:
    if not user_id: return False
    role = get_user_role(user_id)
    return role in ["admin", "manager"]

def get_default_account(cur, code, name, acct_type):
    cur.execute("SELECT id FROM chart_of_accounts WHERE account_code = %s", (code,))
    res = cur.fetchone()
    if res: return res['id']
    cur.execute("""
        INSERT INTO chart_of_accounts (account_code, account_name, account_type)
        VALUES (%s, %s, %s) RETURNING id;
    """, (code, name, acct_type))
    return cur.fetchone()['id']

def post_journal_entry(cur, date, desc, ref_type, ref_id, lines, user_id=1):
    entry_no = f"JE-{datetime.now().strftime('%Y%m%d%H%M%S')}"
    tot_dr = sum(l.get('debit', 0) for l in lines)
    tot_cr = sum(l.get('credit', 0) for l in lines)
    
    cur.execute("""
        INSERT INTO journal_entries (entry_no, date, description, reference_type, reference_id, total_debit, total_credit, created_by)
        VALUES (%s, %s, %s, %s, %s, %s, %s, %s) RETURNING id;
    """, (entry_no, date, desc, ref_type, ref_id, tot_dr, tot_cr, user_id))
    je_id = cur.fetchone()['id']
    
    for l in lines:
        cur.execute("""
            INSERT INTO journal_entry_lines (journal_entry_id, account_id, description, debit_amount, credit_amount, customer_id, vendor_id)
            VALUES (%s, %s, %s, %s, %s, %s, %s);
        """, (je_id, l['account_id'], desc, l.get('debit', 0), l.get('credit', 0), l.get('customer_id'), l.get('vendor_id')))
    return je_id


# ─────────────────────────────────────────────────────────────────
# ROOT & AUTH
# ─────────────────────────────────────────────────────────────────

@app.get("/")
def root():
    return {"message": "Modern Foam Center API is running."}

@app.post("/api/users/login")
def login(payload: LoginPayload):
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("""
            SELECT id, name, username, role, is_active, password
            FROM users WHERE username = %s AND is_active = true
        """, (payload.username,))
        user = cur.fetchone()
        if user and verify_password(payload.password, user.get("password")):
            stored = user.get("password") or ""
            if stored and not stored.startswith(f"{PASSWORD_SCHEME}$"):
                try:
                    cur.execute(
                        "UPDATE users SET password = %s WHERE id = %s;",
                        (hash_password(payload.password), user["id"]),
                    )
                    conn.commit()
                except Exception:
                    conn.rollback()
            return {
                "id": user["id"], "name": user["name"],
                "username": user["username"], "role": user["role"],
                "is_active": user["is_active"]
            }
    except Exception:
        conn.rollback()
    finally:
        cur.close(); conn.close()

    if os.getenv("ALLOW_DEV_ADMIN", "false").lower() in ("1", "true", "yes"):
        dev_password = os.getenv("DEV_ADMIN_PASSWORD")
        if dev_password and payload.username == "admin" and payload.password == dev_password:
            return {"id": 1, "name": "Administrator", "username": "admin", "role": "admin", "is_active": True}
    raise HTTPException(status_code=401, detail="Invalid credentials")


# ─────────────────────────────────────────────────────────────────
# USERS
# ─────────────────────────────────────────────────────────────────

@app.get("/api/users")
def get_users():
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("SELECT id, name, username, role, is_active FROM users ORDER BY id;")
        return {"data": cur.fetchall()}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()

@app.post("/api/users")
def create_user(user: UserCreate):
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("""
            INSERT INTO users (name, username, password, role, is_active)
            VALUES (%s, %s, %s, %s, %s) RETURNING id;
        """, (user.name, user.username, hash_password(user.password), user.role, user.is_active))
        new_id = cur.fetchone()["id"]
        conn.commit()
        return {"message": "User created", "id": new_id}
    except Exception as e:
        conn.rollback()
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()

@app.put("/api/users/{user_id}")
def update_user(user_id: int, user: UserUpdate):
    conn = get_db(); cur = conn.cursor()
    try:
        fields = {k: v for k, v in user.dict().items() if v is not None}
        if not fields:
            raise HTTPException(status_code=400, detail="No fields to update.")
        if "password" in fields:
            fields["password"] = hash_password(str(fields["password"]))
        set_clause = ", ".join(f"{k} = %s" for k in fields)
        cur.execute(f"UPDATE users SET {set_clause} WHERE id = %s;",
                    list(fields.values()) + [user_id])
        conn.commit()
        return {"message": "User updated."}
    except Exception as e:
        conn.rollback()
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()

@app.delete("/api/users/{user_id}")
def delete_user(user_id: int):
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("DELETE FROM users WHERE id = %s;", (user_id,))
        conn.commit()
        return {"message": "User deleted."}
    except Exception as e:
        conn.rollback()
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()


# ─────────────────────────────────────────────────────────────────
# CUSTOMERS (WIRED)
# ─────────────────────────────────────────────────────────────────

@app.get("/api/customers")
def get_customers(has_balance: Optional[bool] = None):
    conn = get_db(); cur = conn.cursor()
    try:
        if has_balance:
            cur.execute("""
                SELECT c.*,
                       COALESCE(SUM(CASE WHEN t.type = 'sale' THEN t.amount
                                         WHEN t.type IN ('payment', 'return') THEN -t.amount
                                         ELSE 0 END), 0) as balance
                FROM customers c
                LEFT JOIN customer_transactions t ON c.id = t.customer_id
                GROUP BY c.id
                HAVING COALESCE(SUM(CASE WHEN t.type = 'sale' THEN t.amount
                                         WHEN t.type IN ('payment', 'return') THEN -t.amount
                                         ELSE 0 END), 0) > 0
                ORDER BY c.name;
            """)
        else:
            cur.execute("""
                SELECT c.*,
                       COALESCE(SUM(CASE WHEN t.type = 'sale' THEN t.amount
                                         WHEN t.type IN ('payment', 'return') THEN -t.amount
                                         ELSE 0 END), 0) as balance
                FROM customers c
                LEFT JOIN customer_transactions t ON c.id = t.customer_id
                GROUP BY c.id
                ORDER BY c.name;
            """)
        return {"data": cur.fetchall()}
    except Exception as e:
        return {"data": []}
    finally:
        cur.close(); conn.close()

@app.get("/api/customers/{customer_id}")
def get_customer(customer_id: int):
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("""
            SELECT c.*,
                   COALESCE(SUM(CASE WHEN t.type = 'sale' THEN t.amount
                                     WHEN t.type IN ('payment', 'return') THEN -t.amount
                                     ELSE 0 END), 0) as balance
            FROM customers c
            LEFT JOIN customer_transactions t ON c.id = t.customer_id
            WHERE c.id = %s
            GROUP BY c.id;
        """, (customer_id,))
        customer = cur.fetchone()
        if not customer:
            raise HTTPException(status_code=404, detail="Customer not found")
        return {"data": customer}
    except HTTPException:
        raise
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()

@app.post("/api/customers")
def create_customer(customer: CustomerCreate):
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("""
            INSERT INTO customers (name, phone, address, city, credit_limit)
            VALUES (%s, %s, %s, %s, %s) RETURNING id;
        """, (customer.name, customer.phone, customer.address, customer.city, customer.credit_limit))
        new_id = cur.fetchone()["id"]
        conn.commit()
        return {"message": "Customer created", "id": new_id}
    except Exception as e:
        conn.rollback()
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()

@app.put("/api/customers/{customer_id}")
def update_customer(customer_id: int, customer: CustomerUpdate):
    conn = get_db(); cur = conn.cursor()
    try:
        fields = {k: v for k, v in customer.dict().items() if v is not None}
        if not fields:
            raise HTTPException(status_code=400, detail="No fields to update.")
        set_clause = ", ".join(f"{k} = %s" for k in fields)
        cur.execute(f"UPDATE customers SET {set_clause} WHERE id = %s;",
                    list(fields.values()) + [customer_id])
        conn.commit()
        return {"message": "Customer updated."}
    except Exception as e:
        conn.rollback()
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()

@app.delete("/api/customers/{customer_id}")
def delete_customer(customer_id: int, user_id: Optional[int] = None):
    if not is_manager_or_admin(user_id):
        raise HTTPException(status_code=403, detail="Only manager or admin can delete customers")
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("DELETE FROM customer_transactions WHERE customer_id = %s;", (customer_id,))
        cur.execute("DELETE FROM customers WHERE id = %s;", (customer_id,))
        conn.commit()
        return {"message": "Customer deleted."}
    except Exception as e:
        conn.rollback()
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()

@app.get("/api/customers/{customer_id}/ledger")
def get_customer_ledger(customer_id: int):
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("""
            SELECT id, date::text, description, type as entry_type, amount,
                   CASE WHEN type = 'payment' THEN -amount
                        WHEN type = 'return' THEN -amount
                        ELSE amount END as signed_amount,
                   SUM(CASE WHEN type = 'payment' THEN -amount
                            WHEN type = 'return' THEN -amount
                            ELSE amount END) OVER (ORDER BY date::text, id) as running_balance
            FROM customer_transactions 
            WHERE customer_id = %s
            ORDER BY date::text DESC, id DESC;
        """, (customer_id,))
        return {"data": cur.fetchall()}
    except Exception as e:
        return {"data": []}
    finally:
        cur.close(); conn.close()

@app.post("/api/customers/{customer_id}/payment")
def record_customer_payment(customer_id: int, payment: CustomerPaymentCreate):
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("""
            INSERT INTO customer_transactions (customer_id, date, description, type, amount)
            VALUES (%s, %s, %s, 'payment', %s) RETURNING id;
        """, (customer_id, payment.date, payment.notes or "Payment received", payment.amount))
        new_id = cur.fetchone()["id"]

        cash_acct = get_default_account(cur, '1000', 'Cash in Hand', 'Asset')
        ar_acct   = get_default_account(cur, '1200', 'Accounts Receivable', 'Asset')
        lines = [
            {'account_id': cash_acct, 'debit': payment.amount},
            {'account_id': ar_acct, 'credit': payment.amount, 'customer_id': customer_id}
        ]
        post_journal_entry(cur, payment.date, f"Customer Payment - {payment.notes}", "CustomerPayment", new_id, lines)

        conn.commit()
        return {"message": "Payment recorded", "id": new_id}
    except Exception as e:
        conn.rollback()
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()


# ─────────────────────────────────────────────────────────────────
# PAYMENT VOUCHERS (WIRED)
# ─────────────────────────────────────────────────────────────────

@app.get("/api/payment-vouchers")
def get_payment_vouchers(from_date: str = None, to_date: str = None):
    conn = get_db(); cur = conn.cursor()
    try:
        query = "SELECT * FROM payment_vouchers WHERE 1=1"
        params = []
        if from_date and to_date:
            query += " AND date::text >= %s AND date::text <= %s || ' 23:59:59'"
            params.extend([from_date, to_date])
        query += " ORDER BY date::text DESC, id DESC;"
        cur.execute(query, params)
        return {"data": cur.fetchall()}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()

@app.post("/api/payment-vouchers")
def create_payment_voucher(voucher: PaymentVoucherCreate):
    conn = get_db(); cur = conn.cursor()
    try:
        voucher_no = generate_voucher_no()
        cur.execute("""
            INSERT INTO payment_vouchers
                (voucher_no, date, customer_id, customer_name, amount, payment_method, reference_no, description, created_by)
            VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s) RETURNING id;
        """, (voucher_no, voucher.date, voucher.customer_id, voucher.customer_name,
              voucher.amount, voucher.payment_method, voucher.reference_no,
              voucher.description, voucher.created_by))
        new_id = cur.fetchone()["id"]
        
        if voucher.customer_id:
            cur.execute("""
                INSERT INTO customer_transactions (customer_id, date, description, type, amount)
                VALUES (%s, %s, %s, 'payment', %s);
            """, (voucher.customer_id, voucher.date, f"Voucher {voucher_no} - {voucher.description}", voucher.amount))

        cash_acct = get_default_account(cur, '1000', 'Cash in Hand', 'Asset')
        ar_acct   = get_default_account(cur, '1200', 'Accounts Receivable', 'Asset')
        lines = [
            {'account_id': cash_acct, 'debit': voucher.amount},
            {'account_id': ar_acct, 'credit': voucher.amount, 'customer_id': voucher.customer_id}
        ]
        post_journal_entry(cur, voucher.date, f"Payment Voucher #{voucher_no}", "PaymentVoucher", new_id, lines)

        conn.commit()
        return {"message": "Payment voucher created", "id": new_id, "voucher_no": voucher_no}
    except Exception as e:
        conn.rollback()
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()


# ─────────────────────────────────────────────────────────────────
# DASHBOARD (WIRED TO GENERAL LEDGER)
# ─────────────────────────────────────────────────────────────────

@app.get("/api/dashboard")
@app.get("/api/dashboard")
def get_dashboard_stats():
    conn = get_db(); cur = conn.cursor()
    try:
        today = datetime.now().strftime("%Y-%m-%d")
        like_today = f"{today}%"

        # 1. Today's Sales
        cur.execute("SELECT COALESCE(SUM(final_total), 0) AS val FROM sales WHERE date::text LIKE %s AND status = 'Completed'", (like_today,))
        today_sales = cur.fetchone()["val"]

        # 1b. Today's Profit
        cur.execute(
            """
            SELECT COALESCE(SUM((si.unit_price - COALESCE(si.cost_price, 0)) * COALESCE(si.qty, 0)), 0) AS profit
            FROM sales s
            JOIN sales_items si ON si.sale_id = s.id
            WHERE s.date::text LIKE %s AND s.status = 'Completed';
            """,
            (like_today,),
        )
        today_profit = cur.fetchone()["profit"]

        # 2. REAL-TIME BALANCES FROM THE GENERAL LEDGER
        cur.execute("""
            SELECT COALESCE(SUM(jl.debit_amount - jl.credit_amount), 0) AS val
            FROM journal_entry_lines jl
            JOIN chart_of_accounts c ON jl.account_id = c.id
            WHERE c.account_code LIKE '10%%'
        """)
        total_cash = cur.fetchone()["val"]

        cur.execute("""
            SELECT COALESCE(SUM(jl.debit_amount - jl.credit_amount), 0) AS val
            FROM journal_entry_lines jl
            JOIN chart_of_accounts c ON jl.account_id = c.id
            WHERE c.account_code LIKE '12%%'
        """)
        total_receivable = cur.fetchone()["val"]

        cur.execute("""
            SELECT COALESCE(SUM(jl.credit_amount - jl.debit_amount), 0) AS val
            FROM journal_entry_lines jl
            JOIN chart_of_accounts c ON jl.account_id = c.id
            WHERE c.account_code LIKE '20%%'
        """)
        total_payable = cur.fetchone()["val"]

        cur.execute("SELECT COUNT(*) AS cnt FROM inventory WHERE COALESCE(quantity, 0) <= COALESCE(stock_qty, 0)")
        low_stock = cur.fetchone()["cnt"]

        return {
            "today_sales": int(today_sales),
            "today_profit": int(today_profit),
            "total_cash": int(total_cash),
            "total_receivable": int(total_receivable),
            "total_payable": int(total_payable),
            "low_stock_count": low_stock
        }
    finally:
        cur.close(); conn.close()

@app.get("/api/accounting/banks")
def get_bank_balances():
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("""
            SELECT c.id, c.account_name as bank_name, c.account_code,
                   COALESCE(SUM(jl.debit_amount - jl.credit_amount), 0) as current_balance
            FROM chart_of_accounts c
            LEFT JOIN journal_entry_lines jl ON c.id = jl.account_id
            WHERE c.account_code LIKE '11%%'
            GROUP BY c.id, c.account_name, c.account_code
            ORDER BY c.account_name
        """)
        return {"data": cur.fetchall()}
    finally:
        cur.close(); conn.close()


@app.post("/api/accounting/banks")
def create_bank(bank: BankAccountCreate):
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("SELECT id FROM chart_of_accounts WHERE account_code = %s;", (bank.account_code,))
        coa = cur.fetchone()
        if not coa:
            cur.execute(
                """
                INSERT INTO chart_of_accounts (account_code, account_name, account_type, description)
                VALUES (%s, %s, 'Asset', 'Bank Account') RETURNING id;
                """,
                (bank.account_code, bank.bank_name),
            )
            coa_id = cur.fetchone()["id"]
        else:
            coa_id = coa["id"]

        cur.execute("SELECT id FROM bank_accounts WHERE account_code = %s;", (bank.account_code,))
        existing = cur.fetchone()
        if existing:
            cur.execute(
                """
                UPDATE bank_accounts
                SET bank_name = %s,
                    account_number = %s,
                    account_type = %s
                WHERE id = %s;
                """,
                (bank.bank_name, bank.account_number, bank.account_type, existing["id"]),
            )
            bank_id = existing["id"]
        else:
            cur.execute(
                """
                INSERT INTO bank_accounts
                    (account_code, bank_name, account_number, account_type, opening_balance, current_balance)
                VALUES (%s, %s, %s, %s, %s, %s)
                RETURNING id;
                """,
                (
                    bank.account_code,
                    bank.bank_name,
                    bank.account_number,
                    bank.account_type,
                    bank.opening_balance,
                    bank.opening_balance,
                ),
            )
            bank_id = cur.fetchone()["id"]

        opening = int(bank.opening_balance or 0)
        if opening != 0:
            entry_no = f"OB-BANK-{bank.account_code}"
            cur.execute("SELECT id FROM journal_entries WHERE entry_no = %s;", (entry_no,))
            already = cur.fetchone()
            if not already:
                equity_acct = get_default_account(cur, "3999", "Opening Balance Equity", "Equity")
                lines = [
                    {"account_id": coa_id, "debit": opening},
                    {"account_id": equity_acct, "credit": opening},
                ]
                post_journal_entry(
                    cur,
                    datetime.now().strftime("%Y-%m-%d"),
                    f"Opening balance for {bank.bank_name}",
                    "BankOpeningBalance",
                    bank_id,
                    lines,
                )

        conn.commit()
        return {"message": "Bank created"}
    except Exception as e:
        conn.rollback()
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()


@app.get("/api/accounting/accounts/{account_id}/ledger")
def get_account_ledger(account_id: int):
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute(
            """
            SELECT je.date, je.entry_no, jl.description, jl.debit_amount, jl.credit_amount
            FROM journal_entry_lines jl
            JOIN journal_entries je ON jl.journal_entry_id = je.id
            WHERE jl.account_id = %s
            ORDER BY je.date ASC, je.id ASC;
            """,
            (account_id,),
        )
        return {"data": cur.fetchall()}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()


# ─────────────────────────────────────────────────────────────────
# INVENTORY
# ─────────────────────────────────────────────────────────────────

@app.get("/api/inventory")
def get_inventory(search: str = "", warehouse_id: Optional[int] = None):
    conn = get_db(); cur = conn.cursor()
    try:
        if warehouse_id:
            # Get quantity for specific warehouse
            query = """
                SELECT i.*, COALESCE(sl.quantity, 0) as quantity
                FROM inventory i
                LEFT JOIN stock_levels sl ON i.id = sl.product_id AND sl.warehouse_id = %s
            """
            params = [warehouse_id]
        else:
            # Get total quantity across all warehouses
            query = """
                SELECT i.*, (SELECT COALESCE(SUM(quantity), 0) FROM stock_levels WHERE product_id = i.id) as quantity
                FROM inventory i
            """
            params = []

        if search:
            query += """
                WHERE name ILIKE %s OR size ILIKE %s OR thickness ILIKE %s
                   OR item_type ILIKE %s OR category ILIKE %s OR sku ILIKE %s
                   OR barcode ILIKE %s
            """
            params.extend([f"%{search}%"] * 7)

        query += " ORDER BY category, item_type, name, size;"
        cur.execute(query, params)
        return {"data": cur.fetchall()}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()

@app.get("/api/inventory/attributes")
def get_inventory_attributes():
    conn = get_db(); cur = conn.cursor()
    try:
        def distinct_values(column):
            cur.execute(
                f"""
                SELECT DISTINCT {column} AS value
                FROM inventory
                WHERE {column} IS NOT NULL AND TRIM({column}) != ''
                ORDER BY {column};
                """
            )
            return [r["value"] for r in cur.fetchall()]

        return {
            "categories": distinct_values("category"),
            "item_types": distinct_values("item_type"),
            "sizes": distinct_values("size"),
            "thicknesses": distinct_values("thickness"),
            "suggested_categories": [
                "Foam", "Mattress", "Pillow", "Sofa Material", "Accessories"
            ],
            "suggested_item_types": [
                "Sheet", "Roll", "Cushion", "Mattress", "Bonded Foam", "Fabric"
            ],
            "suggested_thicknesses": [
                "1 inch", "2 inch", "3 inch", "4 inch", "6 inch", "8 inch"
            ],
        }
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()

@app.put("/api/inventory/attributes/rename")
def rename_inventory_attribute(payload: AttributeRename):
    allowed = {"category", "item_type", "size", "thickness"}
    field = clean_text(payload.field)
    old_value = clean_text(payload.old_value)
    new_value = clean_text(payload.new_value)
    if field not in allowed:
        raise HTTPException(status_code=422, detail="Invalid attribute field")
    if not old_value or not new_value:
        raise HTTPException(status_code=422, detail="Old and new values are required")

    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute(
            f"UPDATE inventory SET {field} = %s WHERE LOWER(TRIM({field})) = LOWER(TRIM(%s));",
            (new_value, old_value),
        )
        updated = cur.rowcount
        conn.commit()
        return {"message": "Attribute updated", "updated": updated}
    except Exception as e:
        conn.rollback()
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()

@app.get("/api/inventory/generate-sku")
def generate_inventory_sku(
    category: str = "",
    item_type: str = "",
    name: str = "",
    size: str = "",
    thickness: str = "",
):
    conn = get_db(); cur = conn.cursor()
    try:
        return {"sku": next_sku(cur, category, item_type, name, size, thickness)}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()

@app.post("/api/inventory")
def add_product(p: ProductCreate, user_id: Optional[int] = None):
    if not is_manager_or_admin(user_id):
        raise HTTPException(status_code=403, detail="Only manager or admin can add products")
    conn = get_db(); cur = conn.cursor()
    try:
        p.name = clean_text(p.name)
        p.category = clean_text(p.category)
        p.item_type = clean_text(p.item_type)
        p.size = clean_text(p.size)
        p.thickness = clean_text(p.thickness)
        p.sku = clean_text(p.sku) or next_sku(cur, p.category, p.item_type, p.name, p.size, p.thickness)
        p.barcode = clean_text(p.barcode) or p.sku

        if not p.name:
            raise HTTPException(status_code=422, detail="Product name is required")
        if not p.category or not p.item_type:
            raise HTTPException(status_code=422, detail="Category and product type are required")

        cur.execute("SELECT id FROM inventory WHERE sku = %s", (p.sku,))
        if cur.fetchone():
            raise HTTPException(status_code=400, detail=f"Product with SKU '{p.sku}' already exists")
        cur.execute("SELECT id FROM inventory WHERE barcode = %s", (p.barcode,))
        if cur.fetchone():
            raise HTTPException(status_code=400, detail=f"Product with barcode '{p.barcode}' already exists")

        cur.execute("""
            INSERT INTO inventory (sku, name, size, thickness, item_type, category, price, cost_price, quantity, stock_qty, barcode, tax_rate, allow_decimal)
            VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s) RETURNING id;
        """, (p.sku, p.name, p.size, p.thickness, p.item_type, p.category,
              p.price, p.cost_price, p.quantity, p.stock_qty, p.barcode, p.tax_rate or 0, p.allow_decimal))
        new_id = cur.fetchone()["id"]
        conn.commit()
        cur.execute("SELECT * FROM inventory WHERE id = %s;", (new_id,))
        return {"message": "Product added.", "data": cur.fetchone()}
    except HTTPException:
        raise
    except Exception as e:
        conn.rollback()
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()

@app.put("/api/inventory/{product_id}")
def update_product(product_id: int, p: ProductUpdate, user_id: Optional[int] = None):
    if not is_manager_or_admin(user_id):
        raise HTTPException(status_code=403, detail="Only manager or admin can update products")
    conn = get_db(); cur = conn.cursor()
    try:
        for attr in ("sku", "name", "category", "item_type", "size", "thickness", "barcode"):
            value = getattr(p, attr)
            if value is not None:
                setattr(p, attr, clean_text(str(value)))

        if p.sku:
            cur.execute("SELECT id FROM inventory WHERE sku = %s AND id != %s", (p.sku, product_id))
            if cur.fetchone():
                raise HTTPException(status_code=400, detail=f"Product with SKU '{p.sku}' already exists")
        if p.barcode:
            cur.execute("SELECT id FROM inventory WHERE barcode = %s AND id != %s", (p.barcode, product_id))
            if cur.fetchone():
                raise HTTPException(status_code=400, detail=f"Product with barcode '{p.barcode}' already exists")

        fields = {k: v for k, v in p.dict().items() if v is not None}
        if not fields:
            raise HTTPException(status_code=400, detail="No fields to update.")

        if "quantity" in fields:
            new_qty = float(fields["quantity"])
            cur.execute("SELECT quantity FROM inventory WHERE id = %s FOR UPDATE", (product_id,))
            row = cur.fetchone()
            if row:
                old_qty = float(row["quantity"] or 0)
                delta = new_qty - old_qty
                if delta != 0:
                    log_inventory_movement(cur, product_id, delta, "adjustment", "Manual quantity update", product_id)
            del fields["quantity"] # Already updated via log_inventory_movement

        if fields:
            set_clause = ", ".join(f"{k} = %s" for k in fields)
            cur.execute(f"UPDATE inventory SET {set_clause} WHERE id = %s;",
                        list(fields.values()) + [product_id])
        
        conn.commit()
        return {"message": "Product updated."}
    except HTTPException:
        raise
    except Exception as e:
        conn.rollback()
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()

@app.delete("/api/inventory/{product_id}")
def delete_product(product_id: int, user_id: Optional[int] = None):
    if not is_manager_or_admin(user_id):
        raise HTTPException(status_code=403, detail="Only manager or admin can delete products")
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("DELETE FROM inventory WHERE id = %s;", (product_id,))
        conn.commit()
        return {"message": "Product deleted."}
    except Exception as e:
        conn.rollback()
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()


@app.get("/api/inventory/{product_id}/ledger")
def get_product_ledger(product_id: int):
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("""
            SELECT id, date::text, description, type, qty_change, balance_after, reference_id 
            FROM inventory_ledger 
            WHERE product_id = %s 
            ORDER BY date DESC, id DESC
            LIMIT 100;
        """, (product_id,))
        return {"data": cur.fetchall()}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()

@app.post("/api/inventory/bulk-price-update")
def bulk_price_update(payload: BulkPriceUpdate):
    conn = get_db(); cur = conn.cursor()
    try:
        where = "WHERE item_type = %s" if payload.item_type else ""
        params_base = [payload.item_type] if payload.item_type else []

        def build_expr(field):
            if payload.update_type == "percentage":
                return f"{field} = ROUND({field} * (1 + %s / 100.0))", [payload.value]
            else:
                return f"{field} = {field} + %s", [payload.value]

        if payload.update_field in ("price", "both"):
            expr, params = build_expr("price")
            cur.execute(f"UPDATE inventory SET {expr} {where};", params + params_base)
        if payload.update_field in ("cost_price", "both"):
            expr, params = build_expr("cost_price")
            cur.execute(f"UPDATE inventory SET {expr} {where};", params + params_base)

        conn.commit()
        return {"message": "Prices updated."}
    except Exception as e:
        conn.rollback()
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()


# ─────────────────────────────────────────────────────────────────
# CHECKOUT (WIRED TO DOUBLE-ENTRY ENGINE)
# ─────────────────────────────────────────────────────────────────

@app.post("/api/checkout")
def process_checkout(payload: CheckoutPayload):
    conn = get_db(); cur = conn.cursor()
    try:
        total_amount = sum(i.subtotal for i in payload.cart_items)
        discount_amount = int(round(total_amount * payload.discount_value / 100)) if payload.discount_type == "percentage" else int(payload.discount_value)
        discount_amount = min(discount_amount, total_amount)
        
        # Calculate Tax
        tax_total = 0
        for item in payload.cart_items:
            # Pro-rata discount for tax calculation if needed, but usually tax is on (gross - discount)
            # For simplicity: tax = sum(item.subtotal * tax_rate)
            tax_total += (item.subtotal * (item.tax_rate or 0) / 100.0)
        
        tax_total = int(round(tax_total))
        final_total = total_amount - discount_amount + payload.carriage_charge + tax_total

        payment_type = payload.payment_type or payload.payment_method
        if payment_type == "Credit" and payload.customer_id:
            cur.execute("""
                INSERT INTO customer_transactions (customer_id, date, description, type, amount)
                VALUES (%s, %s, %s, 'sale', %s);
            """, (payload.customer_id, now_str(), f"Sale (Credit)", final_total))

        cur.execute("""
            INSERT INTO sales (customer_phone, customer_id, total_amount, discount_amount,
                 carriage_charge, tax_amount, final_total, status, payment_type, date)
            VALUES (%s,%s,%s,%s,%s,%s,%s,'Completed',%s,%s) RETURNING id;
        """, (payload.customer_phone, payload.customer_id, total_amount, discount_amount,
              payload.carriage_charge, tax_total, final_total, payment_type, now_str()))
        sale_id = cur.fetchone()["id"]

        wh_id = payload.warehouse_id or 1
        for item in payload.cart_items:
            # 1. Server-side Stock Validation (per warehouse)
            cur.execute("""
                SELECT i.name, COALESCE(sl.quantity, 0) as qty
                FROM inventory i
                LEFT JOIN stock_levels sl ON i.id = sl.product_id AND sl.warehouse_id = %s
                WHERE i.id = %s FOR UPDATE
            """, (wh_id, item.product_id))
            inv = cur.fetchone()
            if not inv:
                raise HTTPException(status_code=404, detail=f"Product ID {item.product_id} not found")
            if inv['qty'] < item.qty:
                raise HTTPException(status_code=400, detail=f"Insufficient stock in Warehouse {wh_id} for {inv['name']}. Available: {inv['qty']}")

            # 2. Update and Log
            cur.execute("""
                INSERT INTO sales_items (sale_id, product_id, product_desc, qty, unit_price, cost_price, subtotal)
                VALUES (%s,%s,%s,%s,%s,%s,%s);
            """, (sale_id, item.product_id, item.product_desc, item.qty, item.unit_price, item.cost_price, item.subtotal))
            log_inventory_movement(cur, item.product_id, -item.qty, "sale", f"POS Sale #{sale_id}", sale_id, warehouse_id=wh_id)

        cash_acct = get_default_account(cur, '1000', 'Cash in Hand', 'Asset')
        ar_acct   = get_default_account(cur, '1200', 'Accounts Receivable', 'Asset')
        rev_acct  = get_default_account(cur, '4000', 'Sales Revenue', 'Revenue')
        inv_acct  = get_default_account(cur, '1100', 'Inventory Asset', 'Asset')
        cogs_acct = get_default_account(cur, '5000', 'Cost of Goods Sold', 'Expense')
        tax_acct  = get_default_account(cur, '2100', 'Sales Tax Payable', 'Liability')
        
        lines = []
        if payment_type == 'Credit':
            lines.append({'account_id': ar_acct, 'debit': final_total, 'credit': 0, 'customer_id': payload.customer_id})
        else:
            lines.append({'account_id': cash_acct, 'debit': final_total, 'credit': 0})
            
        lines.append({'account_id': rev_acct, 'debit': 0, 'credit': final_total - tax_total})
        if tax_total > 0:
            lines.append({'account_id': tax_acct, 'debit': 0, 'credit': tax_total})

        # COGS and Inventory reduction
        total_cost = sum(i.cost_price * i.qty for i in payload.cart_items)
        if total_cost > 0:
            lines.append({'account_id': cogs_acct, 'debit': total_cost, 'credit': 0})
            lines.append({'account_id': inv_acct, 'debit': 0, 'credit': total_cost})

        post_journal_entry(cur, now_str()[:10], f"POS Sale #{sale_id}", "Sale", sale_id, lines)

        conn.commit()
        return {"message": "Success", "sale_id": sale_id, "total_amount": total_amount,
                "discount_amount": discount_amount, "carriage_charge": payload.carriage_charge, "final_total": final_total}
    except Exception as e:
        conn.rollback()
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()


# ─────────────────────────────────────────────────────────────────
# SALES
# ─────────────────────────────────────────────────────────────────

@app.get("/api/sales")
def get_sales(from_date: str = None, to_date: str = None, customer_id: int = None):
    conn = get_db(); cur = conn.cursor()
    try:
        query = """
            SELECT s.id, s.customer_phone, s.customer_id, ABS(s.total_amount) as total_amount,
                   s.discount_amount, s.carriage_charge, ABS(s.final_total) as final_total,
                   CASE WHEN s.payment_type = 'Return' THEN 'Return' ELSE s.status END as status,
                   s.payment_type, s.date, c.name as customer_name
            FROM sales s
            LEFT JOIN customers c ON s.customer_id = c.id
            WHERE s.status IN ('Completed', 'Return') OR s.payment_type = 'Return'
        """
        params = []
        if from_date and to_date:
            query += " AND s.date::text >= %s AND s.date::text <= %s || ' 23:59:59'"
            params.extend([from_date, to_date])
        if customer_id:
            query += " AND s.customer_id = %s"
            params.append(customer_id)
        query += " ORDER BY s.id DESC LIMIT 200;"
        cur.execute(query, params)
        sales = cur.fetchall()
        result = []
        for sale in sales:
            cur.execute("""
                SELECT id, sale_id, product_id, product_desc, ABS(qty) as qty, 
                       unit_price, cost_price, ABS(subtotal) as subtotal 
                FROM sales_items WHERE sale_id = %s ORDER BY id;
            """, (sale["id"],))
            sd = dict(sale)
            sd["items"] = [dict(i) for i in cur.fetchall()]
            result.append(sd)
        return {"data": result}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()

@app.get("/api/sales/{sale_id}")
def get_sale(sale_id: int):
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("""
            SELECT s.id, s.customer_phone, s.customer_id, ABS(s.total_amount) as total_amount,
                   s.discount_amount, s.carriage_charge, ABS(s.final_total) as final_total,
                   CASE WHEN s.payment_type = 'Return' THEN 'Return' ELSE s.status END as status,
                   s.payment_type, s.date, c.name as customer_name 
            FROM sales s LEFT JOIN customers c ON s.customer_id = c.id WHERE s.id = %s;
        """, (sale_id,))
        sale = cur.fetchone()
        if not sale:
            raise HTTPException(status_code=404, detail=f"Sale #{sale_id} not found.")
        cur.execute("""
            SELECT id, sale_id, product_id, product_desc, ABS(qty) as qty, 
                   unit_price, cost_price, ABS(subtotal) as subtotal 
            FROM sales_items WHERE sale_id = %s ORDER BY id;
        """, (sale_id,))
        sd = dict(sale)
        sd["items"] = [dict(i) for i in cur.fetchall()]
        return {"data": sd}
    except HTTPException:
        raise
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()


# ─────────────────────────────────────────────────────────────────
# SALE RETURN
# ─────────────────────────────────────────────────────────────────

@app.post("/api/sales/return")
def request_return(payload: SaleReturnPayload):
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("SELECT id, customer_id FROM sales WHERE id = %s;", (payload.original_sale_id,))
        sale = cur.fetchone()
        if not sale:
            raise HTTPException(status_code=404, detail=f"Sale #{payload.original_sale_id} not found.")

        cur.execute("SELECT COUNT(*) as return_count FROM sale_returns WHERE original_sale_id = %s", (payload.original_sale_id,))
        if cur.fetchone()['return_count'] > 0:
            raise HTTPException(status_code=400, detail="This sale has already been returned.")

        cur.execute("SELECT COUNT(*) as pending FROM pending_returns WHERE original_sale_id = %s AND status = 'pending'", (payload.original_sale_id,))
        if cur.fetchone()['pending'] > 0:
            raise HTTPException(status_code=400, detail="A return request is already pending for this sale.")

        refund_total = sum(i.effective_price * i.qty for i in payload.return_items)

        cur.execute("""
            INSERT INTO pending_returns (original_sale_id, return_items, refund_total, created_by, status, warehouse_id)
            VALUES (%s, %s, %s, %s, 'pending', %s) RETURNING id;
        """, (payload.original_sale_id, json.dumps([i.dict() for i in payload.return_items]), refund_total, payload.created_by, payload.warehouse_id or 1))
        pending_id = cur.fetchone()["id"]

        conn.commit()
        return {"message": "Return request submitted for approval.", "pending_id": pending_id, "refund_total": refund_total}
    except HTTPException:
        raise
    except Exception as e:
        conn.rollback()
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()

@app.get("/api/pending-returns")
def get_pending_returns():
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("""
            SELECT pr.*, u.name as created_by_name, s.customer_phone
            FROM pending_returns pr
            JOIN users u ON pr.created_by = u.id
            JOIN sales s ON pr.original_sale_id = s.id
            WHERE pr.status = 'pending'
            ORDER BY pr.created_at DESC;
        """)
        return {"data": cur.fetchall()}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()

@app.post("/api/pending-returns/{return_id}/approve")
async def approve_return(return_id: int, request: Request):
    try:
        body = await request.json()
        approved_by = body.get('approved_by')
    except:
        form = await request.form()
        approved_by = form.get('approved_by')
        if approved_by:
            approved_by = int(approved_by)

    if not approved_by:
        raise HTTPException(status_code=422, detail="Missing approved_by field")

    if not is_manager_or_admin(approved_by):
        raise HTTPException(status_code=403, detail="Only manager or admin can approve returns")

    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("SELECT * FROM pending_returns WHERE id = %s AND status = 'pending' FOR UPDATE", (return_id,))
        pending = cur.fetchone()
        if not pending:
            raise HTTPException(status_code=404, detail="Pending return not found or already processed")

        cur.execute("SELECT customer_id FROM sales WHERE id = %s", (pending["original_sale_id"],))
        sale = cur.fetchone()
        return_items = json.loads(pending["return_items"]) if isinstance(pending["return_items"], str) else pending["return_items"]

        if sale and sale["customer_id"]:
            cur.execute("""
                INSERT INTO customer_transactions (customer_id, date, description, type, amount)
                VALUES (%s, %s, %s, 'return', %s);
            """, (sale["customer_id"], now_str(), f"Return for sale #{pending['original_sale_id']} (Approved)", abs(pending["refund_total"])))
        
        positive_total = abs(pending["refund_total"])
        cur.execute("""
            INSERT INTO sales (customer_phone, total_amount, discount_amount, carriage_charge, final_total, status, payment_type, date)
            VALUES ('', %s, 0, 0, %s, 'Return', 'Return', %s) RETURNING id;
        """, (positive_total, positive_total, now_str()))
        return_sale_id = cur.fetchone()["id"]

        cur.execute("""
            INSERT INTO sale_returns (original_sale_id, return_sale_id, authorized_by)
            VALUES (%s, %s, %s)
        """, (pending["original_sale_id"], return_sale_id, approved_by))

        for item in return_items:
            cur.execute("""
                INSERT INTO sales_items (sale_id, product_id, product_desc, qty, unit_price, cost_price, subtotal)
                VALUES (%s,%s,%s,%s,%s,%s,%s);
            """, (return_sale_id, item["product_id"], item["product_desc"], abs(item["qty"]), item["effective_price"], item["cost_price"], abs(item["effective_price"] * item["qty"])))
            
            wh_id = pending.get("warehouse_id") or 1
            log_inventory_movement(cur, item["product_id"], abs(item["qty"]), "return", f"Return Sale #{return_sale_id} (Orig: #{pending['original_sale_id']})", return_sale_id, warehouse_id=wh_id)

        cur.execute("UPDATE pending_returns SET status = 'approved', approved_by = %s, approved_at = NOW() WHERE id = %s", (approved_by, return_id))

        # --- FINANCIAL JOURNAL ENTRY ---
        cash_acct = get_default_account(cur, '1000', 'Cash in Hand', 'Asset')
        ar_acct   = get_default_account(cur, '1200', 'Accounts Receivable', 'Asset')
        # We use a dedicated Sales Return account (contra-revenue)
        sr_acct   = get_default_account(cur, '4100', 'Sales Returns', 'Revenue')
        inv_acct  = get_default_account(cur, '1100', 'Inventory Asset', 'Asset')
        cogs_acct = get_default_account(cur, '5000', 'Cost of Goods Sold', 'Expense')

        lines = []
        # Debit Sales Returns (effectively reducing revenue)
        lines.append({'account_id': sr_acct, 'debit': positive_total, 'credit': 0})
        
        # Credit AR or Cash (returning money or reducing debt)
        if sale and sale["customer_id"]:
            lines.append({'account_id': ar_acct, 'debit': 0, 'credit': positive_total, 'customer_id': sale["customer_id"]})
        else:
            lines.append({'account_id': cash_acct, 'debit': 0, 'credit': positive_total})

        # Reverse COGS (Debit Inventory, Credit COGS)
        total_return_cost = sum(abs(i["cost_price"] * i["qty"]) for i in return_items)
        if total_return_cost > 0:
            lines.append({'account_id': inv_acct, 'debit': total_return_cost, 'credit': 0})
            lines.append({'account_id': cogs_acct, 'debit': 0, 'credit': total_return_cost})

        post_journal_entry(cur, now_str()[:10], f"Sale Return Approved #{return_id} (Orig: #{pending['original_sale_id']})", "SaleReturn", return_sale_id, lines, user_id=approved_by)
        conn.commit()
        return {"message": "Return approved and processed.", "return_sale_id": return_sale_id}
    except HTTPException:
        raise
    except Exception as e:
        conn.rollback()
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()

@app.post("/api/pending-returns/{return_id}/reject")
async def reject_return(return_id: int, request: Request):
    try:
        body = await request.json()
        approved_by = body.get('approved_by')
    except:
        form = await request.form()
        approved_by = form.get('approved_by')
        if approved_by:
            approved_by = int(approved_by)

    if not approved_by:
        raise HTTPException(status_code=422, detail="Missing approved_by field")

    if not is_manager_or_admin(approved_by):
        raise HTTPException(status_code=403, detail="Only manager or admin can reject returns")

    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("UPDATE pending_returns SET status = 'rejected', approved_by = %s, approved_at = NOW() WHERE id = %s AND status = 'pending'", (approved_by, return_id))
        conn.commit()
        return {"message": "Return request rejected."}
    except Exception as e:
        conn.rollback()
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()


# ─────────────────────────────────────────────────────────────────
# PURCHASE ORDERS (WIRED)
# ─────────────────────────────────────────────────────────────────

@app.get("/api/purchase-orders")
def get_purchase_orders():
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("""
            SELECT id, date, supplier, vendor_id, details, total_cost, status, COALESCE(paid_amount, 0) AS paid_amount
            FROM purchase_orders WHERE status != 'Deleted' ORDER BY id DESC;
        """)
        pos = cur.fetchall()
        result = []
        for po in pos:
            cur.execute("SELECT * FROM po_items WHERE po_id = %s;", (po["id"],))
            pd = dict(po)
            pd["items"] = [dict(i) for i in cur.fetchall()]
            result.append(pd)
        return {"data": result}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()

@app.put("/api/purchase-orders/{po_id}")
def update_purchase_order(po_id: int, payload: PurchaseOrderCreate):
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("SELECT status, COALESCE(paid_amount,0) as paid, total_cost FROM purchase_orders WHERE id = %s", (po_id,))
        po = cur.fetchone()
        if not po: raise HTTPException(status_code=404, detail="Purchase order not found")
        if po["status"] == "Completed" or po["paid"] >= po["total_cost"]:
            raise HTTPException(status_code=400, detail="Cannot edit completed or fully paid PO")
        total_cost = sum(i.qty_ordered * i.cost_price for i in payload.items)
        cur.execute("DELETE FROM po_items WHERE po_id = %s;", (po_id,))
        cur.execute("UPDATE purchase_orders SET supplier = %s, vendor_id = %s, details = %s, total_cost = %s WHERE id = %s;", 
                    (payload.supplier, payload.vendor_id, payload.details, total_cost, po_id))
        for item in payload.items:
            cur.execute("""
                INSERT INTO po_items (po_id, item_id, item_desc, qty_ordered, qty_received, cost_price, sale_price)
                VALUES (%s,%s,%s,%s,0,%s,%s);
            """, (po_id, item.item_id, item.item_desc, item.qty_ordered, item.cost_price, item.sale_price))
        conn.commit()
        return {"message": "Purchase order updated."}
    except HTTPException: raise
    except Exception as e:
        conn.rollback()
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()

@app.post("/api/purchase-orders")
def create_purchase_order(payload: PurchaseOrderCreate):
    conn = get_db(); cur = conn.cursor()
    try:
        total_cost = sum(i.qty_ordered * i.cost_price for i in payload.items)
        cur.execute("""
            INSERT INTO purchase_orders (date, supplier, vendor_id, details, total_cost, status, paid_amount)
            VALUES (%s,%s,%s,%s,%s,'Pending',0) RETURNING id;
        """, (now_str(), payload.supplier, payload.vendor_id, payload.details, total_cost))
        po_id = cur.fetchone()["id"]
        for item in payload.items:
            cur.execute("""
                INSERT INTO po_items (po_id, item_id, item_desc, qty_ordered, qty_received, cost_price, sale_price)
                VALUES (%s,%s,%s,%s,0,%s,%s);
            """, (po_id, item.item_id, item.item_desc, item.qty_ordered, item.cost_price, item.sale_price))
        conn.commit()
        return {"message": "Purchase order created.", "po_id": po_id}
    except Exception as e:
        conn.rollback()
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()

@app.delete("/api/purchase-orders/{po_id}")
def delete_purchase_order(po_id: int, user_id: Optional[int] = None):
    if not is_manager_or_admin(user_id):
        raise HTTPException(status_code=403, detail="Only manager or admin can delete purchase orders")
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("""
            SELECT status, COALESCE(paid_amount,0) as paid,
                   (SELECT COALESCE(SUM(qty_received),0) FROM po_items WHERE po_id = %s) as received
            FROM purchase_orders WHERE id = %s
        """, (po_id, po_id))
        po = cur.fetchone()
        if not po: raise HTTPException(status_code=404, detail="Purchase order not found")
        if po["received"] > 0: raise HTTPException(status_code=400, detail="Cannot delete PO with received stock")
        if po["paid"] > 0: raise HTTPException(status_code=400, detail="Cannot delete PO with payments made")
        cur.execute("UPDATE purchase_orders SET status = 'Deleted' WHERE id = %s", (po_id,))
        conn.commit()
        return {"message": "Purchase order deleted."}
    except HTTPException: raise
    except Exception as e:
        conn.rollback()
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()

@app.post("/api/purchase-orders/receive")
def receive_stock(payload: ReceiveStockPayload):
    conn = get_db(); cur = conn.cursor()
    try:
        total_received_value = 0
        
        for item in payload.items:
            cur.execute("SELECT quantity, cost_price FROM inventory WHERE id = %s FOR UPDATE;", (item.item_id,))
            inv = cur.fetchone()
            if not inv: continue
            
            old_qty, old_cost = inv['quantity'], inv['cost_price']
            cur.execute("SELECT cost_price FROM po_items WHERE id = %s;", (item.po_item_id,))
            po_item = cur.fetchone()
            
            new_cost = po_item['cost_price'] if po_item else old_cost
            total_received_value += (item.qty_received * new_cost)
            
            total_qty = old_qty + item.qty_received
            new_avg_cost = ((max(0, old_qty) * old_cost) + (item.qty_received * new_cost)) / (max(0, old_qty) + item.qty_received) if total_qty > 0 else new_cost
            
            cur.execute("UPDATE inventory SET cost_price = %s WHERE id = %s;", (round(new_avg_cost), item.item_id))
            wh_id = payload.warehouse_id or 1
            log_inventory_movement(cur, item.item_id, item.qty_received, "purchase", f"Stock received from PO #{payload.po_id}", payload.po_id, warehouse_id=wh_id)
            cur.execute("UPDATE po_items SET qty_received = qty_received + %s WHERE id = %s;", (item.qty_received, item.po_item_id))
            
        cur.execute("SELECT SUM(qty_ordered) as ordered, SUM(qty_received) as received FROM po_items WHERE po_id = %s;", (payload.po_id,))
        totals = cur.fetchone()
        status = "Completed" if totals["received"] >= totals["ordered"] else "Partial"
        cur.execute("UPDATE purchase_orders SET status=%s WHERE id=%s;", (status, payload.po_id))
        
        if total_received_value > 0:
            cur.execute("SELECT vendor_id, supplier FROM purchase_orders WHERE id = %s", (payload.po_id,))
            po_row = cur.fetchone()
            v_id = po_row["vendor_id"]

            if v_id:
                cur.execute("""
                    INSERT INTO vendor_transactions (vendor_id, date, transaction_type, description, amount)
                    VALUES (%s, %s, 'bill', %s, %s);
                """, (v_id, now_str()[:10], f"Stock Received PO #{payload.po_id}", total_received_value))

            inv_acct = get_default_account(cur, '1100', 'Inventory Asset', 'Asset')
            ap_acct  = get_default_account(cur, '2000', 'Accounts Payable', 'Liability')
            lines = [
                {'account_id': inv_acct, 'debit': total_received_value},
                {'account_id': ap_acct, 'credit': total_received_value, 'vendor_id': v_id}
            ]
            post_journal_entry(cur, now_str()[:10], f"PO #{payload.po_id} Stock Received", "POReceipt", payload.po_id, lines)

        conn.commit()
        return {"message": "Stock received and cost averaged.", "po_status": status}
    except Exception as e:
        conn.rollback()
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()


# ─────────────────────────────────────────────────────────────────
# SUPPLIER PAYMENTS (WIRED)
# ─────────────────────────────────────────────────────────────────

@app.post("/api/supplier-payments")
def record_supplier_payment(payment: SupplierPaymentCreate):
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("""
            SELECT po.id, po.total_cost, COALESCE(po.paid_amount, 0) AS paid_amount,
                   COALESCE(SUM(pi.qty_received), 0) as total_received
            FROM purchase_orders po LEFT JOIN po_items pi ON po.id = pi.po_id WHERE po.id = %s GROUP BY po.id
        """, (payment.po_id,))
        po = cur.fetchone()
        if not po: raise HTTPException(status_code=404, detail="Purchase order not found")
        if po["total_received"] == 0: raise HTTPException(status_code=400, detail="Cannot record payment for PO with no stock received")
        cur.execute("SELECT COALESCE(SUM(qty_received * cost_price), 0) as payable_amount FROM po_items WHERE po_id = %s", (payment.po_id,))
        payable = cur.fetchone()["payable_amount"]
        remaining = payable - po["paid_amount"]
        if payment.amount > remaining: raise HTTPException(status_code=400, detail=f"Payment exceeds remaining payable amount of {remaining}")
        
        cur.execute("""
            INSERT INTO supplier_payments (po_id, date, amount, method, notes) VALUES (%s, %s, %s, %s, %s) RETURNING id
        """, (payment.po_id, payment.date, payment.amount, payment.method, payment.notes))
        payment_id = cur.fetchone()["id"]
        
        cur.execute("UPDATE purchase_orders SET paid_amount = COALESCE(paid_amount, 0) + %s WHERE id = %s", (payment.amount, payment.po_id))
        cur.execute("""
            SELECT COALESCE(SUM(qty_received * cost_price), 0) as payable, COALESCE(paid_amount, 0) as paid
            FROM purchase_orders po LEFT JOIN po_items pi ON po.id = pi.po_id WHERE po.id = %s GROUP BY po.id
        """, (payment.po_id,))
        updated = cur.fetchone()
        if updated and updated["paid"] >= updated["payable"]:
            cur.execute("UPDATE purchase_orders SET status = 'Paid' WHERE id = %s", (payment.po_id,))

        cur.execute("SELECT vendor_id FROM purchase_orders WHERE id = %s", (payment.po_id,))
        v_id = cur.fetchone()["vendor_id"]
        
        if v_id:
            cur.execute("""
                INSERT INTO vendor_transactions (vendor_id, date, transaction_type, description, amount)
                VALUES (%s, %s, 'payment', %s, %s);
            """, (v_id, payment.date, f"Payment PO #{payment.po_id} - {payment.notes}", payment.amount))

        ap_acct   = get_default_account(cur, '2000', 'Accounts Payable', 'Liability')
        cash_acct = get_default_account(cur, '1000', 'Cash in Hand', 'Asset')
        lines = [
            {'account_id': ap_acct, 'debit': payment.amount, 'vendor_id': v_id},
            {'account_id': cash_acct, 'credit': payment.amount}
        ]
        post_journal_entry(cur, payment.date, f"PO #{payment.po_id} Supplier Payment", "POPayment", payment_id, lines)

        conn.commit()
        return {"message": "Payment recorded", "payment_id": payment_id}
    except HTTPException: raise
    except Exception as e:
        conn.rollback()
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()


# ─────────────────────────────────────────────────────────────────
# DAY CLOSE / SHIFT REPORT
# ─────────────────────────────────────────────────────────────────

@app.get("/api/reports/shift")
def get_shift_report(date: str = None):
    conn = get_db(); cur = conn.cursor()
    try:
        target_date = date if date else datetime.now().strftime("%Y-%m-%d")
        like_date = f"{target_date}%"
        
        cur.execute("SELECT COALESCE(SUM(final_total), 0) as val FROM sales WHERE date::text LIKE %s AND status = 'Completed' AND payment_type = 'Cash'", (like_date,))
        cash_sales = cur.fetchone()['val']
        
        cur.execute("SELECT COALESCE(SUM(final_total), 0) as val FROM sales WHERE date::text LIKE %s AND status = 'Completed' AND payment_type = 'Bank'", (like_date,))
        bank_sales = cur.fetchone()['val']

        cur.execute("SELECT COALESCE(SUM(final_total), 0) as val FROM sales WHERE date::text LIKE %s AND status = 'Completed' AND payment_type = 'Credit'", (like_date,))
        credit_sales = cur.fetchone()['val']
        
        cur.execute("SELECT COALESCE(SUM(ABS(final_total)), 0) as val FROM sales WHERE date::text LIKE %s AND (status = 'Return' OR payment_type = 'Return')", (like_date,))
        cash_returns = cur.fetchone()['val']
        
        cur.execute("SELECT COALESCE(SUM(amount), 0) as val FROM expenses WHERE date::text LIKE %s", (like_date,))
        expenses = cur.fetchone()['val']

        cur.execute("SELECT COALESCE(SUM(amount), 0) as val FROM payment_vouchers WHERE date::text LIKE %s AND payment_method = 'Cash'", (like_date,))
        cash_vouchers = cur.fetchone()['val']
        
        expected_cash = cash_sales + cash_vouchers - cash_returns - expenses
        
        return {
            "date": target_date,
            "cash_sales": cash_sales,
            "bank_sales": bank_sales,
            "credit_sales": credit_sales,
            "cash_returns": cash_returns,
            "expenses": expenses,
            "cash_vouchers": cash_vouchers,
            "expected_cash": expected_cash
        }
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()


# ─────────────────────────────────────────────────────────────────
# VENDORS & ACCOUNTS PAYABLE (WIRED)
# ─────────────────────────────────────────────────────────────────

@app.get("/api/vendors")
def get_vendors():
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("""
            SELECT v.*,
                   COALESCE(SUM(CASE WHEN t.transaction_type = 'bill' THEN t.amount
                                     WHEN t.transaction_type = 'payment' THEN -t.amount
                                     ELSE 0 END), 0) + v.opening_balance as balance
            FROM vendors v
            LEFT JOIN vendor_transactions t ON v.id = t.vendor_id
            GROUP BY v.id
            ORDER BY v.name;
        """)
        return {"data": cur.fetchall()}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()

@app.post("/api/vendors")
def create_vendor(v: VendorCreate):
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("""
            INSERT INTO vendors (vendor_code, name, phone, address, opening_balance)
            VALUES (%s, %s, %s, %s, %s) RETURNING id;
        """, (v.vendor_code, v.name, v.phone, v.address, v.opening_balance))
        conn.commit()
        return {"message": "Vendor created"}
    except Exception as e:
        conn.rollback()
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()

@app.get("/api/vendors/{vendor_id}/ledger")
def get_vendor_ledger(vendor_id: int):
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("""
            SELECT id, date::text, description, transaction_type, amount,
                   CASE WHEN transaction_type = 'bill' THEN amount
                        WHEN transaction_type = 'payment' THEN -amount
                        ELSE amount END as signed_amount,
                   SUM(CASE WHEN transaction_type = 'bill' THEN amount
                            WHEN transaction_type = 'payment' THEN -amount
                            ELSE amount END) OVER (ORDER BY date::text, id) as running_balance
            FROM vendor_transactions 
            WHERE vendor_id = %s
            ORDER BY date::text DESC, id DESC;
        """, (vendor_id,))
        return {"data": cur.fetchall()}
    except Exception as e:
        return {"data": []}
    finally:
        cur.close(); conn.close()

@app.post("/api/vendors/{vendor_id}/transactions")
def add_vendor_transaction(vendor_id: int, t: VendorTransactionCreate):
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("""
            INSERT INTO vendor_transactions (vendor_id, date, transaction_type, description, amount)
            VALUES (%s, %s, %s, %s, %s) RETURNING id;
        """, (vendor_id, t.date, t.transaction_type, t.description, t.amount))
        new_id = cur.fetchone()["id"]
        
        if t.transaction_type == 'payment' and t.bank_account_id:
            cur.execute("""
                INSERT INTO bank_transactions (bank_account_id, date, transaction_type, description, amount)
                VALUES (%s, %s, 'withdrawal', %s, %s);
            """, (t.bank_account_id, t.date, f"Payment to Vendor #{vendor_id} - {t.description}", t.amount))
            cur.execute("UPDATE bank_accounts SET current_balance = current_balance - %s WHERE id = %s;", (t.amount, t.bank_account_id))

        ap_acct = get_default_account(cur, '2000', 'Accounts Payable', 'Liability')
        
        if t.transaction_type == 'payment':
            if t.bank_account_id:
                cur.execute("SELECT account_code, bank_name FROM bank_accounts WHERE id = %s", (t.bank_account_id,))
                bank = cur.fetchone()
                cr_acct = get_default_account(cur, bank['account_code'], bank['bank_name'], 'Asset')
            else:
                cr_acct = get_default_account(cur, '1000', 'Cash in Hand', 'Asset')
                
            lines = [
                {'account_id': ap_acct, 'debit': t.amount, 'vendor_id': vendor_id},
                {'account_id': cr_acct, 'credit': t.amount}
            ]
            post_journal_entry(cur, t.date, f"Vendor Payment: {t.description}", "VendorPayment", new_id, lines)
            
        elif t.transaction_type == 'bill':
            inv_acct = get_default_account(cur, '1100', 'Inventory Asset', 'Asset')
            lines = [
                {'account_id': inv_acct, 'debit': t.amount},
                {'account_id': ap_acct, 'credit': t.amount, 'vendor_id': vendor_id}
            ]
            post_journal_entry(cur, t.date, f"Vendor Bill: {t.description}", "VendorBill", new_id, lines)

        conn.commit()
        return {"message": "Transaction recorded successfully"}
    except Exception as e:
        conn.rollback()
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()


# ─────────────────────────────────────────────────────────────────
# CHART OF ACCOUNTS, BANKS, AND JOURNALS
# ─────────────────────────────────────────────────────────────────

@app.get("/api/accounting/coa")
def get_chart_of_accounts():
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("SELECT * FROM chart_of_accounts ORDER BY account_type, account_code;")
        return {"data": cur.fetchall()}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()

@app.post("/api/accounting/coa")
def create_account(acc: ChartOfAccountCreate):
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("""
            INSERT INTO chart_of_accounts (account_code, account_name, account_type, description)
            VALUES (%s, %s, %s, %s) RETURNING id;
        """, (acc.account_code, acc.account_name, acc.account_type, acc.description))
        conn.commit()
        return {"message": "Account created"}
    except Exception as e:
        conn.rollback()
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()

@app.get("/api/accounting/journals")
def get_journals():
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("SELECT * FROM journal_entries ORDER BY id DESC LIMIT 100;")
        jes = cur.fetchall()
        for je in jes:
            cur.execute("""
                SELECT jl.*, c.account_code, c.account_name 
                FROM journal_entry_lines jl
                JOIN chart_of_accounts c ON jl.account_id = c.id
                WHERE jl.journal_entry_id = %s
            """, (je['id'],))
            je['lines'] = cur.fetchall()
        return {"data": jes}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()


# ─────────────────────────────────────────────────────────────────
# TRIAL BALANCE
# ─────────────────────────────────────────────────────────────────

@app.get("/api/accounting/trial-balance")
def get_trial_balance():
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("""
            SELECT c.account_code, c.account_name, c.account_type,
                   COALESCE(SUM(jl.debit_amount), 0) as total_debit,
                   COALESCE(SUM(jl.credit_amount), 0) as total_credit
            FROM chart_of_accounts c
            JOIN journal_entry_lines jl ON c.id = jl.account_id
            GROUP BY c.id, c.account_code, c.account_name, c.account_type
            HAVING COALESCE(SUM(jl.debit_amount), 0) > 0 OR COALESCE(SUM(jl.credit_amount), 0) > 0
            ORDER BY c.account_code;
        """)
        return {"data": cur.fetchall()}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()


# ─────────────────────────────────────────────────────────────────
# PROFIT & LOSS (INCOME STATEMENT)
# ─────────────────────────────────────────────────────────────────

@app.get("/api/accounting/profit-loss")
def get_profit_loss(from_date: str = None, to_date: str = None):
    conn = get_db(); cur = conn.cursor()
    try:
        date_filter = ""
        params = []
        if from_date and to_date:
            date_filter = "AND je.date::text >= %s AND je.date::text <= %s || ' 23:59:59'"
            params.extend([from_date, to_date])

        query = f"""
            SELECT c.account_code, c.account_name, c.account_type,
                   COALESCE(SUM(jl.debit_amount), 0) as total_debit,
                   COALESCE(SUM(jl.credit_amount), 0) as total_credit
            FROM chart_of_accounts c
            JOIN journal_entry_lines jl ON c.id = jl.account_id
            JOIN journal_entries je ON jl.journal_entry_id = je.id
            WHERE c.account_code LIKE '4%%' OR c.account_code LIKE '5%%' 
               OR LOWER(TRIM(c.account_type)) IN ('revenue', 'expense', 'income')
            {date_filter}
            GROUP BY c.id, c.account_code, c.account_name, c.account_type
            HAVING COALESCE(SUM(jl.debit_amount), 0) > 0 OR COALESCE(SUM(jl.credit_amount), 0) > 0
            ORDER BY c.account_code;
        """
        cur.execute(query, params)
        return {"data": cur.fetchall()}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()


# ─────────────────────────────────────────────────────────────────
# CUSTOMER STATEMENT (ACCOUNTS RECEIVABLE LEDGER)
# ─────────────────────────────────────────────────────────────────

@app.get("/api/customers/{customer_id}/statement")
def get_customer_statement(customer_id: int):
    conn = get_db(); cur = conn.cursor()
    try:
        query = """
            SELECT je.date, je.entry_no, jl.description, 
                   jl.debit_amount, jl.credit_amount
            FROM journal_entry_lines jl
            JOIN journal_entries je ON jl.journal_entry_id = je.id
            JOIN chart_of_accounts c ON jl.account_id = c.id
            WHERE jl.customer_id = %s AND c.account_code LIKE '12%%'
            ORDER BY je.date ASC, je.id ASC;
        """
        cur.execute(query, (customer_id,))
        return {"data": cur.fetchall()}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()


# ─────────────────────────────────────────────────────────────────
# VENDOR STATEMENT (ACCOUNTS PAYABLE LEDGER)
# ─────────────────────────────────────────────────────────────────

@app.get("/api/vendors/{vendor_id}/statement")
def get_vendor_statement(vendor_id: int):
    conn = get_db(); cur = conn.cursor()
    try:
        query = """
            SELECT je.date, je.entry_no, jl.description, 
                   jl.debit_amount, jl.credit_amount
            FROM journal_entry_lines jl
            JOIN journal_entries je ON jl.journal_entry_id = je.id
            JOIN chart_of_accounts c ON jl.account_id = c.id
            WHERE jl.vendor_id = %s AND c.account_code LIKE '20%%'
            ORDER BY je.date ASC, je.id ASC;
        """
        cur.execute(query, (vendor_id,))
        return {"data": cur.fetchall()}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()


# ─────────────────────────────────────────────────────────────────
# DAILY EXPENSES (PROFIT & LOSS)
# ─────────────────────────────────────────────────────────────────
import time

@app.get("/api/expenses/form-data")
def get_expense_form_data():
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("SELECT id, account_name, account_code FROM chart_of_accounts WHERE account_type = 'Expense' ORDER BY account_name")
        expense_accounts = cur.fetchall()
        
        cur.execute("""
            SELECT c.id, c.account_name, c.account_code,
                   COALESCE(SUM(jl.debit_amount - jl.credit_amount), 0) as balance
            FROM chart_of_accounts c
            LEFT JOIN journal_entry_lines jl ON c.id = jl.account_id
            WHERE c.account_type = 'Asset' AND (c.account_name ILIKE '%cash%' OR c.account_name ILIKE '%bank%')
            GROUP BY c.id, c.account_name, c.account_code
            ORDER BY c.account_name
        """)
        payment_accounts = cur.fetchall()
        
        return {"expense_accounts": expense_accounts, "payment_accounts": payment_accounts}
    finally:
        cur.close(); conn.close()

@app.get("/api/expenses/recent")
def get_recent_expenses():
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("""
            SELECT je.date, je.entry_no, jl.description, jl.debit_amount as amount, c.account_name as category
            FROM journal_entry_lines jl
            JOIN journal_entries je ON jl.journal_entry_id = je.id
            JOIN chart_of_accounts c ON jl.account_id = c.id
            WHERE c.account_type = 'Expense' AND jl.debit_amount > 0
            ORDER BY je.date DESC, je.id DESC LIMIT 50
        """)
        return {"data": cur.fetchall()}
    finally:
        cur.close(); conn.close()

@app.post("/api/expenses")
def record_expense(data: dict):
    conn = get_db(); cur = conn.cursor()
    try:
        amount = int(data.get("amount") or 0)
        date_str = data.get("date")
        desc = data.get("description", "Shop Expense")

        if amount <= 0:
            raise HTTPException(status_code=422, detail="Invalid amount")
        if not date_str:
            raise HTTPException(status_code=422, detail="Missing date")

        if data.get("expense_account_id") and data.get("payment_account_id"):
            entry_no = f"EXP-{int(time.time())}"
            cur.execute(
                """
                INSERT INTO journal_entries (entry_no, date, description, total_debit, total_credit, reference_type)
                VALUES (%s, %s, %s, %s, %s, 'expense') RETURNING id
                """,
                (entry_no, date_str, desc, amount, amount),
            )
            je_id = cur.fetchone()["id"]

            cur.execute(
                """
                INSERT INTO journal_entry_lines (journal_entry_id, account_id, description, debit_amount, credit_amount)
                VALUES (%s, %s, %s, %s, 0)
                """,
                (je_id, data["expense_account_id"], desc, amount),
            )
            cur.execute(
                """
                INSERT INTO journal_entry_lines (journal_entry_id, account_id, description, debit_amount, credit_amount)
                VALUES (%s, %s, %s, 0, %s)
                """,
                (je_id, data["payment_account_id"], desc, amount),
            )

            conn.commit()
            return {"status": "success"}

        cur.execute(
            "INSERT INTO expenses (date, description, amount) VALUES (%s,%s,%s) RETURNING id;",
            (date_str, desc, amount),
        )
        new_id = cur.fetchone()["id"]
        conn.commit()
        return {"message": "Expense added.", "id": new_id}
    except HTTPException:
        conn.rollback()
        raise
    except Exception as e:
        conn.rollback()
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()


@app.get("/api/expenses")
def get_expenses(from_date: str = None, to_date: str = None):
    conn = get_db(); cur = conn.cursor()
    try:
        if from_date and to_date:
            cur.execute(
                "SELECT * FROM expenses WHERE date::text >= %s AND date::text <= %s || ' 23:59:59' ORDER BY id DESC;",
                (from_date, to_date),
            )
        else:
            cur.execute("SELECT * FROM expenses ORDER BY id DESC LIMIT 100;")
        return {"data": cur.fetchall()}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()


@app.delete("/api/expenses/{expense_id}")
def delete_expense(expense_id: int, user_id: Optional[int] = None):
    if not is_manager_or_admin(user_id):
        raise HTTPException(status_code=403, detail="Only manager or admin can delete expenses")
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("DELETE FROM expenses WHERE id = %s;", (expense_id,))
        conn.commit()
        return {"message": "Expense deleted."}
    except Exception as e:
        conn.rollback()
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()


# ─────────────────────────────────────────────────────────────────
# INTERNAL TRANSFERS (CASH TO BANK)
# ─────────────────────────────────────────────────────────────────

@app.post("/api/accounting/transfer")
def record_internal_transfer(data: dict):
    conn = get_db(); cur = conn.cursor()
    try:
        amount = int(data['amount'])
        from_id = data['from_account_id']
        to_id   = data['to_account_id']
        desc    = data.get('description', 'Internal Transfer')
        date_str = data.get('date')
        
        entry_no = f"TRF-{int(time.time())}"
        
        cur.execute("""
            INSERT INTO journal_entries (entry_no, date, description, total_debit, total_credit, reference_type)
            VALUES (%s, %s, %s, %s, %s, 'transfer') RETURNING id
        """, (entry_no, date_str, desc, amount, amount))
        je_id = cur.fetchone()['id']
        
        cur.execute("""
            INSERT INTO journal_entry_lines (journal_entry_id, account_id, description, debit_amount, credit_amount)
            VALUES (%s, %s, %s, %s, 0)
        """, (je_id, to_id, desc, amount))
        
        cur.execute("""
            INSERT INTO journal_entry_lines (journal_entry_id, account_id, description, debit_amount, credit_amount)
            VALUES (%s, %s, %s, 0, %s)
        """, (je_id, from_id, desc, amount))
        
        conn.commit()
        return {"status": "success"}
    except Exception as e:
        conn.rollback()
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()


# ─────────────────────────────────────────────────────────────────
# WAREHOUSES & MULTI-LOCATION STOCK
# ─────────────────────────────────────────────────────────────────

@app.get("/api/warehouses")
def get_warehouses():
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("SELECT * FROM warehouses WHERE is_active = true ORDER BY id;")
        return {"data": cur.fetchall()}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()

@app.post("/api/warehouses")
def add_warehouse(payload: WarehouseCreate, user_id: Optional[int] = None):
    if not is_manager_or_admin(user_id):
        raise HTTPException(status_code=403, detail="Only manager/admin can add warehouses")
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("INSERT INTO warehouses (name, address) VALUES (%s, %s) RETURNING id;",
                   (payload.name, payload.address))
        conn.commit()
        return {"message": "Warehouse added"}
    except Exception as e:
        conn.rollback()
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()

@app.get("/api/inventory/stock-levels")
def get_all_stock_levels(product_id: Optional[int] = None):
    conn = get_db(); cur = conn.cursor()
    try:
        query = """
            SELECT sl.*, w.name as warehouse_name, i.name as product_name, i.sku
            FROM stock_levels sl
            JOIN warehouses w ON sl.warehouse_id = w.id
            JOIN inventory i ON sl.product_id = i.id
        """
        params = []
        if product_id:
            query += " WHERE sl.product_id = %s"
            params.append(product_id)
        cur.execute(query, params)
        return {"data": cur.fetchall()}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()

@app.post("/api/inventory/transfer")
def transfer_stock(payload: StockTransferPayload):
    conn = get_db(); cur = conn.cursor()
    try:
        # 1. Validate 'From' Warehouse Stock
        cur.execute("SELECT quantity FROM stock_levels WHERE warehouse_id = %s AND product_id = %s FOR UPDATE",
                   (payload.from_warehouse_id, payload.product_id))
        row = cur.fetchone()
        if not row or row["quantity"] < payload.qty:
            raise HTTPException(status_code=400, detail="Insufficient stock in source warehouse")

        # 2. Deduct from 'From'
        cur.execute("UPDATE stock_levels SET quantity = quantity - %s WHERE warehouse_id = %s AND product_id = %s",
                   (payload.qty, payload.from_warehouse_id, payload.product_id))

        # 3. Add to 'To'
        cur.execute("""
            INSERT INTO stock_levels (warehouse_id, product_id, quantity)
            VALUES (%s, %s, %s)
            ON CONFLICT (warehouse_id, product_id)
            DO UPDATE SET quantity = stock_levels.quantity + EXCLUDED.quantity
        """, (payload.to_warehouse_id, payload.product_id, payload.qty))

        # 4. Log Transfer
        cur.execute("""
            INSERT INTO stock_transfers (from_warehouse_id, to_warehouse_id, product_id, qty, created_by)
            VALUES (%s, %s, %s, %s, %s)
        """, (payload.from_warehouse_id, payload.to_warehouse_id, payload.product_id, payload.qty, payload.created_by))

        conn.commit()
        return {"message": "Stock transferred successfully"}
    except HTTPException:
        conn.rollback()
        raise
    except Exception as e:
        conn.rollback()
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()

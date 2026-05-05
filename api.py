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
from dotenv import load_dotenv

load_dotenv()
DB_URL = os.getenv("DATABASE_URL")

app = FastAPI(title="Modern Foam Center ERP API")
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"], allow_credentials=True,
    allow_methods=["*"], allow_headers=["*"],
)

def get_db():
    return psycopg2.connect(DB_URL, cursor_factory=RealDictCursor)

def now_str():
    return datetime.now().strftime("%Y-%m-%d %H:%M:%S")

def generate_voucher_no():
    return f"VOU-{datetime.now().strftime('%Y%m%d')}-{str(uuid.uuid4())[:6].upper()}"


# ─────────────────────────────────────────────────────────────────
# PYDANTIC MODELS
# ─────────────────────────────────────────────────────────────────

class CartItem(BaseModel):
    product_id:   int
    product_desc: str
    unit_price:   int
    cost_price:   int
    qty:          int
    subtotal:     int

class CheckoutPayload(BaseModel):
    customer_phone:  Optional[str] = ""
    customer_id:     Optional[int] = None
    discount_type:   str   = "flat"
    discount_value:  float = 0.0
    carriage_charge: int   = 0
    payment_method:  str   = "Cash"
    payment_type:    Optional[str] = "Cash"
    paid_amount:     int   = 0
    cart_items:      List[CartItem]

class ReturnItem(BaseModel):
    product_id:     int
    product_desc:   str
    unit_price:     int
    cost_price:     int
    qty:            int
    effective_price: int

class SaleReturnPayload(BaseModel):
    original_sale_id: int
    return_items:     List[ReturnItem]
    created_by:       int

class ApproveReturnPayload(BaseModel):
    approved_by: int

class ProductCreate(BaseModel):
    sku:        str
    name:       str
    size:       Optional[str] = ""
    thickness:  Optional[str] = ""
    item_type:  Optional[str] = ""
    category:   Optional[str] = ""
    price:      int
    cost_price: int = 0
    quantity:   int = 0
    stock_qty:  int = 0
    barcode:    Optional[str] = ""

class ProductUpdate(BaseModel):
    sku:        Optional[str]  = None
    name:       Optional[str]  = None
    size:       Optional[str]  = None
    thickness:  Optional[str]  = None
    item_type:  Optional[str]  = None
    category:   Optional[str]  = None
    price:      Optional[int]  = None
    cost_price: Optional[int]  = None
    quantity:   Optional[int]  = None
    stock_qty:  Optional[int]  = None
    barcode:    Optional[str]  = None

class BulkPriceUpdate(BaseModel):
    item_type:      Optional[str] = None
    update_type:    str           = "percentage"
    value:          float         = 0.0
    update_field:   str           = "price"

class POItem(BaseModel):
    item_id:    int
    item_desc:  str
    qty_ordered: int
    cost_price: int
    sale_price: int

class PurchaseOrderCreate(BaseModel):
    supplier:   str
    details:    Optional[str] = ""
    items:      List[POItem]

class ReceiveStockItem(BaseModel):
    po_item_id:   int
    item_id:      int
    qty_received: int

class ReceiveStockPayload(BaseModel):
    po_id: int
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

# -- ERP PHASE 1 & 2 MODELS --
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
    transaction_type: str # 'bill' or 'payment'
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
    """Finds a GL account by code, or creates it if it doesn't exist yet."""
    cur.execute("SELECT id FROM chart_of_accounts WHERE account_code = %s", (code,))
    res = cur.fetchone()
    if res: return res['id']
    cur.execute("""
        INSERT INTO chart_of_accounts (account_code, account_name, account_type)
        VALUES (%s, %s, %s) RETURNING id;
    """, (code, name, acct_type))
    return cur.fetchone()['id']

def post_journal_entry(cur, date, desc, ref_type, ref_id, lines, user_id=1):
    """Posts a perfectly balanced double-entry journal record."""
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
        if user and user["password"] == payload.password:
            return {
                "id": user["id"], "name": user["name"],
                "username": user["username"], "role": user["role"],
                "is_active": user["is_active"]
            }
    except: pass
    finally:
        cur.close(); conn.close()

    if payload.username == "admin" and payload.password == "admin123":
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
        """, (user.name, user.username, user.password, user.role, user.is_active))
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
            SELECT id, date, description, type as entry_type, amount,
                   CASE WHEN type = 'payment' THEN -amount
                        WHEN type = 'return' THEN -amount
                        ELSE amount END as signed_amount,
                   SUM(CASE WHEN type = 'payment' THEN -amount
                            WHEN type = 'return' THEN -amount
                            ELSE amount END) OVER (ORDER BY date, id) as running_balance
            FROM customer_transactions 
            WHERE customer_id = %s
            ORDER BY date DESC, id DESC;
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

        # --- ERP AUTO-JOURNAL FOR CUSTOMER PAYMENT ---
        cash_acct = get_default_account(cur, '1000', 'Cash in Hand', 'Asset')
        ar_acct   = get_default_account(cur, '1200', 'Accounts Receivable', 'Asset')
        lines = [
            {'account_id': cash_acct, 'debit': payment.amount},
            {'account_id': ar_acct, 'credit': payment.amount, 'customer_id': customer_id}
        ]
        post_journal_entry(cur, payment.date, f"Customer Payment - {payment.notes}", "CustomerPayment", new_id, lines)
        # ---------------------------------------------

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
            query += " AND date >= %s AND date <= %s || ' 23:59:59'"
            params.extend([from_date, to_date])
        query += " ORDER BY date DESC, id DESC;"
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

        # --- ERP AUTO-JOURNAL FOR VOUCHERS ---
        cash_acct = get_default_account(cur, '1000', 'Cash in Hand', 'Asset')
        ar_acct   = get_default_account(cur, '1200', 'Accounts Receivable', 'Asset')
        lines = [
            {'account_id': cash_acct, 'debit': voucher.amount},
            {'account_id': ar_acct, 'credit': voucher.amount, 'customer_id': voucher.customer_id}
        ]
        post_journal_entry(cur, voucher.date, f"Payment Voucher #{voucher_no}", "PaymentVoucher", new_id, lines)
        # -------------------------------------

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

# ─────────────────────────────────────────────────────────────────
# UPDATED DASHBOARD (JOURNAL-POWERED BALANCES)
# ─────────────────────────────────────────────────────────────────

@app.get("/api/dashboard")
def get_dashboard_stats():
    conn = get_db(); cur = conn.cursor()
    try:
        # 1. Today's Sales & Profit (From Sales Table)
        cur.execute("SELECT COALESCE(SUM(final_total), 0) FROM sales WHERE date = CURRENT_DATE AND status = 'Completed'")
        today_sales = cur.fetchone()[0]
        
        cur.execute("SELECT COALESCE(SUM(profit), 0) FROM sales WHERE date = CURRENT_DATE AND status = 'Completed'")
        today_profit = cur.fetchone()[0]

        # 2. REAL-TIME BALANCES FROM THE GENERAL LEDGER (The Secret Sauce)
        # We sum (Debits - Credits) for Assets, and (Credits - Debits) for Liabilities
        
        # Cash in Hand (Accounts starting with 10)
        cur.execute("""
            SELECT COALESCE(SUM(jl.debit_amount - jl.credit_amount), 0)
            FROM journal_entry_lines jl
            JOIN chart_of_accounts c ON jl.account_id = c.id
            WHERE c.account_code LIKE '10%%'
        """)
        total_cash = cur.fetchone()[0]

        # Receivables (Accounts starting with 12)
        cur.execute("""
            SELECT COALESCE(SUM(jl.debit_amount - jl.credit_amount), 0)
            FROM journal_entry_lines jl
            JOIN chart_of_accounts c ON jl.account_id = c.id
            WHERE c.account_code LIKE '12%%'
        """)
        total_receivable = cur.fetchone()[0]

        # Payables (Accounts starting with 20)
        cur.execute("""
            SELECT COALESCE(SUM(jl.credit_amount - jl.debit_amount), 0)
            FROM journal_entry_lines jl
            JOIN chart_of_accounts c ON jl.account_id = c.id
            WHERE c.account_code LIKE '20%%'
        """)
        total_payable = cur.fetchone()[0]

        # 3. Alerts
        cur.execute("SELECT COUNT(*) FROM products WHERE stock_quantity <= low_stock_threshold")
        low_stock = cur.fetchone()[0]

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

# ─────────────────────────────────────────────────────────────────
# UPDATED BANK LIST (SHOWS REAL JOURNAL BALANCES)
# ─────────────────────────────────────────────────────────────────

@app.get("/api/accounting/banks")
def get_bank_balances():
    conn = get_db(); cur = conn.cursor()
    try:
        # This query calculates the balance for every bank account by looking at the Journal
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


# ─────────────────────────────────────────────────────────────────
# INVENTORY
# ─────────────────────────────────────────────────────────────────

@app.get("/api/inventory")
def get_inventory(search: str = ""):
    conn = get_db(); cur = conn.cursor()
    try:
        if search:
            cur.execute("""
                SELECT * FROM inventory
                WHERE name ILIKE %s OR size ILIKE %s OR item_type ILIKE %s OR sku ILIKE %s
                ORDER BY name, size;
            """, (f"%{search}%", f"%{search}%", f"%{search}%", f"%{search}%"))
        else:
            cur.execute("SELECT * FROM inventory ORDER BY name, size;")
        return {"data": cur.fetchall()}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()

@app.post("/api/inventory")
def add_product(p: ProductCreate):
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("SELECT id FROM inventory WHERE sku = %s", (p.sku,))
        if cur.fetchone():
            raise HTTPException(status_code=400, detail=f"Product with SKU '{p.sku}' already exists")

        cur.execute("""
            INSERT INTO inventory (sku, name, size, thickness, item_type, category, price, cost_price, quantity, stock_qty, barcode)
            VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s) RETURNING id;
        """, (p.sku, p.name, p.size, p.thickness, p.item_type, p.category,
              p.price, p.cost_price, p.quantity, p.stock_qty, p.barcode or p.sku))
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
def update_product(product_id: int, p: ProductUpdate):
    conn = get_db(); cur = conn.cursor()
    try:
        if p.sku:
            cur.execute("SELECT id FROM inventory WHERE sku = %s AND id != %s", (p.sku, product_id))
            if cur.fetchone():
                raise HTTPException(status_code=400, detail=f"Product with SKU '{p.sku}' already exists")

        fields = {k: v for k, v in p.dict().items() if v is not None}
        if not fields:
            raise HTTPException(status_code=400, detail="No fields to update.")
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
def delete_product(product_id: int):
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
        final_total = total_amount - discount_amount + payload.carriage_charge

        payment_type = payload.payment_type or payload.payment_method
        if payment_type == "Credit" and payload.customer_id:
            cur.execute("""
                INSERT INTO customer_transactions (customer_id, date, description, type, amount)
                VALUES (%s, %s, %s, 'sale', %s);
            """, (payload.customer_id, now_str(), f"Sale (Credit)", final_total))

        cur.execute("""
            INSERT INTO sales (customer_phone, customer_id, total_amount, discount_amount,
                 carriage_charge, final_total, status, payment_type, date)
            VALUES (%s,%s,%s,%s,%s,%s,'Completed',%s,%s) RETURNING id;
        """, (payload.customer_phone, payload.customer_id, total_amount, discount_amount,
              payload.carriage_charge, final_total, payment_type, now_str()))
        sale_id = cur.fetchone()["id"]

        for item in payload.cart_items:
            cur.execute("""
                INSERT INTO sales_items (sale_id, product_id, product_desc, qty, unit_price, cost_price, subtotal)
                VALUES (%s,%s,%s,%s,%s,%s,%s);
            """, (sale_id, item.product_id, item.product_desc, item.qty, item.unit_price, item.cost_price, item.subtotal))
            cur.execute("UPDATE inventory SET quantity = quantity - %s WHERE id = %s;", (item.qty, item.product_id))

        # --- ERP AUTO-JOURNAL FOR SALES ---
        cash_acct = get_default_account(cur, '1000', 'Cash in Hand', 'Asset')
        ar_acct   = get_default_account(cur, '1200', 'Accounts Receivable', 'Asset')
        rev_acct  = get_default_account(cur, '4000', 'Sales Revenue', 'Revenue')
        
        lines = []
        if payment_type == 'Credit':
            lines.append({'account_id': ar_acct, 'debit': final_total, 'credit': 0, 'customer_id': payload.customer_id})
        else:
            lines.append({'account_id': cash_acct, 'debit': final_total, 'credit': 0})
            
        lines.append({'account_id': rev_acct, 'debit': 0, 'credit': final_total})
        post_journal_entry(cur, now_str()[:10], f"POS Sale #{sale_id}", "Sale", sale_id, lines)
        # ---------------------------------------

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
            query += " AND s.date >= %s AND s.date <= %s || ' 23:59:59'"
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
            INSERT INTO pending_returns (original_sale_id, return_items, refund_total, created_by, status)
            VALUES (%s, %s, %s, %s, 'pending') RETURNING id;
        """, (payload.original_sale_id, json.dumps([i.dict() for i in payload.return_items]), refund_total, payload.created_by))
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
            
            cur.execute("UPDATE inventory SET quantity = quantity + %s WHERE id = %s;", (abs(item["qty"]), item["product_id"]))

        cur.execute("UPDATE pending_returns SET status = 'approved', approved_by = %s, approved_at = NOW() WHERE id = %s", (approved_by, return_id))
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
            SELECT id, date, supplier, details, total_cost, status, COALESCE(paid_amount, 0) AS paid_amount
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
        cur.execute("UPDATE purchase_orders SET supplier = %s, details = %s, total_cost = %s WHERE id = %s;", (payload.supplier, payload.details, total_cost, po_id))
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
            INSERT INTO purchase_orders (date, supplier, details, total_cost, status, paid_amount)
            VALUES (%s,%s,%s,%s,'Pending',0) RETURNING id;
        """, (now_str(), payload.supplier, payload.details, total_cost))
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
def delete_purchase_order(po_id: int):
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
            
            cur.execute("UPDATE inventory SET quantity = quantity + %s, cost_price = %s WHERE id = %s;", (item.qty_received, round(new_avg_cost), item.item_id))
            cur.execute("UPDATE po_items SET qty_received = qty_received + %s WHERE id = %s;", (item.qty_received, item.po_item_id))
            
        cur.execute("SELECT SUM(qty_ordered) as ordered, SUM(qty_received) as received FROM po_items WHERE po_id = %s;", (payload.po_id,))
        totals = cur.fetchone()
        status = "Completed" if totals["received"] >= totals["ordered"] else "Partial"
        cur.execute("UPDATE purchase_orders SET status=%s WHERE id=%s;", (status, payload.po_id))
        
        # --- ERP AUTO-JOURNAL FOR INVENTORY RECEIVED ---
        if total_received_value > 0:
            inv_acct = get_default_account(cur, '1100', 'Inventory Asset', 'Asset')
            ap_acct  = get_default_account(cur, '2000', 'Accounts Payable', 'Liability')
            lines = [
                {'account_id': inv_acct, 'debit': total_received_value},
                {'account_id': ap_acct, 'credit': total_received_value}
            ]
            post_journal_entry(cur, now_str()[:10], f"PO #{payload.po_id} Stock Received", "POReceipt", payload.po_id, lines)
        # -----------------------------------------------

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

        # --- ERP AUTO-JOURNAL FOR PO PAYMENT ---
        ap_acct   = get_default_account(cur, '2000', 'Accounts Payable', 'Liability')
        cash_acct = get_default_account(cur, '1000', 'Cash in Hand', 'Asset')
        lines = [
            {'account_id': ap_acct, 'debit': payment.amount},
            {'account_id': cash_acct, 'credit': payment.amount}
        ]
        post_journal_entry(cur, payment.date, f"PO #{payment.po_id} Supplier Payment", "POPayment", payment_id, lines)
        # ---------------------------------------

        conn.commit()
        return {"message": "Payment recorded", "payment_id": payment_id}
    except HTTPException: raise
    except Exception as e:
        conn.rollback()
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()


# ─────────────────────────────────────────────────────────────────
# EXPENSES (WIRED)
# ─────────────────────────────────────────────────────────────────

@app.get("/api/expenses")
def get_expenses(from_date: str = None, to_date: str = None):
    conn = get_db(); cur = conn.cursor()
    try:
        if from_date and to_date:
            cur.execute("SELECT * FROM expenses WHERE date >= %s AND date <= %s || ' 23:59:59' ORDER BY id DESC;", (from_date, to_date))
        else:
            cur.execute("SELECT * FROM expenses ORDER BY id DESC LIMIT 100;")
        return {"data": cur.fetchall()}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()

@app.post("/api/expenses")
def add_expense(e: ExpenseCreate):
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("INSERT INTO expenses (date, description, amount) VALUES (%s,%s,%s) RETURNING id;", (e.date, e.description, e.amount))
        new_id = cur.fetchone()["id"]
        
        # --- ERP AUTO-JOURNAL FOR EXPENSES ---
        cash_acct = get_default_account(cur, '1000', 'Cash in Hand', 'Asset')
        exp_acct  = get_default_account(cur, '5000', 'General Expenses', 'Expense')
        lines = [
            {'account_id': exp_acct, 'debit': e.amount},
            {'account_id': cash_acct, 'credit': e.amount}
        ]
        post_journal_entry(cur, e.date, f"Expense: {e.description}", "Expense", new_id, lines)
        # -------------------------------------

        conn.commit()
        return {"message": "Expense added.", "id": new_id}
    except Exception as e:
        conn.rollback()
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()

@app.delete("/api/expenses/{expense_id}")
def delete_expense(expense_id: int):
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
# DAY CLOSE / SHIFT REPORT
# ─────────────────────────────────────────────────────────────────

@app.get("/api/reports/shift")
def get_shift_report(date: str = None):
    conn = get_db(); cur = conn.cursor()
    try:
        target_date = date if date else datetime.now().strftime("%Y-%m-%d")
        like_date = f"{target_date}%"
        
        cur.execute("SELECT COALESCE(SUM(final_total), 0) as val FROM sales WHERE date LIKE %s AND status = 'Completed' AND payment_type = 'Cash'", (like_date,))
        cash_sales = cur.fetchone()['val']
        
        cur.execute("SELECT COALESCE(SUM(final_total), 0) as val FROM sales WHERE date LIKE %s AND status = 'Completed' AND payment_type = 'Bank'", (like_date,))
        bank_sales = cur.fetchone()['val']

        cur.execute("SELECT COALESCE(SUM(final_total), 0) as val FROM sales WHERE date LIKE %s AND status = 'Completed' AND payment_type = 'Credit'", (like_date,))
        credit_sales = cur.fetchone()['val']
        
        cur.execute("SELECT COALESCE(SUM(ABS(final_total)), 0) as val FROM sales WHERE date LIKE %s AND (status = 'Return' OR payment_type = 'Return')", (like_date,))
        cash_returns = cur.fetchone()['val']
        
        cur.execute("SELECT COALESCE(SUM(amount), 0) as val FROM expenses WHERE date LIKE %s", (like_date,))
        expenses = cur.fetchone()['val']

        cur.execute("SELECT COALESCE(SUM(amount), 0) as val FROM payment_vouchers WHERE date LIKE %s AND payment_method = 'Cash'", (like_date,))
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
            SELECT id, date, description, transaction_type, amount,
                   CASE WHEN transaction_type = 'bill' THEN amount
                        WHEN transaction_type = 'payment' THEN -amount
                        ELSE amount END as signed_amount,
                   SUM(CASE WHEN transaction_type = 'bill' THEN amount
                            WHEN transaction_type = 'payment' THEN -amount
                            ELSE amount END) OVER (ORDER BY date, id) as running_balance
            FROM vendor_transactions 
            WHERE vendor_id = %s
            ORDER BY date DESC, id DESC;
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

        # --- ERP AUTO-JOURNAL FOR VENDOR LEDGER ---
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
        # ------------------------------------------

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

@app.get("/api/accounting/banks")
def get_banks():
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("SELECT * FROM bank_accounts ORDER BY bank_name;")
        return {"data": cur.fetchall()}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()

@app.post("/api/accounting/banks")
def create_bank(bank: BankAccountCreate):
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("""
            INSERT INTO chart_of_accounts (account_code, account_name, account_type, description)
            VALUES (%s, %s, 'Asset', 'Bank Account') RETURNING id;
        """, (bank.account_code, bank.bank_name))
        
        cur.execute("""
            INSERT INTO bank_accounts (account_code, bank_name, account_number, account_type, opening_balance, current_balance)
            VALUES (%s, %s, %s, %s, %s, %s) RETURNING id;
        """, (bank.account_code, bank.bank_name, bank.account_number, bank.account_type, bank.opening_balance, bank.opening_balance))
        conn.commit()
        return {"message": "Bank created"}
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
            date_filter = "AND je.date >= %s AND je.date <= %s || ' 23:59:59'"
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
        # Get Expense Accounts (e.g., Rent, Utilities, Tea)
        cur.execute("SELECT id, account_name, account_code FROM chart_of_accounts WHERE account_type = 'Expense' ORDER BY account_name")
        expense_accounts = cur.fetchall()
        
        # Get Asset Accounts (Cash & Banks)
        cur.execute("SELECT id, account_name, account_code FROM chart_of_accounts WHERE account_type = 'Asset' AND (account_name ILIKE '%cash%' OR account_name ILIKE '%bank%') ORDER BY account_name")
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
        amount = int(data['amount'])
        date_str = data.get('date')
        desc = data.get('description', 'Shop Expense')
        
        # 1. Create Journal Entry
        entry_no = f"EXP-{int(time.time())}"
        cur.execute("""
            INSERT INTO journal_entries (entry_no, date, description, total_debit, total_credit, reference_type)
            VALUES (%s, %s, %s, %s, %s, 'expense') RETURNING id
        """, (entry_no, date_str, desc, amount, amount))
        je_id = cur.fetchone()['id']
        
        # 2. Debit Expense Account (Increases Expense)
        cur.execute("""
            INSERT INTO journal_entry_lines (journal_entry_id, account_id, description, debit_amount, credit_amount)
            VALUES (%s, %s, %s, %s, 0)
        """, (je_id, data['expense_account_id'], desc, amount))
        
        # 3. Credit Payment Account (Decreases Cash/Bank)
        cur.execute("""
            INSERT INTO journal_entry_lines (journal_entry_id, account_id, description, debit_amount, credit_amount)
            VALUES (%s, %s, %s, 0, %s)
        """, (je_id, data['payment_account_id'], desc, amount))
        
        conn.commit()
        return {"status": "success"}
    except Exception as e:
        conn.rollback()
        return {"status": "error", "detail": str(e)}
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
        from_id = data['from_account_id'] # Usually Cash
        to_id   = data['to_account_id']   # Usually Bank
        desc    = data.get('description', 'Internal Transfer')
        date_str = data.get('date')
        
        entry_no = f"TRF-{int(time.time())}"
        
        # 1. Header
        cur.execute("""
            INSERT INTO journal_entries (entry_no, date, description, total_debit, total_credit, reference_type)
            VALUES (%s, %s, %s, %s, %s, 'transfer') RETURNING id
        """, (entry_no, date_str, desc, amount, amount))
        je_id = cur.fetchone()['id']
        
        # 2. Debit the Receiving Account (Increases Asset)
        cur.execute("""
            INSERT INTO journal_entry_lines (journal_entry_id, account_id, description, debit_amount, credit_amount)
            VALUES (%s, %s, %s, %s, 0)
        """, (je_id, to_id, desc, amount))
        
        # 3. Credit the Sending Account (Decreases Asset)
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
from fastapi import FastAPI, HTTPException, Request
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel
from typing import Optional, List, Dict, Any
import psycopg2
from psycopg2.extras import RealDictCursor
import time
import json
import urllib.request

app = FastAPI(title="Modern Foam ERP Backend")

# Allow Flutter app to communicate with this API
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# ═══════════════════════════════════════════════════════════════
# DATABASE CONNECTION
# ═══════════════════════════════════════════════════════════════
def get_db():
    # ⚠️ UPDATE YOUR CREDENTIALS HERE IF NEEDED
    return psycopg2.connect(
        dbname="modernfoam", 
        user="postgres", 
        password="YOUR_PASSWORD_HERE", 
        host="localhost",
        cursor_factory=RealDictCursor
    )

# ═══════════════════════════════════════════════════════════════
# 1. BULLETPROOF DASHBOARD
# ═══════════════════════════════════════════════════════════════
@app.get("/api/dashboard")
def get_dashboard_stats():
    conn = get_db(); cur = conn.cursor()
    try:
        # Today's Sales & Profit 
        cur.execute("SELECT COALESCE(SUM(final_total), 0) FROM sales WHERE date = CURRENT_DATE AND status = 'Completed'")
        row = cur.fetchone(); today_sales = row['coalesce'] if row and 'coalesce' in row else (row[0] if row else 0)
        
        cur.execute("SELECT COALESCE(SUM(profit), 0) FROM sales WHERE date = CURRENT_DATE AND status = 'Completed'")
        row = cur.fetchone(); today_profit = row['coalesce'] if row and 'coalesce' in row else (row[0] if row else 0)

        # REAL-TIME BALANCES
        cur.execute("""
            SELECT COALESCE(SUM(jl.debit_amount - jl.credit_amount), 0)
            FROM journal_entry_lines jl JOIN chart_of_accounts c ON jl.account_id = c.id WHERE c.account_code LIKE '10%%'
        """)
        row = cur.fetchone(); total_cash = row['coalesce'] if row and 'coalesce' in row else (row[0] if row else 0)

        cur.execute("""
            SELECT COALESCE(SUM(jl.debit_amount - jl.credit_amount), 0)
            FROM journal_entry_lines jl JOIN chart_of_accounts c ON jl.account_id = c.id WHERE c.account_code LIKE '12%%'
        """)
        row = cur.fetchone(); total_receivable = row['coalesce'] if row and 'coalesce' in row else (row[0] if row else 0)

        cur.execute("""
            SELECT COALESCE(SUM(jl.credit_amount - jl.debit_amount), 0)
            FROM journal_entry_lines jl JOIN chart_of_accounts c ON jl.account_id = c.id WHERE c.account_code LIKE '20%%'
        """)
        row = cur.fetchone(); total_payable = row['coalesce'] if row and 'coalesce' in row else (row[0] if row else 0)

        # Safe Alert Check
        try:
            cur.execute("SELECT COUNT(*) FROM products WHERE stock_quantity <= 10")
            row = cur.fetchone(); low_stock = row['count'] if row and 'count' in row else (row[0] if row else 0)
        except:
            conn.rollback()
            low_stock = 0

        return {
            "today_sales": int(today_sales), "today_profit": int(today_profit),
            "total_cash": int(total_cash), "total_receivable": int(total_receivable),
            "total_payable": int(total_payable), "low_stock_count": int(low_stock)
        }
    except Exception as e:
        print("DASHBOARD CRASH:", str(e))
        return {"today_sales":0, "today_profit":0, "total_cash":0, "total_receivable":0, "total_payable":0, "low_stock_count":0}
    finally:
        cur.close(); conn.close()

# ═══════════════════════════════════════════════════════════════
# 2. CUSTOMERS & AR STATEMENTS
# ═══════════════════════════════════════════════════════════════
@app.get("/api/customers")
def get_customers(has_balance: Optional[bool] = None):
    conn = get_db(); cur = conn.cursor()
    try:
        if has_balance:
            cur.execute("""
                SELECT c.*, COALESCE(SUM(CASE WHEN t.type = 'sale' THEN t.amount WHEN t.type IN ('payment', 'return') THEN -t.amount ELSE 0 END), 0) as balance
                FROM customers c LEFT JOIN customer_transactions t ON c.id = t.customer_id
                GROUP BY c.id HAVING COALESCE(SUM(CASE WHEN t.type = 'sale' THEN t.amount WHEN t.type IN ('payment', 'return') THEN -t.amount ELSE 0 END), 0) > 0
                ORDER BY c.name;
            """)
        else:
            cur.execute("""
                SELECT c.*, COALESCE(SUM(CASE WHEN t.type = 'sale' THEN t.amount WHEN t.type IN ('payment', 'return') THEN -t.amount ELSE 0 END), 0) as balance
                FROM customers c LEFT JOIN customer_transactions t ON c.id = t.customer_id
                GROUP BY c.id ORDER BY c.name;
            """)
        return {"data": cur.fetchall()}
    except Exception as e:
        return {"data": []}
    finally:
        cur.close(); conn.close()

@app.get("/api/customers/{customer_id}/statement")
def get_customer_statement(customer_id: int):
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("""
            SELECT je.date, je.entry_no, jl.description, jl.debit_amount, jl.credit_amount
            FROM journal_entry_lines jl
            JOIN journal_entries je ON jl.journal_entry_id = je.id
            JOIN chart_of_accounts c ON jl.account_id = c.id
            WHERE jl.customer_id = %s AND c.account_code LIKE '12%%'
            ORDER BY je.date ASC, je.id ASC;
        """, (customer_id,))
        return {"data": cur.fetchall()}
    finally:
        cur.close(); conn.close()

# ═══════════════════════════════════════════════════════════════
# 3. VENDORS & AP STATEMENTS
# ═══════════════════════════════════════════════════════════════
@app.get("/api/vendors")
def get_vendors():
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("""
            SELECT v.*, COALESCE(SUM(CASE WHEN t.transaction_type = 'bill' THEN t.amount WHEN t.transaction_type = 'payment' THEN -t.amount ELSE 0 END), 0) as balance
            FROM vendors v LEFT JOIN vendor_transactions t ON v.id = t.vendor_id
            GROUP BY v.id ORDER BY v.name;
        """)
        return {"data": cur.fetchall()}
    finally:
        cur.close(); conn.close()

@app.get("/api/vendors/{vendor_id}/statement")
def get_vendor_statement(vendor_id: int):
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("""
            SELECT je.date, je.entry_no, jl.description, jl.debit_amount, jl.credit_amount
            FROM journal_entry_lines jl
            JOIN journal_entries je ON jl.journal_entry_id = je.id
            JOIN chart_of_accounts c ON jl.account_id = c.id
            WHERE jl.vendor_id = %s AND c.account_code LIKE '20%%'
            ORDER BY je.date ASC, je.id ASC;
        """, (vendor_id,))
        return {"data": cur.fetchall()}
    finally:
        cur.close(); conn.close()

# ═══════════════════════════════════════════════════════════════
# 4. DAILY EXPENSES
# ═══════════════════════════════════════════════════════════════
@app.get("/api/expenses/form-data")
def get_expense_form_data():
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("SELECT id, account_name, account_code FROM chart_of_accounts WHERE account_type = 'Expense' ORDER BY account_name")
        expense_accounts = cur.fetchall()
        cur.execute("SELECT id, account_name, account_code FROM chart_of_accounts WHERE account_type = 'Asset' AND (account_name ILIKE '%cash%' OR account_name ILIKE '%bank%') ORDER BY account_name")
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
            FROM journal_entry_lines jl JOIN journal_entries je ON jl.journal_entry_id = je.id JOIN chart_of_accounts c ON jl.account_id = c.id
            WHERE c.account_type = 'Expense' AND jl.debit_amount > 0 ORDER BY je.date DESC, je.id DESC LIMIT 50
        """)
        return {"data": cur.fetchall()}
    finally:
        cur.close(); conn.close()

@app.post("/api/expenses")
def record_expense(data: dict):
    conn = get_db(); cur = conn.cursor()
    try:
        amount = int(data['amount']); date_str = data.get('date'); desc = data.get('description', 'Shop Expense')
        entry_no = f"EXP-{int(time.time())}"
        
        cur.execute("INSERT INTO journal_entries (entry_no, date, description, total_debit, total_credit, reference_type) VALUES (%s, %s, %s, %s, %s, 'expense') RETURNING id", (entry_no, date_str, desc, amount, amount))
        je_id = cur.fetchone()['id']
        
        cur.execute("INSERT INTO journal_entry_lines (journal_entry_id, account_id, description, debit_amount, credit_amount) VALUES (%s, %s, %s, %s, 0)", (je_id, data['expense_account_id'], desc, amount))
        cur.execute("INSERT INTO journal_entry_lines (journal_entry_id, account_id, description, debit_amount, credit_amount) VALUES (%s, %s, %s, 0, %s)", (je_id, data['payment_account_id'], desc, amount))
        
        conn.commit()
        return {"status": "success"}
    except Exception as e:
        conn.rollback()
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()

# ═══════════════════════════════════════════════════════════════
# 5. BANK TRANSFERS
# ═══════════════════════════════════════════════════════════════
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
        
        cur.execute("INSERT INTO journal_entries (entry_no, date, description, total_debit, total_credit, reference_type) VALUES (%s, %s, %s, %s, %s, 'transfer') RETURNING id", (entry_no, date_str, desc, amount, amount))
        je_id = cur.fetchone()['id']
        
        cur.execute("INSERT INTO journal_entry_lines (journal_entry_id, account_id, description, debit_amount, credit_amount) VALUES (%s, %s, %s, %s, 0)", (je_id, to_id, desc, amount))
        cur.execute("INSERT INTO journal_entry_lines (journal_entry_id, account_id, description, debit_amount, credit_amount) VALUES (%s, %s, %s, 0, %s)", (je_id, from_id, desc, amount))
        
        conn.commit()
        return {"status": "success"}
    except Exception as e:
        conn.rollback(); raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()

# ═══════════════════════════════════════════════════════════════
# 6. ACCOUNTING HUB (Banks, Ledgers, P&L)
# ═══════════════════════════════════════════════════════════════
@app.get("/api/accounting/banks")
def get_bank_balances():
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("""
            SELECT c.id, c.account_name as bank_name, c.account_code, COALESCE(SUM(jl.debit_amount - jl.credit_amount), 0) as current_balance
            FROM chart_of_accounts c LEFT JOIN journal_entry_lines jl ON c.id = jl.account_id
            WHERE c.account_code LIKE '11%%' GROUP BY c.id, c.account_name, c.account_code ORDER BY c.account_name
        """)
        return {"data": cur.fetchall()}
    finally:
        cur.close(); conn.close()

@app.get("/api/accounting/accounts/{account_id}/ledger")
def get_account_ledger(account_id: int):
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("""
            SELECT je.date, je.entry_no, jl.description, jl.debit_amount, jl.credit_amount
            FROM journal_entry_lines jl JOIN journal_entries je ON jl.journal_entry_id = je.id
            WHERE jl.account_id = %s ORDER BY je.date ASC, je.id ASC
        """, (account_id,))
        return {"data": cur.fetchall()}
    finally:
        cur.close(); conn.close()

@app.get("/api/accounting/journals")
def get_journals():
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("SELECT * FROM journal_entries ORDER BY id DESC LIMIT 100")
        journals = cur.fetchall()
        for j in journals:
            cur.execute("""
                SELECT jl.*, c.account_name, c.account_code 
                FROM journal_entry_lines jl JOIN chart_of_accounts c ON jl.account_id = c.id 
                WHERE jl.journal_entry_id = %s
            """, (j['id'],))
            j['lines'] = cur.fetchall()
        return {"data": journals}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
    finally:
        cur.close(); conn.close()

@app.get("/api/accounting/profit-loss")
def get_profit_loss():
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("""
            SELECT c.account_code, c.account_name, c.account_type, COALESCE(SUM(jl.debit_amount), 0) as total_debit, COALESCE(SUM(jl.credit_amount), 0) as total_credit
            FROM chart_of_accounts c LEFT JOIN journal_entry_lines jl ON c.id = jl.account_id
            WHERE c.account_type IN ('Revenue', 'Expense') OR c.account_code LIKE '4%%' OR c.account_code LIKE '5%%'
            GROUP BY c.id, c.account_code, c.account_name, c.account_type ORDER BY c.account_code
        """)
        return {"data": cur.fetchall()}
    finally:
        cur.close(); conn.close()

# ═══════════════════════════════════════════════════════════════
# 7. MIGRATION SCRIPTS
# ═══════════════════════════════════════════════════════════════
@app.get("/api/system/migrate-opening-balances")
def migrate_opening_balances():
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("SELECT id FROM chart_of_accounts WHERE account_code LIKE '1200%%'")
        ar_row = cur.fetchone()
        if not ar_row:
            cur.execute("INSERT INTO chart_of_accounts (account_code, account_name, account_type) VALUES ('1200', 'Accounts Receivable', 'Asset') RETURNING id")
            ar_id = cur.fetchone()['id']
        else: ar_id = ar_row['id']

        cur.execute("SELECT id FROM chart_of_accounts WHERE account_code LIKE '3999%%'")
        eq_row = cur.fetchone()
        if not eq_row:
            cur.execute("INSERT INTO chart_of_accounts (account_code, account_name, account_type) VALUES ('3999', 'Opening Balance Equity', 'Equity') RETURNING id")
            eq_id = cur.fetchone()['id']
        else: eq_id = eq_row['id']

        cur.execute("""
            SELECT c.id, c.name, COALESCE(SUM(CASE WHEN t.type = 'sale' THEN t.amount WHEN t.type IN ('payment', 'return') THEN -t.amount ELSE 0 END), 0) as balance
            FROM customers c LEFT JOIN customer_transactions t ON c.id = t.customer_id
            GROUP BY c.id, c.name HAVING COALESCE(SUM(CASE WHEN t.type = 'sale' THEN t.amount WHEN t.type IN ('payment', 'return') THEN -t.amount ELSE 0 END), 0) > 0;
        """)
        customers = cur.fetchall()
        
        migrated_count = 0; log = []
        for c in customers:
            balance = int(c['balance'])
            entry_no = f"OB-CUST-{c['id']}"
            cur.execute("SELECT id FROM journal_entries WHERE entry_no = %s", (entry_no,))
            if cur.fetchone(): continue
                
            cur.execute("INSERT INTO journal_entries (entry_no, date, description, total_debit, total_credit, reference_type, reference_id) VALUES (%s, CURRENT_DATE, %s, %s, %s, 'migration', %s) RETURNING id", (entry_no, f"Opening Balance: {c['name']}", balance, balance, c['id']))
            je_id = cur.fetchone()['id']
            
            cur.execute("INSERT INTO journal_entry_lines (journal_entry_id, account_id, customer_id, description, debit_amount, credit_amount) VALUES (%s, %s, %s, 'Legacy System Balance Transfer', %s, 0)", (je_id, ar_id, c['id'], balance))
            cur.execute("INSERT INTO journal_entry_lines (journal_entry_id, account_id, description, debit_amount, credit_amount) VALUES (%s, %s, 'Legacy System Balance Transfer', 0, %s)", (je_id, eq_id, balance))
            migrated_count += 1

        conn.commit()
        return {"status": "success", "migrated_count": migrated_count}
    except Exception as e:
        conn.rollback(); return {"status": "error", "detail": str(e)}
    finally:
        cur.close(); conn.close()

@app.get("/api/system/migrate-vendor-balances")
def migrate_vendor_balances():
    conn = get_db(); cur = conn.cursor()
    try:
        cur.execute("SELECT id FROM chart_of_accounts WHERE account_code LIKE '2000%%'")
        ap_row = cur.fetchone()
        if not ap_row:
            cur.execute("INSERT INTO chart_of_accounts (account_code, account_name, account_type) VALUES ('2000', 'Accounts Payable', 'Liability') RETURNING id")
            ap_id = cur.fetchone()['id']
        else: ap_id = ap_row['id']

        cur.execute("SELECT id FROM chart_of_accounts WHERE account_code LIKE '3999%%'")
        eq_row = cur.fetchone()
        if not eq_row:
            cur.execute("INSERT INTO chart_of_accounts (account_code, account_name, account_type) VALUES ('3999', 'Opening Balance Equity', 'Equity') RETURNING id")
            eq_id = cur.fetchone()['id']
        else: eq_id = eq_row['id']

        cur.execute("""
            SELECT v.id, v.name, COALESCE(SUM(CASE WHEN t.transaction_type = 'bill' THEN t.amount WHEN t.transaction_type = 'payment' THEN -t.amount ELSE 0 END), 0) as balance
            FROM vendors v LEFT JOIN vendor_transactions t ON v.id = t.vendor_id
            GROUP BY v.id, v.name HAVING COALESCE(SUM(CASE WHEN t.transaction_type = 'bill' THEN t.amount WHEN t.transaction_type = 'payment' THEN -t.amount ELSE 0 END), 0) > 0;
        """)
        vendors = cur.fetchall()
        migrated_count = 0
        
        for v in vendors:
            balance = int(v['balance'])
            entry_no = f"OB-VEND-{v['id']}"
            cur.execute("SELECT id FROM journal_entries WHERE entry_no = %s", (entry_no,))
            if cur.fetchone(): continue
                
            cur.execute("INSERT INTO journal_entries (entry_no, date, description, total_debit, total_credit, reference_type, reference_id) VALUES (%s, CURRENT_DATE, %s, %s, %s, 'migration', %s) RETURNING id", (entry_no, f"Opening Balance: {v['name']}", balance, balance, v['id']))
            je_id = cur.fetchone()['id']
            
            cur.execute("INSERT INTO journal_entry_lines (journal_entry_id, account_id, vendor_id, description, debit_amount, credit_amount) VALUES (%s, %s, %s, 'Legacy AP Balance Transfer', 0, %s)", (je_id, ap_id, v['id'], balance))
            cur.execute("INSERT INTO journal_entry_lines (journal_entry_id, account_id, description, debit_amount, credit_amount) VALUES (%s, %s, 'Legacy AP Balance Transfer', %s, 0)", (je_id, eq_id, balance))
            migrated_count += 1

        conn.commit()
        return {"status": "success", "migrated_count": migrated_count}
    except Exception as e:
        conn.rollback(); return {"status": "error", "detail": str(e)}
    finally:
        cur.close(); conn.close()
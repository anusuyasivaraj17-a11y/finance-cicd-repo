import os
from decimal import Decimal, InvalidOperation

import psycopg
from flask import Flask, redirect, render_template_string, request

app = Flask(__name__)
BUDGET = Decimal(os.getenv("MONTHLY_BUDGET", "50000"))
PAGE = """<!doctype html><title>Budget Tracker</title><h1>Budget Tracker</h1>
<p>Spent this month: ₹{{spent}} of ₹{{budget}}</p>
<form method=post action=/expenses><input name=item placeholder=Item required>
<input name=amount type=number step=0.01 min=0.01 required><button>Add</button></form>
<ul>{% for i,a in rows %}<li>{{i}}: ₹{{a}}</li>{% endfor %}</ul>"""

def parse_expense(item, amount):
    item = (item or "").strip()
    try:
        value = Decimal(amount)
    except (InvalidOperation, TypeError):
        raise ValueError("invalid amount")
    if not item or len(item) > 100 or not value.is_finite() or not 0 < value < 10**8:
        raise ValueError("invalid expense")
    return item, value

def db():
    c = psycopg.connect(host=os.environ["DB_HOST"], dbname="budget", user="budget",
                        password=os.environ["DB_PASSWORD"], connect_timeout=3)
    c.execute("CREATE TABLE IF NOT EXISTS expenses(id serial PRIMARY KEY, item text,"
              " amount numeric(10,2), created timestamptz DEFAULT now())")
    return c

@app.get("/")
def index():
    with db() as c:
        rows = c.execute("SELECT item,amount FROM expenses ORDER BY id DESC LIMIT 20").fetchall()
        spent = c.execute("SELECT coalesce(sum(amount),0) FROM expenses "
                          "WHERE created >= date_trunc('month', now())").fetchone()[0]
    return render_template_string(PAGE, rows=rows, spent=spent, budget=BUDGET)

@app.post("/expenses")
def add():
    try:
        values = parse_expense(request.form.get("item"), request.form.get("amount"))
    except ValueError as e:
        return str(e), 400
    with db() as c:
        c.execute("INSERT INTO expenses(item,amount) VALUES (%s,%s)", values)
    return redirect("/")

@app.get("/health")
def health():
    try:
        with db() as c:
            c.execute("SELECT 1")
        return {"status": "ok"}
    except Exception:
        app.logger.exception("health check failed")
        return {"status": "error"}, 503

#!/data/data/com.termux/files/usr/bin/bash
set -e

echo ">> Proje klasörleri"
mkdir -p bots templates

echo ">> requirements.txt"
cat > requirements.txt <<'R'
flask
selenium
pandas
openpyxl
beautifulsoup4
lxml
R

echo ">> Dockerfile"
cat > Dockerfile <<'D'
FROM python:3.11-slim
RUN apt-get update && apt-get install -y --no-install-recommends \
    chromium chromium-driver fonts-liberation fonts-dejavu tzdata \
    && rm -rf /var/lib/apt/lists/*
ENV PYTHONUNBUFFERED=1 \
    CHROME_BIN=/usr/bin/chromium \
    CHROMEDRIVER_PATH=/usr/bin/chromedriver \
    TZ=Europe/Istanbul
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt gunicorn
COPY . .
CMD ["gunicorn","-b","0.0.0.0:8000","app:app","--timeout","300"]
D

echo ">> render.yaml"
cat > render.yaml <<'Y'
services:
  - type: web
    name: scraper-api
    env: docker
    plan: free
    autoDeploy: true
    healthCheckPath: /health
Y

echo ">> app.py"
cat > app.py <<'A'
from flask import Flask, request, send_file, jsonify
from datetime import datetime
import os
from bots.amazon_bot import run_amazon
from bots.trendyol_bot import run_trendyol

app = Flask(__name__)

@app.get("/health")
def health():
    return {"ok": True, "ts": datetime.utcnow().isoformat()}

@app.post("/run")
def run():
    payload = request.get_json(force=True, silent=True) or {}
    site  = (payload.get("site") or "").lower()
    query = (payload.get("query") or "").strip()
    pages = int(payload.get("pages") or 2)
    if site not in {"amazon","trendyol"} or not query:
        return jsonify({"error":"use JSON: {site:'amazon|trendyol', query:'sirt cantasi', pages:2}"}), 400
    try:
        path = run_amazon(query, pages) if site=="amazon" else run_trendyol(query, pages)
        if not path or not os.path.exists(path): return jsonify({"error":"no file produced"}), 500
        return send_file(path, as_attachment=True)
    except Exception as e:
        return jsonify({"error": str(e)}), 500

if __name__ == "__main__":
    app.run(host="0.0.0.0", port=8000, debug=True)
A

echo ">> bots/amazon_bot.py"
cat > bots/amazon_bot.py <<'B'
# Kısaltılmış, headless çalışan Amazon sarmalayıcı (liste+detay fiyat)
import re, time, random, os
from urllib.parse import quote_plus
from datetime import datetime
import pandas as pd
from selenium import webdriver
from selenium.webdriver.chrome.service import Service
from selenium.webdriver.common.by import By
from selenium.webdriver.chrome.options import Options
from selenium.webdriver.support.ui import WebDriverWait
from selenium.webdriver.support import expected_conditions as EC
from selenium.common.exceptions import TimeoutException, StaleElementReferenceException

def num(txt):
    if not txt: return None
    t=re.sub(r"[^\d,.\s$]","",txt.strip()).replace(",","")
    try: return float(re.sub(r"[^\d.]", "", t))
    except: return None

def make_driver():
    opt=Options()
    opt.add_argument("--headless=new"); opt.add_argument("--no-sandbox")
    opt.add_argument("--disable-dev-shm-usage"); opt.add_argument("--disable-gpu")
    opt.add_argument("--start-maximized"); opt.add_argument("--disable-blink-features=AutomationControlled")
    opt.add_argument("user-agent=Mozilla/5.0 (Windows NT 10.0; Win64; x64)")
    opt.add_argument("accept-language=en-US,en;q=0.9")
    return webdriver.Chrome(service=Service(os.getenv("CHROMEDRIVER_PATH","")), options=opt)

def only_real(items):
    out=[]
    for it in items:
        try:
            if (it.get_attribute("data-asin") or "").strip(): out.append(it)
        except: pass
    return out

def extract_price(card):
    for css in ["span.a-price span.a-offscreen","span.a-price-whole","span[data-a-color='price'] span"]:
        try:
            v=num(card.find_element(By.CSS_SELECTOR, css).text); 
            if v: return v
        except: pass
    m=re.search(r"\$[\s]*([0-9][0-9,]*\.?[0-9]*)", card.get_attribute("innerHTML") or "")
    return num(m.group(0)) if m else None

def rating(card):
    try:
        t=(card.find_element(By.CSS_SELECTOR,"span.a-icon-alt").get_attribute("aria-label") or "").strip()
        m=re.search(r"([0-9](?:\.[0-9])?)\s*out of 5", t, re.I)
        return float(m.group(1)) if m else None
    except: return None

def reviews(card):
    try:
        from re import sub
        t=card.find_element(By.CSS_SELECTOR,"span.a-size-base.s-underline-text").text
        d=sub(r"[^\d]","",t); return int(d) if d else None
    except: return None

def scrape_page(driver, wait, domain, p):
    rows=[]
    try:
        items=wait.until(EC.presence_of_all_elements_located((By.XPATH,"//div[@data-component-type='s-search-result']")))
    except TimeoutException: return rows
    items=only_real(items)
    for idx,c in enumerate(items,1):
        try:
            a=c.find_element(By.CSS_SELECTOR,"h2 a")
            title=a.text.strip(); link=a.get_attribute("href")
        except: 
            asin=(c.get_attribute("data-asin") or "").strip()
            title=c.text.split("\n")[0] if c.text else None
            link=f"https://{domain}/dp/{asin}" if asin else None
        if not (title and link): continue
        price=extract_price(c); rate=rating(c); rev=reviews(c)
        rows.append({"urun_adi":title,"fiyat":price,"puan":rate,"yorum_sayisi":rev,"link":link,"sayfa":p,"kart":idx})
    return rows

def scrape_amazon(query, pages=2, domain="www.amazon.com"):
    base=f"https://{domain}/s?k={quote_plus(query)}"
    d=make_driver(); w=WebDriverWait(d,20); rows=[]
    try:
        d.get(base); rows+=scrape_page(d,w,domain,1)
        cur=1
        while cur<pages:
            try:
                nxt=w.until(EC.element_to_be_clickable((By.XPATH,"//a[contains(@class,'s-pagination-next') and not(contains(@class,'disabled'))]")))
                d.execute_script("arguments[0].scrollIntoView({block:'center'});",nxt); time.sleep(0.3); nxt.click(); time.sleep(0.8)
                cur+=1; rows+=scrape_page(d,w,domain,cur)
            except TimeoutException: break
    finally:
        d.quit()
    return rows

def save_xlsx(rows, q):
    ts=datetime.now().strftime("%Y%m%d_%H%M"); fn=f"amazon_{q.replace(' ','_')}_{ts}.xlsx"
    df=pd.DataFrame(rows); 
    if df.empty: df=pd.DataFrame(columns=["urun_adi","fiyat","puan","yorum_sayisi","link","sayfa","kart"])
    df.to_excel(fn,index=False); return fn

def run_amazon(query, pages=2):
    return save_xlsx(scrape_amazon(query, pages), query)
B

echo ">> bots/trendyol_bot.py"
cat > bots/trendyol_bot.py <<'T'
# Kısaltılmış Trendyol sarmalayıcı (liste + basit fallback)
import re, time, random, os
from urllib.parse import quote_plus
from datetime import datetime
import pandas as pd
from selenium import webdriver
from selenium.webdriver.chrome.service import Service
from selenium.webdriver.common.by import By
from selenium.webdriver.chrome.options import Options
from selenium.webdriver.support.ui import WebDriverWait
from selenium.webdriver.support import expected_conditions as EC
from selenium.common.exceptions import TimeoutException, StaleElementReferenceException

def to_float(s):
    if not s: return None
    s=s.strip().replace(".","").replace(",",".")
    m=re.search(r"(\d+(\.\d+)?)", s)
    try: return float(m.group(1)) if m else None
    except: return None

def make_driver():
    o=Options()
    o.add_argument("--headless=new"); o.add_argument("--no-sandbox")
    o.add_argument("--disable-dev-shm-usage"); o.add_argument("--disable-gpu")
    o.add_argument("--start-maximized"); o.add_argument("--disable-blink-features=AutomationControlled")
    o.add_argument("user-agent=Mozilla/5.0 (Windows NT 10.0; Win64; x64)")
    o.add_argument("accept-language=tr-TR,tr;q=0.9,en-US;q=0.8,en;q=0.7")
    return webdriver.Chrome(service=Service(os.getenv("CHROMEDRIVER_PATH","")), options=o)

def is_card(e):
    try:
        cls=(e.get_attribute("class") or "")
        if "p-card-wrppr" in cls: return True
        e.find_element(By.CSS_SELECTOR,"a[href*='-p-']"); return True
    except: return False

def title_of(e):
    for s in [".prdct-desc-cntnr .prdct-desc-cntnr-ttl",".prdct-desc-cntnr .prdct-desc-cntnr-name","div.prdct-desc-cntnr"]:
        try:
            t=e.find_element(By.CSS_SELECTOR,s).text.strip()
            if t: return t
        except: pass
    return None

def link_of(e):
    try:
        return e.find_element(By.CSS_SELECTOR,"a[href*='-p-']").get_attribute("href")
    except: 
        try: return e.find_element(By.CSS_SELECTOR,"a").get_attribute("href")
        except: return None

def price_of(e):
    for s in [".prc-box-dscntd",".prc-box-sllng","[class*='prc-box'] span","[class*='price']"]:
        try:
            v=to_float(e.find_element(By.CSS_SELECTOR,s).text)
            if v: return v
        except: pass
    m=re.search(r"(\d{1,3}(?:\.\d{3})*(?:,\d{2})?)\s*TL",(e.get_attribute("innerHTML") or ""),re.I)
    return to_float(m.group(1)) if m else None

def rating_of(e):
    for s in [".ratings","[class*='rating']","[class*='ratings']"]:
        try:
            txt=e.find_element(By.CSS_SELECTOR,s).text
            m=re.search(r"(\d+(?:[.,]\d+)?)",txt)
            if m: return float(m.group(1).replace(",","."))
        except: pass
    return None

def reviews_of(e):
    try:
        txt=e.find_element(By.CSS_SELECTOR,".ratings").text
        m=re.search(r"\((\d[\d\.]*)\)",txt)
        if m: return int(m.group(1).replace(".",""))
    except: pass
    return None

def scrape_trendyol(query, pages=2, domain="www.trendyol.com"):
    base=f"https://{domain}/sr?q={quote_plus(query)}"
    d=make_driver(); w=WebDriverWait(d,20); rows=[]
    try:
        for p in range(1,pages+1):
            url=base if p==1 else f"{base}&pi={p}"; d.get(url); time.sleep(1.2)
            try:
                items=w.until(EC.presence_of_all_elements_located((By.CSS_SELECTOR,"div.p-card-wrppr, div[data-testid='product-card']")))
            except TimeoutException: continue
            items=[it for it in items if is_card(it)]
            for idx,c in enumerate(items,1):
                t=title_of(c); l=link_of(c)
                if not (t and l): continue
                rows.append({"urun_adi":t,"fiyat":price_of(c),"puan":rating_of(c),
                             "yorum_sayisi":reviews_of(c),"link":l,"sayfa":p,"kart":idx})
    finally:
        d.quit()
    return rows

def save_xlsx(rows, q):
    ts=datetime.now().strftime("%Y%m%d_%H%M"); fn=f"trendyol_{q.replace(' ','_')}_{ts}.xlsx"
    import pandas as pd
    df=pd.DataFrame(rows)
    if df.empty: df=pd.DataFrame(columns=["urun_adi","fiyat","puan","yorum_sayisi","link","sayfa","kart"])
    df.to_excel(fn,index=False); return fn

def run_trendyol(query, pages=2):
    return save_xlsx(scrape_trendyol(query, pages), query)
T

echo ">> DONE"

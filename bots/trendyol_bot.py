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

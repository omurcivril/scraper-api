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

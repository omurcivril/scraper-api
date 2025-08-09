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

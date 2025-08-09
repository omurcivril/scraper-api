@app.route("/run", methods=["GET", "POST"])
def run():
    if request.method == "GET":
        # URL parametreleriyle kullanım:
        # /run?site=trendyol&query=sirt%20cantasi&pages=2
        site  = (request.args.get("site") or "").lower()
        query = (request.args.get("query") or "").strip()
        pages = int(request.args.get("pages") or 2)
    else:
        # JSON gövdeli POST
        payload = request.get_json(force=True, silent=True) or {}
        site  = (payload.get("site") or "").lower()
        query = (payload.get("query") or "").strip()
        pages = int(payload.get("pages") or 2)

    if site not in {"amazon", "trendyol"} or not query:
        return jsonify({"error":"use site=amazon|trendyol, query=..., pages=2"}), 400

    try:
        if site == "amazon":
            path = run_amazon(query=query, pages=pages)
        else:
            path = run_trendyol(query=query, pages=pages)

        if not path or not os.path.exists(path):
            return jsonify({"error":"no file produced"}), 500

        return send_file(path, as_attachment=True)
    except Exception as e:
        return jsonify({"error": str(e)}), 500

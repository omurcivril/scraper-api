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

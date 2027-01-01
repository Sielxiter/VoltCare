FROM python:3.12-slim
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY *.py ./
ENV PYTHONUNBUFFERED=1
# Settings (MQTT_HOST, SF_CLIENT_ID, SF_CLIENT_SECRET...) come from the environment.
CMD ["python", "app.py"]

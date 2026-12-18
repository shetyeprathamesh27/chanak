FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

WORKDIR /app

RUN apt-get update \
    && apt-get install -y --no-install-recommends ffmpeg \
    && rm -rf /var/lib/apt/lists/*

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY . .

# Which API this image runs. Set at build time:
#   toy-api:   --build-arg APP_MODULE=app:app  --build-arg APP_PORT=8000  (default)
#   voice-api: --build-arg APP_MODULE=main:app --build-arg APP_PORT=8081
# Declared after COPY so both images share all the earlier cached layers.
ARG APP_MODULE=app:app
ARG APP_PORT=8000
ENV APP_MODULE=${APP_MODULE} \
    APP_PORT=${APP_PORT} \
    FFMPEG_PATH=/usr/bin/ffmpeg

EXPOSE ${APP_PORT}

CMD ["sh", "-c", "exec uvicorn \"$APP_MODULE\" --host 0.0.0.0 --port \"$APP_PORT\""]
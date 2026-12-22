FROM python:3.12-slim AS build
COPY requirements.txt .
RUN pip wheel --no-cache-dir -w /wheels -r requirements.txt

FROM python:3.12-slim
RUN useradd -r appuser
COPY --from=build /wheels /wheels
RUN pip install --no-cache-dir /wheels/* && rm -rf /wheels
WORKDIR /srv
COPY app ./app
USER appuser
EXPOSE 8000
CMD ["gunicorn","-b","0.0.0.0:8000","-w","2","--access-logfile","-","app.main:app"]

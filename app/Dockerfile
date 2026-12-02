FROM python:3.12-slim
WORKDIR /srv
RUN python -c "import urllib.request; urllib.request.urlretrieve('https://truststore.pki.rds.amazonaws.com/global/global-bundle.pem','/etc/ssl/rds-bundle.pem')"
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt && useradd --uid 10001 --no-create-home app
COPY server.py .
USER 10001
EXPOSE 8080
ENTRYPOINT ["python", "-u", "/srv/server.py"]

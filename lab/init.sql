CREATE ROLE platform_probe LOGIN PASSWORD 'local-probe-only';
GRANT CONNECT ON DATABASE platform TO platform_probe;

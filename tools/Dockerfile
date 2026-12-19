# Runtime image for the ops tools (heartbeat writer, SLO report, hostdiag inside a target's namespaces).
FROM python:3.12-slim
RUN pip install --no-cache-dir "psycopg[binary]==3.3.10" "pyyaml==6.0.5"
COPY *.py /tools/
WORKDIR /tools

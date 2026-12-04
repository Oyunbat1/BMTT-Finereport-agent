# Дотоод серверт: docker build -f webapp/Dockerfile -t fr-agent . && docker run -p 8000:8000 \
#   -e FR_USERS -e ANTHROPIC_API_KEY -v fr-data:/app/webapp/data fr-agent
# schema/*.csv, webapp/samples/*.cpt (scripts/strip_sample.py-гаар өгөгдлийг хассан) image-д орно.
FROM python:3.12-slim
WORKDIR /app
COPY webapp/requirements.txt webapp/requirements.txt
RUN pip install --no-cache-dir -r webapp/requirements.txt
COPY CLAUDE.md ./
COPY scripts/ scripts/
COPY schema/ schema/
COPY webapp/samples/ webapp/samples/
COPY webapp/*.py webapp/
COPY webapp/examples/ webapp/examples/
COPY webapp/static/ webapp/static/
EXPOSE 8000
CMD ["uvicorn", "app:app", "--app-dir", "webapp", "--host", "0.0.0.0", "--port", "8000"]

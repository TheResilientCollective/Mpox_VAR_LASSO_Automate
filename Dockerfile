FROM python:3.12-slim
WORKDIR /audit
COPY institutional_discovery.py .
CMD ["python", "-u", "institutional_discovery.py"]

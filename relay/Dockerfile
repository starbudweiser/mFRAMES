FROM python:3.12-alpine
COPY mreview-relay.py /app/mreview-relay.py
EXPOSE 7766
USER nobody
CMD ["python3", "/app/mreview-relay.py", "--host", "0.0.0.0", "--port", "7766"]

#this is the debian version which we have choosed just for testing
FROM debian:bookworm-20261123-slim
LABEL org.opencontainers.image.description="Draft CI pipeline verification purpose, not for production."
#this update is for placeholde image only , not valid for cms image
#RUN apt-get update && apt-get upgrade -y && rm -rf /var/lib/apt/lists/*
COPY placeholder.txt /test/
CMD ["sleep", "infinity"]


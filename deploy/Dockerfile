FROM golang:1.27-alpine

RUN apk add --no-cache curl

ARG BINARY
ENV HOME=/tmp GOPATH=/tmp/go GOCACHE=/tmp/go-cache
WORKDIR /app
COPY --chmod=0555 ${BINARY} /app/payment
USER 65532:65532
ENTRYPOINT ["/app/payment"]

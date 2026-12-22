package main

import (
	"context"
	"os"
	"os/signal"
	"services/config"
	"services/logger"
	"services/messaging"
	"services/natsclient"
	"services/service"
	"syscall"

	"github.com/rs/zerolog/log"
)

const (
	ServiceName  = "payment-worker"
	CoreSubject  = "default.payment.request"
	StreamName   = "DEFAULT_STREAM"
	ConsumerName = "default-consumer"
)

func main() {
	logger.Init()
	if err := run(); err != nil {
		log.Fatal().Err(err).Msg("Payment worker failed")
	}
}

func run() error {
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	cfg, err := config.Load()
	if err != nil {
		return err
	}
	client, err := natsclient.NewNATSClient(&cfg.NATS, ServiceName)
	if err != nil {
		return err
	}
	defer func() {
		drainCtx, cancel := context.WithTimeout(context.Background(), cfg.NATS.DrainTimeout)
		defer cancel()
		messaging.GracefulShutdown(drainCtx, client)
	}()

	return messaging.RunWorker(ctx, client, cfg, CoreSubject, StreamName, ConsumerName, service.ProcessPayment)
}

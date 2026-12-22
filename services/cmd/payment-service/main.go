package main

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"os"
	"os/signal"
	"services/api"
	"services/config"
	"services/logger"
	"services/messaging"
	"services/natsclient"
	"services/service"
	"syscall"
	"time"

	"github.com/gin-gonic/gin"
	"github.com/rs/zerolog/log"
)

const (
	ServiceName     = "payment-service"
	APIPrefix       = "/api/v1"
	ShutdownTimeout = 5 * time.Second
	CoreSubject     = "default.payment.request"
	EventSubject    = "default.events"
	StreamName      = "DEFAULT_STREAM"
)

func main() {
	logger.Init()
	if err := run(); err != nil {
		log.Fatal().Err(err).Msg("Payment service failed")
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

	publisher := messaging.NewPublisher(client, CoreSubject, EventSubject, StreamName, cfg.OperationTimeout)
	handler := api.NewPaymentHandler(service.NewService(publisher))
	router := gin.New()
	router.Use(gin.Recovery())
	handler.RegisterRoutes(router.Group(APIPrefix))

	server := &http.Server{
		Addr:              cfg.PaymentServicePort,
		Handler:           router,
		ReadHeaderTimeout: 5 * time.Second,
	}
	serverErr := make(chan error, 1)
	go func() {
		log.Info().Str("service", ServiceName).Str("addr", server.Addr).Msg("Payment service listening")
		serverErr <- server.ListenAndServe()
	}()

	select {
	case err := <-serverErr:
		if !errors.Is(err, http.ErrServerClosed) {
			return fmt.Errorf("HTTP server: %w", err)
		}
	case <-ctx.Done():
		shutdownCtx, cancel := context.WithTimeout(context.Background(), ShutdownTimeout)
		defer cancel()
		if err := server.Shutdown(shutdownCtx); err != nil {
			_ = server.Close()
			return fmt.Errorf("HTTP shutdown: %w", err)
		}
	}
	return nil
}

package messaging

import (
	"context"
	"services/natsclient"

	"github.com/nats-io/nats.go"
	"github.com/rs/zerolog/log"
)

// GracefulShutdown waits for the connection to finish draining before returning.
func GracefulShutdown(ctx context.Context, client *natsclient.NATSClient) {
	conn := client.Conn()
	closed := conn.StatusChanged(nats.CLOSED)
	defer conn.RemoveStatusListener(closed)
	if conn.IsClosed() {
		return
	}
	if err := client.Drain(); err != nil {
		log.Error().Err(err).Msg("NATS drain failed")
		client.Close()
		return
	}
	select {
	case <-closed:
		log.Info().Msg("NATS drain completed")
	case <-ctx.Done():
		log.Warn().Msg("NATS drain timed out")
		client.Close()
	}
}

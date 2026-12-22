package messaging

import (
	"context"
	"fmt"
	"services/config"
	"services/natsclient"

	"github.com/nats-io/nats.go"
	"github.com/nats-io/nats.go/jetstream"
	"github.com/rs/zerolog/log"
)

// RunWorker binds to the provisioned pull consumer and receives Core messages.
func RunWorker(ctx context.Context, client *natsclient.NATSClient, cfg *config.Config, coreSubject, streamName, consumerName string, process func([]byte) error) error {
	startupCtx, cancel := context.WithTimeout(ctx, cfg.OperationTimeout)
	defer cancel()
	consumer, err := client.JetStream().Consumer(startupCtx, streamName, consumerName)
	if err != nil {
		return fmt.Errorf("bind consumer %s/%s: %w", streamName, consumerName, err)
	}
	if consumer.CachedInfo().Config.AckPolicy != jetstream.AckExplicitPolicy {
		return fmt.Errorf("consumer %s must use explicit ACKs", consumerName)
	}

	sub, err := client.Conn().Subscribe(coreSubject, func(msg *nats.Msg) {
		log.Info().Str("subject", msg.Subject).Msg("Core message received")
		if err := process(msg.Data); err != nil {
			log.Error().Err(err).Str("subject", msg.Subject).Msg("Core message processing failed")
		}
	})
	if err != nil {
		return fmt.Errorf("subscribe to Core subject: %w", err)
	}
	if err := client.Conn().FlushWithContext(startupCtx); err != nil {
		_ = sub.Unsubscribe()
		return fmt.Errorf("flush Core subscription: %w", err)
	}

	consume, err := consumer.Consume(func(msg jetstream.Msg) {
		log.Info().Str("subject", msg.Subject()).Msg("JetStream message received")
		if err := process(msg.Data()); err != nil {
			log.Error().Err(err).Str("subject", msg.Subject()).Msg("JetStream message processing failed")
			return
		}
		if err := msg.Ack(); err != nil {
			log.Error().Err(err).Str("subject", msg.Subject()).Msg("JetStream ACK failed")
			return
		}
		log.Info().Str("subject", msg.Subject()).Msg("JetStream ACK sent")
	}, jetstream.PullMaxMessages(1), jetstream.ConsumeErrHandler(func(_ jetstream.ConsumeContext, err error) {
		log.Error().Err(err).Str("consumer", consumerName).Msg("JetStream consume error")
	}))
	if err != nil {
		_ = sub.Unsubscribe()
		return fmt.Errorf("start pull consumer: %w", err)
	}
	cancel()
	log.Info().Str("core_subject", coreSubject).Str("stream", streamName).
		Str("consumer", consumerName).Msg("Payment worker ready")

	select {
	case <-ctx.Done():
	case <-consume.Closed():
		return fmt.Errorf("JetStream consumer stopped unexpectedly")
	}
	consume.Drain()
	drainCtx, drainCancel := context.WithTimeout(context.Background(), cfg.NATS.DrainTimeout)
	defer drainCancel()
	select {
	case <-consume.Closed():
		return nil
	case <-drainCtx.Done():
		consume.Stop()
		return fmt.Errorf("wait for JetStream consumer drain: %w", drainCtx.Err())
	}
}

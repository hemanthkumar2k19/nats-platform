package messaging

import (
	"context"
	"encoding/json"
	"fmt"

	"github.com/nats-io/nats.go/jetstream"
	"github.com/rs/zerolog/log"
)

func (p *Publisher) PublishDurable(ctx context.Context, message any) (string, uint64, error) {
	data, err := json.Marshal(message)
	if err != nil {
		return "", 0, fmt.Errorf("encode message: %w", err)
	}
	ctx, cancel := context.WithTimeout(ctx, p.timeout)
	defer cancel()
	ack, err := p.client.JetStream().Publish(ctx, p.eventSubject, data, jetstream.WithExpectStream(p.stream))
	if err != nil {
		return "", 0, fmt.Errorf("publish JetStream message: %w", err)
	}
	log.Info().Str("subject", p.eventSubject).Str("stream", ack.Stream).
		Uint64("sequence", ack.Sequence).Msg("JetStream publication acknowledged")
	return ack.Stream, ack.Sequence, nil
}

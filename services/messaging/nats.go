package messaging

import (
	"context"
	"encoding/json"
	"fmt"
	"services/natsclient"
	"time"

	"github.com/rs/zerolog/log"
)

type Publisher struct {
	client       *natsclient.NATSClient
	coreSubject  string
	eventSubject string
	stream       string
	timeout      time.Duration
}

func NewPublisher(client *natsclient.NATSClient, coreSubject, eventSubject, stream string, timeout time.Duration) *Publisher {
	return &Publisher{
		client:       client,
		coreSubject:  coreSubject,
		eventSubject: eventSubject,
		stream:       stream,
		timeout:      timeout,
	}
}

func (p *Publisher) Publish(ctx context.Context, message any) error {
	data, err := json.Marshal(message)
	if err != nil {
		return fmt.Errorf("encode message: %w", err)
	}
	ctx, cancel := context.WithTimeout(ctx, p.timeout)
	defer cancel()
	if err := ctx.Err(); err != nil {
		return err
	}
	if err := p.client.Conn().Publish(p.coreSubject, data); err != nil {
		return fmt.Errorf("publish Core message: %w", err)
	}
	if err := p.client.Conn().FlushWithContext(ctx); err != nil {
		return fmt.Errorf("flush Core publication: %w", err)
	}
	log.Info().Str("subject", p.coreSubject).Msg("Core publication flushed")
	return nil
}

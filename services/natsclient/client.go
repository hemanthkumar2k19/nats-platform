package natsclient

import (
	"fmt"
	"strings"

	"services/config"

	"github.com/nats-io/nats.go"
	"github.com/nats-io/nats.go/jetstream"
	"github.com/rs/zerolog/log"
)

// NATSClient encapsulates a resilient Core NATS connection and an initialized JetStream context.
type NATSClient struct {
	nc *nats.Conn
	js jetstream.JetStream
}

// NewNATSClient connects to NATS and initializes both the Core NATS connection and JetStream context atomically.
func NewNATSClient(cfg *config.NATSClientConfig, clientName string) (*NATSClient, error) {
	nc, err := connectAndDiscover(cfg, clientName)
	if err != nil {
		return nil, fmt.Errorf("failed to create NATS client: %w", err)
	}

	js, err := jetstream.New(nc)
	if err != nil {
		nc.Close()
		return nil, fmt.Errorf("failed to initialize JetStream context: %w", err)
	}

	return &NATSClient{
		nc: nc,
		js: js,
	}, nil
}

// Conn returns the underlying Core NATS connection.
func (c *NATSClient) Conn() *nats.Conn {
	return c.nc
}

// JetStream returns the initialized JetStream context.
func (c *NATSClient) JetStream() jetstream.JetStream {
	return c.js
}

// Close closes the underlying NATS connection.
func (c *NATSClient) Close() {
	if c.nc != nil {
		c.nc.Close()
	}
}

// Drain initiates graceful draining of the underlying NATS connection.
func (c *NATSClient) Drain() error {
	if c.nc != nil {
		return c.nc.Drain()
	}
	return nil
}

// connectAndDiscover establishes and verifies the NATS connection.
func connectAndDiscover(cfg *config.NATSClientConfig, clientName string) (*nats.Conn, error) {
	opts := cfg.BuildOptions(clientName)

	serverList := strings.Join(cfg.Servers, ",")

	nc, err := nats.Connect(serverList, opts...)
	if err != nil {
		return nil, fmt.Errorf("failed to connect to NATS: %w", err)
	}

	rtt, err := nc.RTT()
	if err != nil {
		nc.Close()
		return nil, fmt.Errorf("verify NATS connection: %w", err)
	}

	logEvent := log.Info().
		Str("address", nc.ConnectedAddr()).
		Strs("servers", nc.Servers()).
		Dur("rtt", rtt)

	if cfg.AuthMethod != "" {
		logEvent = logEvent.Str("auth_method", cfg.AuthMethod)
		if cfg.AuthUser != "" {
			logEvent = logEvent.Str("user", cfg.AuthUser)
		}
	}
	logEvent.Msg("Connected to NATS server")

	log.Info().
		Strs("discovered", nc.DiscoveredServers()).
		Msg("Discovered Servers")

	return nc, nil
}

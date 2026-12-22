package config

import (
	"fmt"
	"os"
	"time"

	"github.com/caarlos0/env/v10"
	"github.com/joho/godotenv"
)

// Config holds runtime configuration variables.
type Config struct {
	NATS               NATSClientConfig
	NATSURL            string        `env:"NATS_URL"`
	PaymentServicePort string        `env:"PAYMENT_SERVICE_PORT"`
	OrderServicePort   string        `env:"ORDER_SERVICE_PORT" envDefault:":8080"`
	OperationTimeout   time.Duration `env:"NATS_OPERATION_TIMEOUT" envDefault:"5s"`
}

func Load() (*Config, error) {
	_ = godotenv.Load(".env", "services/.env", "../services/.env")

	var cfg Config
	if err := env.Parse(&cfg); err != nil {
		return nil, fmt.Errorf("parse environment variables: %w", err)
	}
	if cfg.NATS.AuthPassword == "" {
		cfg.NATS.AuthPassword = os.Getenv("NATS_AUTH_PASSWORD")
	}
	if err := cfg.Validate(); err != nil {
		return nil, fmt.Errorf("validate config: %w", err)
	}
	return &cfg, nil
}

func (c *Config) Validate() error {
	if c.NATSURL != "" && (len(c.NATS.Servers) == 0 || (len(c.NATS.Servers) == 1 && c.NATS.Servers[0] == "nats://localhost:4222")) {
		c.NATS.Servers = []string{c.NATSURL}
	}
	if c.PaymentServicePort == "" {
		c.PaymentServicePort = c.OrderServicePort
	}
	if c.OperationTimeout <= 0 || c.NATS.DrainTimeout <= 0 {
		return fmt.Errorf("NATS operation and drain timeouts must be positive")
	}
	return c.NATS.Validate()
}

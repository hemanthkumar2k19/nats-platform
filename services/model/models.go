package model

import (
	"fmt"
	"math"
	"strings"
)

type PaymentRequest struct {
	CorrelationID string `json:"correlationId"`
	Operation     string `json:"operation"`
	Data          struct {
		OrderID  string  `json:"orderId"`
		Amount   float64 `json:"amount"`
		Currency string  `json:"currency"`
	} `json:"data"`
}

func (p PaymentRequest) Validate() error {
	if strings.TrimSpace(p.CorrelationID) == "" || strings.TrimSpace(p.Operation) == "" ||
		strings.TrimSpace(p.Data.OrderID) == "" || strings.TrimSpace(p.Data.Currency) == "" {
		return fmt.Errorf("correlationId, operation, orderId and currency are required")
	}
	if p.Data.Amount <= 0 || math.IsNaN(p.Data.Amount) || math.IsInf(p.Data.Amount, 0) {
		return fmt.Errorf("amount must be positive and finite")
	}
	return nil
}

type PaymentResponse struct {
	CorrelationID string `json:"correlationId"`
	Status        string `json:"status"`
	Data          struct {
		PaymentStatus string `json:"paymentStatus"`
	} `json:"data"`
	Stream   string `json:"stream,omitempty"`
	Sequence uint64 `json:"sequence,omitempty"`
}

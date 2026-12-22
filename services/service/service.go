package service

import (
	"context"
	"encoding/json"
	"fmt"
	"services/messaging"
	"services/model"

	"github.com/rs/zerolog/log"
)

type Service struct {
	publisher *messaging.Publisher
}

func NewService(publisher *messaging.Publisher) *Service {
	return &Service{publisher: publisher}
}

func (s *Service) SubmitPayment(ctx context.Context, request model.PaymentRequest) (*model.PaymentResponse, error) {
	if err := s.publisher.Publish(ctx, request); err != nil {
		return nil, err
	}
	return acceptedPayment(request), nil
}

func (s *Service) SubmitDurablePayment(ctx context.Context, request model.PaymentRequest) (*model.PaymentResponse, error) {
	stream, sequence, err := s.publisher.PublishDurable(ctx, request)
	if err != nil {
		return nil, err
	}
	response := acceptedPayment(request)
	response.Stream = stream
	response.Sequence = sequence
	return response, nil
}

func acceptedPayment(request model.PaymentRequest) *model.PaymentResponse {
	response := &model.PaymentResponse{CorrelationID: request.CorrelationID, Status: "accepted"}
	response.Data.PaymentStatus = "pending"
	return response
}

// ProcessPayment simulates successful payment processing for the demo.
func ProcessPayment(data []byte) error {
	var request model.PaymentRequest
	if err := json.Unmarshal(data, &request); err != nil {
		return fmt.Errorf("decode payment request: %w", err)
	}
	if err := request.Validate(); err != nil {
		return err
	}
	log.Info().Str("correlation_id", request.CorrelationID).
		Str("order_id", request.Data.OrderID).
		Str("operation", request.Operation).
		Msg("Payment processed (demo)")
	return nil
}

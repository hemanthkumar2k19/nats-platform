package api

import (
	"context"
	"net/http"
	"services/model"
	"services/service"

	"github.com/gin-gonic/gin"
	"github.com/rs/zerolog/log"
)

type PaymentHandler struct {
	service *service.Service
}

func NewPaymentHandler(svc *service.Service) *PaymentHandler {
	return &PaymentHandler{service: svc}
}

func (h *PaymentHandler) RegisterRoutes(rg *gin.RouterGroup) {
	rg.POST("/payment", h.submitPayment)
	rg.POST("/payment/js", h.submitDurablePayment)
}

func (h *PaymentHandler) submitPayment(c *gin.Context) {
	h.submit(c, h.service.SubmitPayment)
}

func (h *PaymentHandler) submitDurablePayment(c *gin.Context) {
	h.submit(c, h.service.SubmitDurablePayment)
}

func (h *PaymentHandler) submit(c *gin.Context, submit func(context.Context, model.PaymentRequest) (*model.PaymentResponse, error)) {
	var request model.PaymentRequest
	if err := c.ShouldBindJSON(&request); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid payment JSON"})
		return
	}
	if err := request.Validate(); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": err.Error()})
		return
	}
	response, err := submit(c.Request.Context(), request)
	if err != nil {
		log.Error().Err(err).Str("correlation_id", request.CorrelationID).Msg("Payment submission failed")
		c.JSON(http.StatusServiceUnavailable, gin.H{"error": "payment submission failed"})
		return
	}
	c.JSON(http.StatusAccepted, response)
}

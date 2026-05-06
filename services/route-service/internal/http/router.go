package http

import (
	"encoding/json"
	"net/http"

	"github.com/go-chi/chi/v5"
)

const serviceName = "route-service"

type statusResponse struct {
	Status  string `json:"status"`
	Service string `json:"service"`
}

func NewRouter() http.Handler {
	router := chi.NewRouter()

	router.Route("/internal", func(r chi.Router) {
		r.Get("/health", writeStatus)
		r.Get("/ready", writeStatus)
	})

	return router
}

func writeStatus(writer http.ResponseWriter, _ *http.Request) {
	writer.Header().Set("Content-Type", "application/json")
	writer.WriteHeader(http.StatusOK)

	if err := json.NewEncoder(writer).Encode(statusResponse{
		Status:  "ok",
		Service: serviceName,
	}); err != nil {
		http.Error(writer, err.Error(), http.StatusInternalServerError)
	}
}
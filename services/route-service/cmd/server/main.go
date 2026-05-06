package main

import (
	"log"
	"net/http"
	"os"

	servicehttp "github.com/saferoute/route-service/internal/http"
)

const defaultPort = "8085"

func main() {
	port := os.Getenv("PORT")
	if port == "" {
		port = defaultPort
	}

	server := &http.Server{
		Addr:    ":" + port,
		Handler: servicehttp.NewRouter(),
	}

	log.Printf("route-service listening on port %s", port)

	if err := server.ListenAndServe(); err != nil && err != http.ErrServerClosed {
		log.Fatal(err)
	}
}
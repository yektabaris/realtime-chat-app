package main

import (
	"log"
	"net/http"
)

// This starts the chat server.
func main() {
	db, err := openDatabase()
	if err != nil {
		log.Fatalf("could not open database: %v", err)
	}
	defer db.Close()

	if err = makeTables(db); err != nil {
		log.Fatalf("could not make tables: %v", err)
	}

	hub := newHub()
	router := makeRouter(db, hub)

	log.Println("chat server is running on :8080")
	log.Fatal(http.ListenAndServe(":8080", router))
}

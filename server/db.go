package main

import (
	"database/sql"
	"fmt"
	"os"

	_ "github.com/lib/pq"
)

// This opens the database.
func openDatabase() (*sql.DB, error) {
	databaseURL := os.Getenv("DATABASE_URL")
	if databaseURL == "" {
		databaseURL = "postgres://postgres:postgres@localhost:5432/chat_app?sslmode=disable"
	}

	db, err := sql.Open("postgres", databaseURL)
	if err != nil {
		return nil, err
	}

	if err = db.Ping(); err != nil {
		return nil, err
	}

	return db, nil
}

// This makes the tables if they do not exist.
func makeTables(db *sql.DB) error {
	statements := []struct {
		name string
		sql  string
	}{
		{
			"users",
			`CREATE TABLE IF NOT EXISTS users (
				id SERIAL PRIMARY KEY,
				username TEXT UNIQUE NOT NULL,
				password_hash TEXT NOT NULL
			);`,
		},
		{
			"friendships",
			`CREATE TABLE IF NOT EXISTS friendships (
				id SERIAL PRIMARY KEY,
				requester_id INT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
				receiver_id INT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
				status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'accepted')),
				CHECK (requester_id <> receiver_id),
				UNIQUE (requester_id, receiver_id)
			);`,
		},
		{
			"blocks",
			`CREATE TABLE IF NOT EXISTS blocks (
				id SERIAL PRIMARY KEY,
				blocker_id INT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
				blocked_id INT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
				CHECK (blocker_id <> blocked_id),
				UNIQUE (blocker_id, blocked_id)
			);`,
		},
		{
			"groups",
			`CREATE TABLE IF NOT EXISTS groups (
				id SERIAL PRIMARY KEY,
				name TEXT NOT NULL
			);`,
		},
		{
			"group_members",
			`CREATE TABLE IF NOT EXISTS group_members (
				group_id INT NOT NULL REFERENCES groups(id) ON DELETE CASCADE,
				user_id INT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
				PRIMARY KEY (group_id, user_id)
			);`,
		},
		{
			"group_invites",
			`CREATE TABLE IF NOT EXISTS group_invites (
				id SERIAL PRIMARY KEY,
				group_id INT NOT NULL REFERENCES groups(id) ON DELETE CASCADE,
				inviter_id INT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
				invitee_id INT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
				status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'accepted')),
				CHECK (inviter_id <> invitee_id),
				UNIQUE (group_id, invitee_id)
			);`,
		},
		{
			"group_reads",
			`CREATE TABLE IF NOT EXISTS group_reads (
				group_id INT NOT NULL REFERENCES groups(id) ON DELETE CASCADE,
				user_id INT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
				last_message_id INT NOT NULL DEFAULT 0,
				PRIMARY KEY (group_id, user_id)
			);`,
		},
		{
			"messages",
			`CREATE TABLE IF NOT EXISTS messages (
				id SERIAL PRIMARY KEY,
				sender_id INT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
				receiver_id INT REFERENCES users(id) ON DELETE CASCADE,
				group_id INT REFERENCES groups(id) ON DELETE CASCADE,
				content TEXT NOT NULL,
				is_read BOOLEAN NOT NULL DEFAULT FALSE,
				timestamp TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
			);`,
		},
	}

	for _, s := range statements {
		if _, err := db.Exec(s.sql); err != nil {
			return fmt.Errorf("could not make %s table: %w", s.name, err)
		}
	}

	return nil
}

package main

import (
	"database/sql"
	"encoding/json"
	"errors"
	"net/http"
	"os"
	"strings"
	"time"

	"github.com/golang-jwt/jwt/v5"
	"golang.org/x/crypto/bcrypt"
)

// This gives the secret key for JWT.
func getJWTSecret() []byte {
	secret := os.Getenv("JWT_SECRET")
	if secret == "" {
		secret = "simple_dev_secret"
	}
	return []byte(secret)
}

// This makes a JWT for one user.
func makeToken(userID int, username string) (string, error) {
	claims := jwt.MapClaims{
		"user_id":  userID,
		"username": username,
		"exp":      time.Now().Add(24 * time.Hour).Unix(),
	}

	token := jwt.NewWithClaims(jwt.SigningMethodHS256, claims)
	return token.SignedString(getJWTSecret())
}

// This reads and checks a JWT.
func readToken(tokenText string) (int, string, error) {
	token, err := jwt.Parse(tokenText, func(token *jwt.Token) (interface{}, error) {
		if token.Method != jwt.SigningMethodHS256 {
			return nil, errors.New("bad token method")
		}
		return getJWTSecret(), nil
	})
	if err != nil {
		return 0, "", err
	}

	claims, ok := token.Claims.(jwt.MapClaims)
	if !ok || !token.Valid {
		return 0, "", errors.New("bad token")
	}

	userIDValue, ok := claims["user_id"].(float64)
	if !ok {
		return 0, "", errors.New("bad user id in token")
	}

	username, ok := claims["username"].(string)
	if !ok {
		return 0, "", errors.New("bad username in token")
	}

	return int(userIDValue), username, nil
}

// This handles new user register.
func registerHandler(db *sql.DB) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost {
			writeJSON(w, http.StatusMethodNotAllowed, map[string]string{"error": "method not allowed"})
			return
		}

		var body AuthBody
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "bad request body"})
			return
		}

		body.Username = strings.TrimSpace(body.Username)
		body.Password = strings.TrimSpace(body.Password)
		if body.Username == "" || body.Password == "" {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "username and password are needed"})
			return
		}

		hash, err := bcrypt.GenerateFromPassword([]byte(body.Password), bcrypt.DefaultCost)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could not hash password"})
			return
		}

		_, err = db.Exec(
			"INSERT INTO users (username, password_hash) VALUES ($1, $2)",
			body.Username,
			string(hash),
		)
		if err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "could not make user"})
			return
		}

		writeJSON(w, http.StatusCreated, map[string]string{"message": "user made"})
	}
}

// This handles login and returns a token.
func loginHandler(db *sql.DB) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost {
			writeJSON(w, http.StatusMethodNotAllowed, map[string]string{"error": "method not allowed"})
			return
		}

		var body AuthBody
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "bad request body"})
			return
		}

		body.Username = strings.TrimSpace(body.Username)
		body.Password = strings.TrimSpace(body.Password)

		var user User
		err := db.QueryRow(
			"SELECT id, username, password_hash FROM users WHERE username = $1",
			body.Username,
		).Scan(&user.ID, &user.Username, &user.PasswordHash)
		if err != nil {
			writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "bad login data"})
			return
		}

		if err = bcrypt.CompareHashAndPassword([]byte(user.PasswordHash), []byte(body.Password)); err != nil {
			writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "bad login data"})
			return
		}

		token, err := makeToken(user.ID, user.Username)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could not make token"})
			return
		}

		writeJSON(w, http.StatusOK, LoginAnswer{Token: token})
	}
}

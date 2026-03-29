package main

import (
	"database/sql"
	"net/http"
	"strings"
)

// This adds CORS headers for all requests.
func corsMiddleware(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Access-Control-Allow-Origin", "*")
		w.Header().Set("Access-Control-Allow-Methods", "*")
		w.Header().Set("Access-Control-Allow-Headers", "*")

		if r.Method == http.MethodOptions {
			w.WriteHeader(http.StatusOK)
			return
		}

		next.ServeHTTP(w, r)
	})
}

// This builds the server router.
func makeRouter(db *sql.DB, hub *Hub) http.Handler {
	mux := http.NewServeMux()

	// Public routes.
	mux.HandleFunc("/register", registerHandler(db))
	mux.HandleFunc("/login", loginHandler(db))
	mux.HandleFunc("/ws", webSocketHandler(db, hub))

	// User routes.
	mux.Handle("/users", authMiddleware(usersHandler(db)))
	mux.Handle("/user", authMiddleware(deleteUserHandler(db, hub)))

	// Friend routes. More specific paths must be registered before the prefix.
	mux.Handle("/friends/request", authMiddleware(friendRequestHandler(db)))
	mux.Handle("/friends/accept", authMiddleware(friendAcceptHandler(db)))
	mux.Handle("/friends/pending", authMiddleware(pendingFriendsHandler(db)))
	mux.Handle("/friends/", authMiddleware(deleteFriendHandler(db)))
	mux.Handle("/friends", authMiddleware(friendsHandler(db, hub)))

	// Block routes.
	mux.Handle("/blocks/", authMiddleware(blockOrUnblockHandler(db)))

	// Message routes. More specific /messages/read/ must come before /messages/.
	mux.Handle("/messages/read/", authMiddleware(readMessagesHandler(db, hub)))
	mux.Handle("/messages/", authMiddleware(messagesHandler(db)))

	// Chat list route.
	mux.Handle("/chats", authMiddleware(chatsHandler(db, hub)))

	// Group routes. More specific paths must come before the prefix.
	mux.Handle("/groups/invite", authMiddleware(groupInviteHandler(db)))
	mux.Handle("/groups/accept", authMiddleware(groupAcceptHandler(db)))
	mux.Handle("/groups/invites", authMiddleware(listGroupInvitesHandler(db)))
	mux.Handle("/groups", authMiddleware(createGroupHandler(db)))
	mux.Handle("/groups/", authMiddleware(groupSubpathHandler(db)))

	return corsMiddleware(mux)
}

// This dispatches /groups/{id}/leave and /groups/{id}/messages.
func groupSubpathHandler(db *sql.DB) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		path := r.URL.Path
		if strings.HasSuffix(path, "/read") {
			readGroupHandler(db)(w, r)
			return
		}
		if strings.HasSuffix(path, "/leave") {
			leaveGroupHandler(db)(w, r)
			return
		}
		if strings.HasSuffix(path, "/messages") {
			groupMessagesHandler(db)(w, r)
			return
		}
		writeJSON(w, http.StatusNotFound, map[string]string{"error": "not found"})
	}
}

// This dispatches POST /blocks/{id} (block) and DELETE /blocks/{id} (unblock).
func blockOrUnblockHandler(db *sql.DB) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		switch r.Method {
		case http.MethodPost:
			blockUserHandler(db)(w, r)
		case http.MethodDelete:
			unblockUserHandler(db)(w, r)
		default:
			writeJSON(w, http.StatusMethodNotAllowed, map[string]string{"error": "method not allowed"})
		}
	}
}

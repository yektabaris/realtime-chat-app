package main

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"net/http"
	"strconv"
	"strings"
)

// --- Auth middleware and context helpers ---

// This keeps auth data in the request.
type AuthData struct {
	UserID   int
	Username string
}

// This is the key for auth data.
type contextKey string

const authDataKey contextKey = "auth_data"

// This puts auth data in the request context.
func withAuthData(ctx context.Context, data AuthData) context.Context {
	return context.WithValue(ctx, authDataKey, data)
}

// This checks the JWT before the handler runs.
func authMiddleware(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method == http.MethodOptions {
			next.ServeHTTP(w, r)
			return
		}

		tokenText := readBearerToken(r.Header.Get("Authorization"))
		if tokenText == "" {
			writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "token is needed"})
			return
		}

		userID, username, err := readToken(tokenText)
		if err != nil {
			writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "bad token"})
			return
		}

		data := AuthData{
			UserID:   userID,
			Username: username,
		}

		ctx := withAuthData(r.Context(), data)
		next.ServeHTTP(w, r.WithContext(ctx))
	})
}

// This reads the bearer token from the header.
func readBearerToken(headerText string) string {
	if headerText == "" {
		return ""
	}

	parts := strings.SplitN(headerText, " ", 2)
	if len(parts) != 2 {
		return ""
	}

	if strings.ToLower(strings.TrimSpace(parts[0])) != "bearer" {
		return ""
	}

	return strings.TrimSpace(parts[1])
}

// This gets auth data from the request.
func getAuthData(r *http.Request) (AuthData, bool) {
	data, ok := r.Context().Value(authDataKey).(AuthData)
	return data, ok
}

// --- Sentinel errors ---

var errSameUser             = errors.New("same user")
var errFriendExists         = errors.New("friend exists")
var errFriendRequestMissing = errors.New("friend request missing")
var errBlocked              = errors.New("user is blocked")
var errNotFound             = errors.New("not found")

// --- REST handlers ---

// This returns all users.
func usersHandler(db *sql.DB) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet {
			writeJSON(w, http.StatusMethodNotAllowed, map[string]string{"error": "method not allowed"})
			return
		}
		userList, err := getAllUsers(db)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could not get users"})
			return
		}
		writeJSON(w, http.StatusOK, userList)
	}
}

// This returns the 1-on-1 chat history with one user.
func messagesHandler(db *sql.DB) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet {
			writeJSON(w, http.StatusMethodNotAllowed, map[string]string{"error": "method not allowed"})
			return
		}
		data, ok := getAuthData(r)
		if !ok {
			writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "auth data is missing"})
			return
		}
		otherText := strings.TrimPrefix(r.URL.Path, "/messages/")
		otherText = strings.TrimSpace(otherText)
		otherUserID, err := strconv.Atoi(otherText)
		if err != nil || otherUserID <= 0 {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "bad other user id"})
			return
		}
		messageList, err := getMessageHistory(db, data.UserID, otherUserID)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could not get messages"})
			return
		}
		writeJSON(w, http.StatusOK, messageList)
	}
}

// This marks all unread messages from one sender as read.
func readMessagesHandler(db *sql.DB, hub *Hub) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost {
			writeJSON(w, http.StatusMethodNotAllowed, map[string]string{"error": "method not allowed"})
			return
		}
		data, ok := getAuthData(r)
		if !ok {
			writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "auth data is missing"})
			return
		}
		senderText := strings.TrimPrefix(r.URL.Path, "/messages/read/")
		senderText = strings.TrimSpace(senderText)
		senderID, err := strconv.Atoi(senderText)
		if err != nil || senderID <= 0 {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "bad sender id"})
			return
		}
		if err = markMessagesRead(db, senderID, data.UserID); err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could not mark messages read"})
			return
		}
		// Tell the sender their messages were read.
		readEvent := SocketEvent{
			Type: "message_read",
			Data: MessageReadData{ReaderID: data.UserID, SenderID: senderID},
		}
		_ = hub.sendToUser(senderID, readEvent)
		writeJSON(w, http.StatusOK, map[string]string{"message": "messages marked as read"})
	}
}

// This sends one friend request.
func friendRequestHandler(db *sql.DB) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost {
			writeJSON(w, http.StatusMethodNotAllowed, map[string]string{"error": "method not allowed"})
			return
		}
		data, ok := getAuthData(r)
		if !ok {
			writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "auth data is missing"})
			return
		}
		var body FriendBody
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "bad request body"})
			return
		}
		body.Username = strings.TrimSpace(body.Username)
		if body.Username == "" {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "username is needed"})
			return
		}
		targetID, err := getUserIDByUsername(db, body.Username)
		if err != nil {
			if err == sql.ErrNoRows {
				writeJSON(w, http.StatusNotFound, map[string]string{"error": "user was not found"})
				return
			}
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could not read user"})
			return
		}
		if err = sendFriendRequest(db, data.UserID, targetID); err != nil {
			switch {
			case errors.Is(err, errSameUser):
				writeJSON(w, http.StatusBadRequest, map[string]string{"error": "you cannot add yourself"})
			case errors.Is(err, errFriendExists):
				writeJSON(w, http.StatusBadRequest, map[string]string{"error": "friend request already exists"})
			case errors.Is(err, errBlocked):
				writeJSON(w, http.StatusForbidden, map[string]string{"error": "you are blocked by this user"})
			default:
				writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could not send friend request"})
			}
			return
		}
		writeJSON(w, http.StatusCreated, map[string]string{"message": "friend request sent"})
	}
}

// This accepts one friend request. Only the receiver can accept.
func friendAcceptHandler(db *sql.DB) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost {
			writeJSON(w, http.StatusMethodNotAllowed, map[string]string{"error": "method not allowed"})
			return
		}
		data, ok := getAuthData(r)
		if !ok {
			writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "auth data is missing"})
			return
		}
		var body FriendBody
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "bad request body"})
			return
		}
		body.Username = strings.TrimSpace(body.Username)
		if body.Username == "" {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "username is needed"})
			return
		}
		requesterID, err := getUserIDByUsername(db, body.Username)
		if err != nil {
			if err == sql.ErrNoRows {
				writeJSON(w, http.StatusNotFound, map[string]string{"error": "user was not found"})
				return
			}
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could not read user"})
			return
		}
		// data.UserID is the receiver; requesterID is the person who sent the request.
		if err = acceptFriendRequest(db, requesterID, data.UserID); err != nil {
			switch {
			case errors.Is(err, errFriendRequestMissing):
				writeJSON(w, http.StatusNotFound, map[string]string{"error": "friend request was not found"})
			default:
				writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could not accept friend request"})
			}
			return
		}
		writeJSON(w, http.StatusOK, map[string]string{"message": "friend request accepted"})
	}
}

// This returns pending friend requests for the logged in user.
func pendingFriendsHandler(db *sql.DB) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet {
			writeJSON(w, http.StatusMethodNotAllowed, map[string]string{"error": "method not allowed"})
			return
		}
		data, ok := getAuthData(r)
		if !ok {
			writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "auth data is missing"})
			return
		}

		incomingList, outgoingList, err := getPendingFriendRequests(db, data.UserID)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could not get pending requests"})
			return
		}

		writeJSON(w, http.StatusOK, map[string]any{
			"incoming_requests": incomingList,
			"outgoing_requests": outgoingList,
		})
	}
}

// This returns all accepted friends with online status and unread count.
func friendsHandler(db *sql.DB, hub *Hub) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet {
			writeJSON(w, http.StatusMethodNotAllowed, map[string]string{"error": "method not allowed"})
			return
		}
		data, ok := getAuthData(r)
		if !ok {
			writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "auth data is missing"})
			return
		}
		friendList, err := getAcceptedFriends(db, hub, data.UserID)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could not get friends"})
			return
		}
		writeJSON(w, http.StatusOK, friendList)
	}
}

// This removes one friend or pending request.
func deleteFriendHandler(db *sql.DB) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodDelete {
			writeJSON(w, http.StatusMethodNotAllowed, map[string]string{"error": "method not allowed"})
			return
		}
		data, ok := getAuthData(r)
		if !ok {
			writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "auth data is missing"})
			return
		}
		friendText := strings.TrimPrefix(r.URL.Path, "/friends/")
		friendText = strings.TrimSpace(friendText)
		friendID, err := strconv.Atoi(friendText)
		if err != nil || friendID <= 0 {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "bad friend id"})
			return
		}
		if err = removeFriend(db, data.UserID, friendID); err != nil {
			if errors.Is(err, errFriendRequestMissing) {
				writeJSON(w, http.StatusNotFound, map[string]string{"error": "friend was not found"})
				return
			}
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could not remove friend"})
			return
		}
		writeJSON(w, http.StatusOK, map[string]string{"message": "friend removed"})
	}
}

// This blocks one user.
func blockUserHandler(db *sql.DB) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost {
			writeJSON(w, http.StatusMethodNotAllowed, map[string]string{"error": "method not allowed"})
			return
		}
		data, ok := getAuthData(r)
		if !ok {
			writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "auth data is missing"})
			return
		}
		targetText := strings.TrimPrefix(r.URL.Path, "/blocks/")
		targetText = strings.TrimSpace(targetText)
		targetID, err := strconv.Atoi(targetText)
		if err != nil || targetID <= 0 {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "bad user id"})
			return
		}
		if data.UserID == targetID {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "you cannot block yourself"})
			return
		}
		if err = blockUser(db, data.UserID, targetID); err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could not block user"})
			return
		}
		writeJSON(w, http.StatusCreated, map[string]string{"message": "user blocked"})
	}
}

// This unblocks one user.
func unblockUserHandler(db *sql.DB) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodDelete {
			writeJSON(w, http.StatusMethodNotAllowed, map[string]string{"error": "method not allowed"})
			return
		}
		data, ok := getAuthData(r)
		if !ok {
			writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "auth data is missing"})
			return
		}
		targetText := strings.TrimPrefix(r.URL.Path, "/blocks/")
		targetText = strings.TrimSpace(targetText)
		targetID, err := strconv.Atoi(targetText)
		if err != nil || targetID <= 0 {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "bad user id"})
			return
		}
		if err = unblockUser(db, data.UserID, targetID); err != nil {
			if errors.Is(err, errNotFound) {
				writeJSON(w, http.StatusNotFound, map[string]string{"error": "block was not found"})
				return
			}
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could not unblock user"})
			return
		}
		writeJSON(w, http.StatusOK, map[string]string{"message": "user unblocked"})
	}
}

// This returns the chat list: accepted friends and groups the user is in.
func chatsHandler(db *sql.DB, hub *Hub) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet {
			writeJSON(w, http.StatusMethodNotAllowed, map[string]string{"error": "method not allowed"})
			return
		}
		data, ok := getAuthData(r)
		if !ok {
			writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "auth data is missing"})
			return
		}
		chatList, err := getChatList(db, hub, data.UserID)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could not get chats"})
			return
		}
		writeJSON(w, http.StatusOK, chatList)
	}
}

// This deletes the logged in user.
func deleteUserHandler(db *sql.DB, hub *Hub) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodDelete {
			writeJSON(w, http.StatusMethodNotAllowed, map[string]string{"error": "method not allowed"})
			return
		}
		data, ok := getAuthData(r)
		if !ok {
			writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "auth data is missing"})
			return
		}
		if err := deleteUser(db, data.UserID); err != nil {
			if err == sql.ErrNoRows {
				writeJSON(w, http.StatusNotFound, map[string]string{"error": "user was not found"})
				return
			}
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could not delete user"})
			return
		}
		hub.removeUser(data.UserID)
		writeJSON(w, http.StatusOK, map[string]string{"message": "user deleted"})
	}
}

// --- DB helpers ---

// This gets all users from the database.
func getAllUsers(db *sql.DB) ([]User, error) {
	rows, err := db.Query("SELECT id, username FROM users ORDER BY id")
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	userList := []User{}
	for rows.Next() {
		var u User
		if err = rows.Scan(&u.ID, &u.Username); err != nil {
			return nil, err
		}
		userList = append(userList, u)
	}
	return userList, rows.Err()
}

// This gets one user id from a username.
func getUserIDByUsername(db *sql.DB, username string) (int, error) {
	var id int
	err := db.QueryRow("SELECT id FROM users WHERE username = $1", username).Scan(&id)
	return id, err
}

// This gets one username from a user id.
func getUsernameByID(db *sql.DB, userID int) (string, error) {
	var username string
	err := db.QueryRow("SELECT username FROM users WHERE id = $1", userID).Scan(&username)
	return username, err
}

// This gets all 1-on-1 messages between two users (newest schema: group_id nullable, is_read included).
func getMessageHistory(db *sql.DB, userID int, otherUserID int) ([]ChatMessage, error) {
	query := `
	SELECT id, sender_id, receiver_id, content, is_read, timestamp
	FROM messages
	WHERE group_id IS NULL
	  AND ((sender_id = $1 AND receiver_id = $2)
	   OR  (sender_id = $2 AND receiver_id = $1))
	ORDER BY timestamp ASC, id ASC`
	rows, err := db.Query(query, userID, otherUserID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	list := []ChatMessage{}
	for rows.Next() {
		var m ChatMessage
		if err = rows.Scan(&m.ID, &m.SenderID, &m.ReceiverID, &m.Content, &m.IsRead, &m.Time); err != nil {
			return nil, err
		}
		list = append(list, m)
	}
	return list, rows.Err()
}

// This marks all unread messages from senderID to receiverID as read.
func markMessagesRead(db *sql.DB, senderID int, receiverID int) error {
	_, err := db.Exec(
		`UPDATE messages SET is_read = TRUE
		 WHERE sender_id = $1 AND receiver_id = $2 AND is_read = FALSE AND group_id IS NULL`,
		senderID, receiverID,
	)
	return err
}

// This counts unread messages from senderID to receiverID.
func countUnreadMessages(db *sql.DB, senderID int, receiverID int) (int, error) {
	var count int
	err := db.QueryRow(
		`SELECT COUNT(*) FROM messages
		 WHERE sender_id = $1 AND receiver_id = $2 AND is_read = FALSE AND group_id IS NULL`,
		senderID, receiverID,
	).Scan(&count)
	return count, err
}

// This counts unread group messages for one user in one group.
func countUnreadGroupMessages(db *sql.DB, groupID int, userID int) (int, error) {
	var count int
	err := db.QueryRow(
		`SELECT COUNT(*)
		 FROM messages m
		 LEFT JOIN group_reads gr
		   ON gr.group_id = m.group_id AND gr.user_id = $2
		 WHERE m.group_id = $1
		   AND m.sender_id <> $2
		   AND m.id > COALESCE(gr.last_message_id, 0)`,
		groupID, userID,
	).Scan(&count)
	return count, err
}

// This gets the last direct message preview between two users.
func getLastDirectMessage(db *sql.DB, userID int, otherUserID int) (string, int, error) {
	var content string
	var senderID int
	err := db.QueryRow(
		`SELECT content, sender_id
		 FROM messages
		 WHERE group_id IS NULL
		   AND ((sender_id = $1 AND receiver_id = $2)
		    OR  (sender_id = $2 AND receiver_id = $1))
		 ORDER BY timestamp DESC, id DESC
		 LIMIT 1`,
		userID, otherUserID,
	).Scan(&content, &senderID)
	if err == sql.ErrNoRows {
		return "", 0, nil
	}
	return content, senderID, err
}

// This gets the last group message preview.
func getLastGroupMessage(db *sql.DB, groupID int) (string, int, error) {
	var content string
	var senderID int
	err := db.QueryRow(
		`SELECT content, sender_id
		 FROM messages
		 WHERE group_id = $1
		 ORDER BY timestamp DESC, id DESC
		 LIMIT 1`,
		groupID,
	).Scan(&content, &senderID)
	if err == sql.ErrNoRows {
		return "", 0, nil
	}
	return content, senderID, err
}

// This sends one friend request. Checks blocks before inserting.
func sendFriendRequest(db *sql.DB, requesterID int, receiverID int) error {
	if requesterID == receiverID {
		return errSameUser
	}
	// Check if receiver has blocked requester.
	var blockCount int
	if err := db.QueryRow(
		"SELECT COUNT(*) FROM blocks WHERE blocker_id = $1 AND blocked_id = $2",
		receiverID, requesterID,
	).Scan(&blockCount); err != nil {
		return err
	}
	if blockCount > 0 {
		return errBlocked
	}
	// Check if a request already exists in either direction.
	var existCount int
	if err := db.QueryRow(
		`SELECT COUNT(*) FROM friendships
		 WHERE (requester_id = $1 AND receiver_id = $2)
		    OR (requester_id = $2 AND receiver_id = $1)`,
		requesterID, receiverID,
	).Scan(&existCount); err != nil {
		return err
	}
	if existCount > 0 {
		return errFriendExists
	}
	_, err := db.Exec(
		"INSERT INTO friendships (requester_id, receiver_id, status) VALUES ($1, $2, 'pending')",
		requesterID, receiverID,
	)
	return err
}

// This accepts a pending friend request. Only the receiver can call this.
func acceptFriendRequest(db *sql.DB, requesterID int, receiverID int) error {
	result, err := db.Exec(
		`UPDATE friendships SET status = 'accepted'
		 WHERE requester_id = $1 AND receiver_id = $2 AND status = 'pending'`,
		requesterID, receiverID,
	)
	if err != nil {
		return err
	}
	count, err := result.RowsAffected()
	if err != nil {
		return err
	}
	if count == 0 {
		return errFriendRequestMissing
	}
	return nil
}

// This returns incoming and outgoing pending friend requests.
func getPendingFriendRequests(db *sql.DB, userID int) ([]User, []User, error) {
	incomingRows, err := db.Query(
		`SELECT u.id, u.username
		 FROM users u
		 JOIN friendships f ON f.requester_id = u.id
		 WHERE f.receiver_id = $1 AND f.status = 'pending'
		 ORDER BY u.username ASC`,
		userID,
	)
	if err != nil {
		return nil, nil, err
	}
	defer incomingRows.Close()

	incomingList := []User{}
	for incomingRows.Next() {
		var user User
		if err = incomingRows.Scan(&user.ID, &user.Username); err != nil {
			return nil, nil, err
		}
		incomingList = append(incomingList, user)
	}
	if err = incomingRows.Err(); err != nil {
		return nil, nil, err
	}

	outgoingRows, err := db.Query(
		`SELECT u.id, u.username
		 FROM users u
		 JOIN friendships f ON f.receiver_id = u.id
		 WHERE f.requester_id = $1 AND f.status = 'pending'
		 ORDER BY u.username ASC`,
		userID,
	)
	if err != nil {
		return nil, nil, err
	}
	defer outgoingRows.Close()

	outgoingList := []User{}
	for outgoingRows.Next() {
		var user User
		if err = outgoingRows.Scan(&user.ID, &user.Username); err != nil {
			return nil, nil, err
		}
		outgoingList = append(outgoingList, user)
	}
	if err = outgoingRows.Err(); err != nil {
		return nil, nil, err
	}

	return incomingList, outgoingList, nil
}

// This returns all accepted friend IDs for online status broadcast.
func getAcceptedFriendIDs(db *sql.DB, userID int) ([]int, error) {
	rows, err := db.Query(
		`SELECT CASE WHEN requester_id = $1 THEN receiver_id ELSE requester_id END
		 FROM friendships
		 WHERE status = 'accepted' AND (requester_id = $1 OR receiver_id = $1)`,
		userID,
	)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	ids := []int{}
	for rows.Next() {
		var id int
		if err = rows.Scan(&id); err != nil {
			return nil, err
		}
		ids = append(ids, id)
	}
	return ids, rows.Err()
}

// This returns all accepted friends with online status and unread count.
func getAcceptedFriends(db *sql.DB, hub *Hub, userID int) ([]FriendUser, error) {
	rows, err := db.Query(
		`SELECT u.id, u.username
		 FROM users u
		 JOIN friendships f
		   ON (f.requester_id = $1 AND f.receiver_id = u.id)
		   OR (f.receiver_id = $1 AND f.requester_id = u.id)
		 WHERE f.status = 'accepted'
		 ORDER BY u.username ASC`,
		userID,
	)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	list := []FriendUser{}
	for rows.Next() {
		var f FriendUser
		if err = rows.Scan(&f.ID, &f.Username); err != nil {
			return nil, err
		}
		f.IsOnline = hub.isUserOnline(f.ID)
		f.UnreadCount, _ = countUnreadMessages(db, f.ID, userID)
		f.LastMessage, f.LastSenderID, _ = getLastDirectMessage(db, userID, f.ID)
		list = append(list, f)
	}
	return list, rows.Err()
}

// This removes a friend row in either direction.
func removeFriend(db *sql.DB, userID int, friendID int) error {
	result, err := db.Exec(
		`DELETE FROM friendships
		 WHERE (requester_id = $1 AND receiver_id = $2)
		    OR (requester_id = $2 AND receiver_id = $1)`,
		userID, friendID,
	)
	if err != nil {
		return err
	}
	count, err := result.RowsAffected()
	if err != nil {
		return err
	}
	if count == 0 {
		return errFriendRequestMissing
	}
	return nil
}

// This blocks one user and removes any existing friendship.
func blockUser(db *sql.DB, blockerID int, blockedID int) error {
	_, _ = db.Exec(
		`DELETE FROM friendships
		 WHERE (requester_id = $1 AND receiver_id = $2)
		    OR (requester_id = $2 AND receiver_id = $1)`,
		blockerID, blockedID,
	)
	_, err := db.Exec(
		"INSERT INTO blocks (blocker_id, blocked_id) VALUES ($1, $2) ON CONFLICT DO NOTHING",
		blockerID, blockedID,
	)
	return err
}

// This removes one block row.
func unblockUser(db *sql.DB, blockerID int, blockedID int) error {
	result, err := db.Exec(
		"DELETE FROM blocks WHERE blocker_id = $1 AND blocked_id = $2",
		blockerID, blockedID,
	)
	if err != nil {
		return err
	}
	count, err := result.RowsAffected()
	if err != nil {
		return err
	}
	if count == 0 {
		return errNotFound
	}
	return nil
}

// This returns a combined chat list: friends then groups the user is in.
func getChatList(db *sql.DB, hub *Hub, userID int) ([]ChatListItem, error) {
	friends, err := getAcceptedFriends(db, hub, userID)
	if err != nil {
		return nil, err
	}
	list := make([]ChatListItem, 0, len(friends))
	for _, f := range friends {
		list = append(list, ChatListItem{
			ID:          f.ID,
			Name:        f.Username,
			Type:        "friend",
			IsOnline:    f.IsOnline,
			UnreadCount: f.UnreadCount,
			LastMessage:  f.LastMessage,
			LastSenderID: f.LastSenderID,
		})
	}
	// Add groups the user belongs to.
	rows, err := db.Query(
		`SELECT g.id, g.name FROM groups g
		 JOIN group_members gm ON gm.group_id = g.id
		 WHERE gm.user_id = $1 ORDER BY g.name ASC`,
		userID,
	)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	for rows.Next() {
		var item ChatListItem
		if err = rows.Scan(&item.ID, &item.Name); err != nil {
			return nil, err
		}
		item.UnreadCount, _ = countUnreadGroupMessages(db, item.ID, userID)
		item.LastMessage, item.LastSenderID, _ = getLastGroupMessage(db, item.ID)
		item.Type = "group"
		list = append(list, item)
	}
	if err = rows.Err(); err != nil {
		return nil, err
	}
	return list, nil
}

// This deletes one user from the database.
func deleteUser(db *sql.DB, userID int) error {
	result, err := db.Exec("DELETE FROM users WHERE id = $1", userID)
	if err != nil {
		return err
	}
	count, err := result.RowsAffected()
	if err != nil {
		return err
	}
	if count == 0 {
		return sql.ErrNoRows
	}
	return nil
}

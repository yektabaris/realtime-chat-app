package main

import (
	"database/sql"
	"encoding/json"
	"log"
	"net/http"
	"strings"
	"sync"

	"github.com/gorilla/websocket"
)

// This changes HTTP to WebSocket.
var socketUpgrader = websocket.Upgrader{
	CheckOrigin: func(r *http.Request) bool {
		return true
	},
}

// This keeps active user sockets.
type Hub struct {
	userSockets map[int]*websocket.Conn
	lock        sync.Mutex
}

// This makes a new hub.
func newHub() *Hub {
	return &Hub{
		userSockets: make(map[int]*websocket.Conn),
	}
}

// This adds one user socket.
func (h *Hub) addUser(userID int, conn *websocket.Conn) {
	h.lock.Lock()
	defer h.lock.Unlock()
	if oldConn, ok := h.userSockets[userID]; ok {
		oldConn.Close()
	}
	h.userSockets[userID] = conn
}

// This removes one user socket and closes it.
func (h *Hub) removeUser(userID int) {
	h.lock.Lock()
	conn, ok := h.userSockets[userID]
	if ok {
		delete(h.userSockets, userID)
	}
	h.lock.Unlock()
	if ok {
		conn.Close()
	}
}

// This removes one user socket if it is the same socket.
func (h *Hub) removeUserConn(userID int, conn *websocket.Conn) {
	h.lock.Lock()
	currentConn, ok := h.userSockets[userID]
	if ok && currentConn == conn {
		delete(h.userSockets, userID)
	}
	h.lock.Unlock()
}

// This says if one user is online.
func (h *Hub) isUserOnline(userID int) bool {
	h.lock.Lock()
	defer h.lock.Unlock()
	_, ok := h.userSockets[userID]
	return ok
}

// This sends one event to one user if the user is online.
func (h *Hub) sendToUser(userID int, event SocketEvent) error {
	h.lock.Lock()
	conn, ok := h.userSockets[userID]
	h.lock.Unlock()
	if !ok {
		return nil
	}

	return conn.WriteJSON(event)
}

// This sends one online status event to all accepted friends.
func (h *Hub) sendOnlineStatusToFriends(db *sql.DB, userID int, isOnline bool) {
	friendIDs, err := getAcceptedFriendIDs(db, userID)
	if err != nil {
		log.Printf("could not get accepted friend ids: %v", err)
		return
	}

	event := SocketEvent{
		Type: "online_status",
		Data: OnlineStatusData{
			UserID:   userID,
			IsOnline: isOnline,
		},
	}

	for _, friendID := range friendIDs {
		if err = h.sendToUser(friendID, event); err != nil {
			log.Printf("socket write error: %v", err)
		}
	}
}

// This handles the WebSocket chat.
func webSocketHandler(db *sql.DB, hub *Hub) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet {
			writeJSON(w, http.StatusMethodNotAllowed, map[string]string{"error": "method not allowed"})
			return
		}

		tokenText := r.URL.Query().Get("token")
		if tokenText == "" {
			writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "token is needed"})
			return
		}

		userID, _, err := readToken(tokenText)
		if err != nil {
			writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "bad token"})
			return
		}

		conn, err := socketUpgrader.Upgrade(w, r, nil)
		if err != nil {
			log.Printf("socket upgrade error: %v", err)
			return
		}

		hub.addUser(userID, conn)
		hub.sendOnlineStatusToFriends(db, userID, true)
		defer func() {
			hub.removeUserConn(userID, conn)
			if !hub.isUserOnline(userID) {
				hub.sendOnlineStatusToFriends(db, userID, false)
			}
			conn.Close()
		}()

		for {
			_, raw, err := conn.ReadMessage()
			if err != nil {
				log.Printf("socket read error: %v", err)
				return
			}

			var event SocketEvent
			if err = json.Unmarshal(raw, &event); err != nil {
				sendSocketError(conn, "bad event body")
				continue
			}

			eventType := strings.TrimSpace(event.Type)

			switch eventType {
			case "chat_message":
				handle1on1Message(db, hub, conn, userID, event)
			case "group_message":
				handleGroupMessage(db, hub, conn, userID, event)
			case "typing_status":
				handleTypingStatus(db, hub, conn, userID, event)
			default:
				sendSocketError(conn, "unknown event type")
			}
		}
	}
}

// This handles one 1-on-1 chat message.
func handle1on1Message(db *sql.DB, hub *Hub, conn *websocket.Conn, userID int, event SocketEvent) {
	messageData, err := json.Marshal(event.Data)
	if err != nil {
		sendSocketError(conn, "bad event data")
		return
	}
	var message ChatMessage
	if err = json.Unmarshal(messageData, &message); err != nil {
		sendSocketError(conn, "bad message body")
		return
	}
	message.SenderID = userID
	message.Content = strings.TrimSpace(message.Content)
	if message.ReceiverID == 0 || message.Content == "" {
		sendSocketError(conn, "receiver_id and content are needed")
		return
	}
	if err = saveMessage(db, &message); err != nil {
		sendSocketError(conn, "could not save message")
		return
	}
	outEvent := SocketEvent{Type: "chat_message", Data: message}
	if err = hub.sendToUser(message.ReceiverID, outEvent); err != nil {
		log.Printf("socket write error: %v", err)
	}
}

// This handles one group message and sends it to all online members.
func handleGroupMessage(db *sql.DB, hub *Hub, conn *websocket.Conn, userID int, event SocketEvent) {
	messageData, err := json.Marshal(event.Data)
	if err != nil {
		sendSocketError(conn, "bad event data")
		return
	}
	var message ChatMessage
	if err = json.Unmarshal(messageData, &message); err != nil {
		sendSocketError(conn, "bad message body")
		return
	}
	message.SenderID = userID
	message.Content = strings.TrimSpace(message.Content)
	if message.GroupID == 0 || message.Content == "" {
		sendSocketError(conn, "group_id and content are needed")
		return
	}
	// Make sure the sender is a member of the group.
	isMember, err := isGroupMember(db, message.GroupID, userID)
	if err != nil || !isMember {
		sendSocketError(conn, "you are not in this group")
		return
	}
	if err = saveGroupMessage(db, &message); err != nil {
		sendSocketError(conn, "could not save group message")
		return
	}
	message.SenderName, _ = getUsernameByID(db, userID)
	outEvent := SocketEvent{Type: "group_message", Data: message}
	memberIDs, err := getGroupMemberIDs(db, message.GroupID)
	if err != nil {
		log.Printf("could not get group members: %v", err)
		return
	}
	for _, memberID := range memberIDs {
		if memberID == userID {
			continue
		}
		if err = hub.sendToUser(memberID, outEvent); err != nil {
			log.Printf("socket write error: %v", err)
		}
	}
}

// This handles one typing status event.
func handleTypingStatus(db *sql.DB, hub *Hub, conn *websocket.Conn, userID int, event SocketEvent) {
	eventData, err := json.Marshal(event.Data)
	if err != nil {
		sendSocketError(conn, "bad event data")
		return
	}

	type typingStatusBody struct {
		ReceiverID int  `json:"receiver_id"`
		GroupID    int  `json:"group_id"`
		IsTyping   bool `json:"is_typing"`
	}

	var body typingStatusBody
	if err = json.Unmarshal(eventData, &body); err != nil {
		sendSocketError(conn, "bad typing status body")
		return
	}

	if body.GroupID == 0 && body.ReceiverID == 0 {
		sendSocketError(conn, "receiver_id or group_id is needed")
		return
	}

	senderName, err := getUsernameByID(db, userID)
	if err != nil {
		sendSocketError(conn, "could not read sender name")
		return
	}

	outData := TypingStatusData{
		SenderID:       userID,
		ReceiverID:     body.ReceiverID,
		GroupID:        body.GroupID,
		IsTyping:       body.IsTyping,
		SenderUsername: senderName,
	}
	outEvent := SocketEvent{
		Type: "typing_status",
		Data: outData,
	}

	if body.GroupID > 0 {
		isMember, err := isGroupMember(db, body.GroupID, userID)
		if err != nil || !isMember {
			sendSocketError(conn, "you are not in this group")
			return
		}
		memberIDs, err := getGroupMemberIDs(db, body.GroupID)
		if err != nil {
			log.Printf("could not get group members: %v", err)
			return
		}
		for _, memberID := range memberIDs {
			if memberID == userID {
				continue
			}
			if err = hub.sendToUser(memberID, outEvent); err != nil {
				log.Printf("socket write error: %v", err)
			}
		}
		return
	}

	if body.ReceiverID == userID {
		return
	}
	if err = hub.sendToUser(body.ReceiverID, outEvent); err != nil {
		log.Printf("socket write error: %v", err)
	}
}

// This sends one socket error event.
func sendSocketError(conn *websocket.Conn, errorText string) {
	if err := conn.WriteJSON(SocketEvent{
		Type: "error",
		Data: map[string]string{"error": errorText},
	}); err != nil {
		log.Printf("socket write error: %v", err)
	}
}

// This saves one 1-on-1 chat message and returns id and timestamp.
func saveMessage(db *sql.DB, message *ChatMessage) error {
	return db.QueryRow(
		`INSERT INTO messages (sender_id, receiver_id, content, timestamp)
		 VALUES ($1, $2, $3, NOW())
		 RETURNING id, timestamp`,
		message.SenderID,
		message.ReceiverID,
		message.Content,
	).Scan(&message.ID, &message.Time)
}

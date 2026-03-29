package main

import (
	"database/sql"
	"encoding/json"
	"net/http"
	"strings"
)

// This creates one new group and adds the creator as a member.
func createGroupHandler(db *sql.DB) http.HandlerFunc {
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
		var body CreateGroupBody
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "bad request body"})
			return
		}
		body.Name = strings.TrimSpace(body.Name)
		if body.Name == "" {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "group name is needed"})
			return
		}
		group, err := createGroup(db, body.Name, data.UserID)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could not create group"})
			return
		}
		writeJSON(w, http.StatusCreated, group)
	}
}

// This invites one user to a group. The inviter must already be a member.
func groupInviteHandler(db *sql.DB) http.HandlerFunc {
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
		var body GroupInviteBody
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "bad request body"})
			return
		}
		body.Username = strings.TrimSpace(body.Username)
		if body.GroupID <= 0 || body.Username == "" {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "group_id and username are needed"})
			return
		}
		// Inviter must be a member of the group.
		isMember, err := isGroupMember(db, body.GroupID, data.UserID)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could not check membership"})
			return
		}
		if !isMember {
			writeJSON(w, http.StatusForbidden, map[string]string{"error": "you are not in this group"})
			return
		}
		inviteeID, err := getUserIDByUsername(db, body.Username)
		if err != nil {
			if err == sql.ErrNoRows {
				writeJSON(w, http.StatusNotFound, map[string]string{"error": "user was not found"})
				return
			}
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could not read user"})
			return
		}
		if err = sendGroupInvite(db, body.GroupID, data.UserID, inviteeID); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "could not send group invite"})
			return
		}
		writeJSON(w, http.StatusCreated, map[string]string{"message": "group invite sent"})
	}
}

// This accepts one group invite. Only the invitee can accept.
func groupAcceptHandler(db *sql.DB) http.HandlerFunc {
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
		var body GroupAcceptBody
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "bad request body"})
			return
		}
		if body.GroupID <= 0 {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "group_id is needed"})
			return
		}
		if err := acceptGroupInvite(db, body.GroupID, data.UserID); err != nil {
			if err == sql.ErrNoRows {
				writeJSON(w, http.StatusNotFound, map[string]string{"error": "group invite was not found"})
				return
			}
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could not accept group invite"})
			return
		}
		writeJSON(w, http.StatusOK, map[string]string{"message": "group joined"})
	}
}

// This removes the user from the group. If no members remain, the group is deleted.
func leaveGroupHandler(db *sql.DB) http.HandlerFunc {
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
		// Path: /groups/{id}/leave
		path := strings.TrimPrefix(r.URL.Path, "/groups/")
		path = strings.TrimSuffix(path, "/leave")
		path = strings.TrimSpace(path)
		groupID := 0
		if _, err := parseIntPath(path, &groupID); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "bad group id"})
			return
		}
		if err := leaveGroup(db, groupID, data.UserID); err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could not leave group"})
			return
		}
		writeJSON(w, http.StatusOK, map[string]string{"message": "left group"})
	}
}

// This returns messages from one group.
func groupMessagesHandler(db *sql.DB) http.HandlerFunc {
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
		// Path: /groups/{id}/messages
		path := strings.TrimPrefix(r.URL.Path, "/groups/")
		path = strings.TrimSuffix(path, "/messages")
		path = strings.TrimSpace(path)
		groupID := 0
		if _, err := parseIntPath(path, &groupID); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "bad group id"})
			return
		}
		isMember, err := isGroupMember(db, groupID, data.UserID)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could not check membership"})
			return
		}
		if !isMember {
			writeJSON(w, http.StatusForbidden, map[string]string{"error": "you are not in this group"})
			return
		}
		messageList, err := getGroupMessages(db, groupID)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could not get group messages"})
			return
		}
		writeJSON(w, http.StatusOK, messageList)
	}
}

// This marks one group as read for the current user.
func readGroupHandler(db *sql.DB) http.HandlerFunc {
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
		path := strings.TrimPrefix(r.URL.Path, "/groups/")
		path = strings.TrimSuffix(path, "/read")
		path = strings.TrimSpace(path)
		groupID := 0
		if _, err := parseIntPath(path, &groupID); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "bad group id"})
			return
		}
		isMember, err := isGroupMember(db, groupID, data.UserID)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could not check membership"})
			return
		}
		if !isMember {
			writeJSON(w, http.StatusForbidden, map[string]string{"error": "you are not in this group"})
			return
		}
		if err = markGroupRead(db, groupID, data.UserID); err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could not mark group as read"})
			return
		}
		writeJSON(w, http.StatusOK, map[string]string{"message": "group marked as read"})
	}
}

// This is a small helper to parse an integer from a path segment.
func parseIntPath(s string, out *int) (bool, error) {
	n := 0
	for _, c := range s {
		if c < '0' || c > '9' {
			return false, errNotFound
		}
		n = n*10 + int(c-'0')
	}
	if n <= 0 {
		return false, errNotFound
	}
	*out = n
	return true, nil
}

// --- DB helpers for groups ---

// This creates a group and adds the creator as the first member.
func createGroup(db *sql.DB, name string, creatorID int) (Group, error) {
	var group Group
	err := db.QueryRow(
		"INSERT INTO groups (name) VALUES ($1) RETURNING id, name",
		name,
	).Scan(&group.ID, &group.Name)
	if err != nil {
		return group, err
	}
	_, err = db.Exec(
		"INSERT INTO group_members (group_id, user_id) VALUES ($1, $2)",
		group.ID, creatorID,
	)
	return group, err
}

// This checks if a user is in a group.
func isGroupMember(db *sql.DB, groupID int, userID int) (bool, error) {
	var count int
	err := db.QueryRow(
		"SELECT COUNT(*) FROM group_members WHERE group_id = $1 AND user_id = $2",
		groupID, userID,
	).Scan(&count)
	return count > 0, err
}

// This sends a group invite if the invitee is not already a member.
func sendGroupInvite(db *sql.DB, groupID int, inviterID int, inviteeID int) error {
	// Check if already a member.
	isMember, err := isGroupMember(db, groupID, inviteeID)
	if err != nil {
		return err
	}
	if isMember {
		return errFriendExists
	}
	_, err = db.Exec(
		`INSERT INTO group_invites (group_id, inviter_id, invitee_id, status)
		 VALUES ($1, $2, $3, 'pending')
		 ON CONFLICT (group_id, invitee_id) DO NOTHING`,
		groupID, inviterID, inviteeID,
	)
	return err
}

// This accepts a group invite and adds the user to the group.
func acceptGroupInvite(db *sql.DB, groupID int, inviteeID int) error {
	result, err := db.Exec(
		`UPDATE group_invites SET status = 'accepted'
		 WHERE group_id = $1 AND invitee_id = $2 AND status = 'pending'`,
		groupID, inviteeID,
	)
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
	_, err = db.Exec(
		"INSERT INTO group_members (group_id, user_id) VALUES ($1, $2) ON CONFLICT DO NOTHING",
		groupID, inviteeID,
	)
	return err
}

// This removes the user from the group. If 0 members remain, the group is deleted.
func leaveGroup(db *sql.DB, groupID int, userID int) error {
	_, err := db.Exec(
		"DELETE FROM group_members WHERE group_id = $1 AND user_id = $2",
		groupID, userID,
	)
	if err != nil {
		return err
	}
	// Count remaining members.
	var remaining int
	if err = db.QueryRow(
		"SELECT COUNT(*) FROM group_members WHERE group_id = $1",
		groupID,
	).Scan(&remaining); err != nil {
		return err
	}
	if remaining == 0 {
		_, err = db.Exec("DELETE FROM groups WHERE id = $1", groupID)
	}
	return err
}

// This returns all member IDs of a group.
func getGroupMemberIDs(db *sql.DB, groupID int) ([]int, error) {
	rows, err := db.Query(
		"SELECT user_id FROM group_members WHERE group_id = $1",
		groupID,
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

// This marks the latest group message as read for one user.
func markGroupRead(db *sql.DB, groupID int, userID int) error {
	var lastMessageID int
	err := db.QueryRow(
		"SELECT COALESCE(MAX(id), 0) FROM messages WHERE group_id = $1",
		groupID,
	).Scan(&lastMessageID)
	if err != nil {
		return err
	}
	_, err = db.Exec(
		`INSERT INTO group_reads (group_id, user_id, last_message_id)
		 VALUES ($1, $2, $3)
		 ON CONFLICT (group_id, user_id)
		 DO UPDATE SET last_message_id = EXCLUDED.last_message_id`,
		groupID, userID, lastMessageID,
	)
	return err
}

// This returns all messages for one group.
func getGroupMessages(db *sql.DB, groupID int) ([]ChatMessage, error) {
	rows, err := db.Query(
		`SELECT m.id, m.sender_id, u.username, m.group_id, m.content, m.is_read, m.timestamp
		 FROM messages m
		 JOIN users u ON u.id = m.sender_id
		 WHERE group_id = $1
		 ORDER BY timestamp ASC, id ASC`,
		groupID,
	)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	list := []ChatMessage{}
	for rows.Next() {
		var m ChatMessage
		if err = rows.Scan(&m.ID, &m.SenderID, &m.SenderName, &m.GroupID, &m.Content, &m.IsRead, &m.Time); err != nil {
			return nil, err
		}
		list = append(list, m)
	}
	return list, rows.Err()
}

// This returns all pending group invites for the logged in user.
func listGroupInvitesHandler(db *sql.DB) http.HandlerFunc {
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
		invites, err := getPendingGroupInvites(db, data.UserID)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could not get group invites"})
			return
		}
		writeJSON(w, http.StatusOK, invites)
	}
}

// This gets all pending group invites for one user.
func getPendingGroupInvites(db *sql.DB, userID int) ([]GroupInviteItem, error) {
	rows, err := db.Query(`
		SELECT gi.group_id, g.name, gi.inviter_id, u.username
		FROM group_invites gi
		JOIN groups g ON g.id = gi.group_id
		JOIN users u ON u.id = gi.inviter_id
		WHERE gi.invitee_id = $1 AND gi.status = 'pending'
		ORDER BY gi.id ASC`, userID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	list := []GroupInviteItem{}
	for rows.Next() {
		var item GroupInviteItem
		if err = rows.Scan(&item.GroupID, &item.GroupName, &item.InviterID, &item.InviterUsername); err != nil {
			return nil, err
		}
		list = append(list, item)
	}
	return list, rows.Err()
}

// This saves one group message and returns it with id and timestamp.
func saveGroupMessage(db *sql.DB, message *ChatMessage) error {
	return db.QueryRow(
		`INSERT INTO messages (sender_id, group_id, content, timestamp)
		 VALUES ($1, $2, $3, NOW())
		 RETURNING id, timestamp`,
		message.SenderID, message.GroupID, message.Content,
	).Scan(&message.ID, &message.Time)
}

package main

import "time"

// This is a user in the database.
type User struct {
	ID           int    `json:"id"`
	Username     string `json:"username"`
	PasswordHash string `json:"-"`
}

// This is a friend in the friend list with online status and unread count.
type FriendUser struct {
	ID          int    `json:"id"`
	Username    string `json:"username"`
	IsOnline    bool   `json:"is_online"`
	UnreadCount int    `json:"unread_count"`
	LastMessage  string `json:"last_message_content,omitempty"`
	LastSenderID int    `json:"last_message_sender_id,omitempty"`
}

// This is one item in the chat list.
type ChatListItem struct {
	ID          int    `json:"id"`
	Name        string `json:"name"`
	Type        string `json:"type"`
	IsOnline    bool   `json:"is_online,omitempty"`
	UnreadCount int    `json:"unread_count"`
	LastMessage  string `json:"last_message_content,omitempty"`
	LastSenderID int    `json:"last_message_sender_id,omitempty"`
}

// This is the body for register and login.
type AuthBody struct {
	Username string `json:"username"`
	Password string `json:"password"`
}

// This is the body for friend actions.
type FriendBody struct {
	Username string `json:"username"`
}

// This is the answer after login.
type LoginAnswer struct {
	Token string `json:"token"`
}

// This is a chat message.
type ChatMessage struct {
	ID         int       `json:"id,omitempty"`
	SenderID   int       `json:"sender_id"`
	SenderName string    `json:"sender_username,omitempty"`
	ReceiverID int       `json:"receiver_id,omitempty"`
	GroupID    int       `json:"group_id,omitempty"`
	Content    string    `json:"content"`
	IsRead     bool      `json:"is_read"`
	Time       time.Time `json:"timestamp,omitempty"`
}

// This is a group.
type Group struct {
	ID   int    `json:"id"`
	Name string `json:"name"`
}

// This is the body for creating a group.
type CreateGroupBody struct {
	Name string `json:"name"`
}

// This is the body for inviting a user to a group.
type GroupInviteBody struct {
	GroupID  int    `json:"group_id"`
	Username string `json:"username"`
}

// This is the body for accepting a group invite.
type GroupAcceptBody struct {
	GroupID int `json:"group_id"`
}

// This is one socket event.
type SocketEvent struct {
	Type string      `json:"type"`
	Data interface{} `json:"data"`
}

// This is one online status event.
type OnlineStatusData struct {
	UserID   int  `json:"user_id"`
	IsOnline bool `json:"is_online"`
}

// This is one message read event.
type MessageReadData struct {
	ReaderID int `json:"reader_id"`
	SenderID int `json:"sender_id"`
}

// This is one typing status event.
type TypingStatusData struct {
	SenderID       int    `json:"sender_id"`
	ReceiverID     int    `json:"receiver_id,omitempty"`
	GroupID        int    `json:"group_id,omitempty"`
	IsTyping       bool   `json:"is_typing"`
	SenderUsername string `json:"sender_username"`
}

// This is one pending group invite shown to the invitee.
type GroupInviteItem struct {
	GroupID         int    `json:"group_id"`
	GroupName       string `json:"group_name"`
	InviterID       int    `json:"inviter_id"`
	InviterUsername string `json:"inviter_username"`
}

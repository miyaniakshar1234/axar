// ============================================================================
// AXAR Go Auth Middleware — Token-based authentication and RBAC
// From PRD.md: "Secure API access with role-based authorization"
// the character of your code. the character of you.
// ============================================================================

package telemetry

import (
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"strings"
	"sync"
	"time"
)

// ============================================================================
// Role & Permission
// ============================================================================

type Permission string

const (
	PermRead      Permission = "read"
	PermWrite     Permission = "write"
	PermDelete    Permission = "delete"
	PermAdmin     Permission = "admin"
	PermDeploy    Permission = "deploy"
	PermAudit     Permission = "audit"
	PermConfig    Permission = "config"
	PermUserMgmt  Permission = "user_management"
	PermAPIAccess Permission = "api_access"
	PermExport    Permission = "export"
)

type Role struct {
	Name        string
	Description string
	Permissions []Permission
	Priority    int
	IsSystem    bool
	CreatedAt   time.Time
}

func NewRole(name, description string, perms ...Permission) *Role {
	return &Role{
		Name:        name,
		Description: description,
		Permissions: perms,
		Priority:    0,
		IsSystem:    false,
		CreatedAt:   time.Now(),
	}
}

func (r *Role) HasPermission(perm Permission) bool {
	for _, p := range r.Permissions {
		if p == perm || p == PermAdmin {
			return true
		}
	}
	return false
}

func (r *Role) AddPermission(perm Permission) {
	for _, p := range r.Permissions {
		if p == perm {
			return
		}
	}
	r.Permissions = append(r.Permissions, perm)
}

func (r *Role) RemovePermission(perm Permission) {
	for i, p := range r.Permissions {
		if p == perm {
			r.Permissions = append(r.Permissions[:i], r.Permissions[i+1:]...)
			return
		}
	}
}

// ============================================================================
// User / Principal
// ============================================================================

type Principal struct {
	ID          string
	Username    string
	Email       string
	Roles       []*Role
	IsActive    bool
	LastLogin   time.Time
	LoginCount  int
	FailedCount int
	LockedUntil time.Time
	Metadata    map[string]string
	CreatedAt   time.Time
}

func NewPrincipal(id, username, email string) *Principal {
	return &Principal{
		ID:        id,
		Username:  username,
		Email:     email,
		Roles:     make([]*Role, 0),
		IsActive:  true,
		Metadata:  make(map[string]string),
		CreatedAt: time.Now(),
	}
}

func (p *Principal) AssignRole(role *Role) {
	for _, r := range p.Roles {
		if r.Name == role.Name {
			return
		}
	}
	p.Roles = append(p.Roles, role)
}

func (p *Principal) RevokeRole(roleName string) {
	for i, r := range p.Roles {
		if r.Name == roleName {
			p.Roles = append(p.Roles[:i], p.Roles[i+1:]...)
			return
		}
	}
}

func (p *Principal) HasRole(roleName string) bool {
	for _, r := range p.Roles {
		if r.Name == roleName {
			return true
		}
	}
	return false
}

func (p *Principal) HasPermission(perm Permission) bool {
	for _, r := range p.Roles {
		if r.HasPermission(perm) {
			return true
		}
	}
	return false
}

func (p *Principal) IsLocked() bool {
	return !p.LockedUntil.IsZero() && time.Now().Before(p.LockedUntil)
}

func (p *Principal) Lock(duration time.Duration) {
	p.LockedUntil = time.Now().Add(duration)
}

func (p *Principal) Unlock() {
	p.LockedUntil = time.Time{}
	p.FailedCount = 0
}

func (p *Principal) RecordLogin() {
	p.LastLogin = time.Now()
	p.LoginCount++
	p.FailedCount = 0
}

func (p *Principal) RecordFailedLogin() {
	p.FailedCount++
}

// ============================================================================
// Token
// ============================================================================

type TokenType string

const (
	TokenAccess  TokenType = "access"
	TokenRefresh TokenType = "refresh"
	TokenAPI     TokenType = "api"
)

type AuthToken struct {
	Token     string
	Type      TokenType
	Subject   string
	IssuedAt  time.Time
	ExpiresAt time.Time
	Scopes    []string
	Revoked   bool
	IPAddress string
	UserAgent string
}

func (t *AuthToken) IsExpired() bool {
	return time.Now().After(t.ExpiresAt)
}

func (t *AuthToken) IsValid() bool {
	return !t.Revoked && !t.IsExpired()
}

func (t *AuthToken) RemainingSeconds() int64 {
	return int64(time.Until(t.ExpiresAt).Seconds())
}

func (t *AuthToken) HasScope(scope string) bool {
	for _, s := range t.Scopes {
		if s == scope || s == "*" {
			return true
		}
	}
	return false
}

// ============================================================================
// Token Generator
// ============================================================================

type TokenGenerator struct {
	secret []byte
}

func NewTokenGenerator(secret string) *TokenGenerator {
	return &TokenGenerator{secret: []byte(secret)}
}

func (g *TokenGenerator) Generate(subject string, tokenType TokenType, ttl time.Duration, scopes ...string) *AuthToken {
	randomBytes := make([]byte, 32)
	_, _ = rand.Read(randomBytes)

	payload := fmt.Sprintf("%s:%s:%d:%x", subject, tokenType, time.Now().UnixNano(), randomBytes)
	mac := hmac.New(sha256.New, g.secret)
	mac.Write([]byte(payload))
	tokenHash := hex.EncodeToString(mac.Sum(nil))

	return &AuthToken{
		Token:     tokenHash,
		Type:      tokenType,
		Subject:   subject,
		IssuedAt:  time.Now(),
		ExpiresAt: time.Now().Add(ttl),
		Scopes:    scopes,
		Revoked:   false,
	}
}

// ============================================================================
// Auth Store — In-memory token and user store
// ============================================================================

type AuthStore struct {
	mu         sync.RWMutex
	tokens     map[string]*AuthToken
	principals map[string]*Principal
	roles      map[string]*Role
	auditLog   []AuditEntry
	maxAudit   int
}

type AuditEntry struct {
	Timestamp time.Time
	Action    string
	Subject   string
	Resource  string
	Outcome   string
	IP        string
	Details   string
}

func NewAuthStore() *AuthStore {
	store := &AuthStore{
		tokens:     make(map[string]*AuthToken),
		principals: make(map[string]*Principal),
		roles:      make(map[string]*Role),
		auditLog:   make([]AuditEntry, 0, 500),
		maxAudit:   500,
	}
	store.seedDefaultRoles()
	return store
}

func (s *AuthStore) seedDefaultRoles() {
	s.roles["admin"] = &Role{
		Name:        "admin",
		Description: "Full system administrator",
		Permissions: []Permission{PermAdmin},
		IsSystem:    true,
		CreatedAt:   time.Now(),
	}
	s.roles["developer"] = &Role{
		Name:        "developer",
		Description: "Development team member",
		Permissions: []Permission{PermRead, PermWrite, PermAPIAccess},
		IsSystem:    true,
		CreatedAt:   time.Now(),
	}
	s.roles["viewer"] = &Role{
		Name:        "viewer",
		Description: "Read-only access",
		Permissions: []Permission{PermRead},
		IsSystem:    true,
		CreatedAt:   time.Now(),
	}
	s.roles["deployer"] = &Role{
		Name:        "deployer",
		Description: "Deployment permissions",
		Permissions: []Permission{PermRead, PermDeploy},
		IsSystem:    true,
		CreatedAt:   time.Now(),
	}
	s.roles["auditor"] = &Role{
		Name:        "auditor",
		Description: "Audit and compliance access",
		Permissions: []Permission{PermRead, PermAudit, PermExport},
		IsSystem:    true,
		CreatedAt:   time.Now(),
	}
}

func (s *AuthStore) RegisterPrincipal(p *Principal) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.principals[p.ID] = p
}

func (s *AuthStore) GetPrincipal(id string) *Principal {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return s.principals[id]
}

func (s *AuthStore) StoreToken(token *AuthToken) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.tokens[token.Token] = token
}

func (s *AuthStore) ValidateToken(tokenStr string) (*AuthToken, bool) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	token, exists := s.tokens[tokenStr]
	if !exists {
		return nil, false
	}
	return token, token.IsValid()
}

func (s *AuthStore) RevokeToken(tokenStr string) bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	token, exists := s.tokens[tokenStr]
	if !exists {
		return false
	}
	token.Revoked = true
	return true
}

func (s *AuthStore) GetRole(name string) *Role {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return s.roles[name]
}

func (s *AuthStore) AddRole(role *Role) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.roles[role.Name] = role
}

func (s *AuthStore) Audit(action, subject, resource, outcome, ip, details string) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if len(s.auditLog) >= s.maxAudit {
		s.auditLog = s.auditLog[1:]
	}
	s.auditLog = append(s.auditLog, AuditEntry{
		Timestamp: time.Now(),
		Action:    action,
		Subject:   subject,
		Resource:  resource,
		Outcome:   outcome,
		IP:        ip,
		Details:   details,
	})
}

func (s *AuthStore) RevokeAllTokens(subject string) int {
	s.mu.Lock()
	defer s.mu.Unlock()
	count := 0
	for _, token := range s.tokens {
		if token.Subject == subject && !token.Revoked {
			token.Revoked = true
			count++
		}
	}
	return count
}

func (s *AuthStore) CleanExpired() int {
	s.mu.Lock()
	defer s.mu.Unlock()
	count := 0
	for key, token := range s.tokens {
		if token.IsExpired() {
			delete(s.tokens, key)
			count++
		}
	}
	return count
}

// ============================================================================
// Stats
// ============================================================================

type AuthStats struct {
	TotalPrincipals int
	ActivePrincipals int
	LockedPrincipals int
	TotalTokens     int
	ValidTokens     int
	ExpiredTokens   int
	RevokedTokens   int
	TotalRoles      int
	AuditEntries    int
}

func (s *AuthStore) Stats() AuthStats {
	s.mu.RLock()
	defer s.mu.RUnlock()

	stats := AuthStats{
		TotalPrincipals: len(s.principals),
		TotalTokens:     len(s.tokens),
		TotalRoles:      len(s.roles),
		AuditEntries:    len(s.auditLog),
	}

	for _, p := range s.principals {
		if p.IsActive {
			stats.ActivePrincipals++
		}
		if p.IsLocked() {
			stats.LockedPrincipals++
		}
	}

	for _, t := range s.tokens {
		if t.Revoked {
			stats.RevokedTokens++
		} else if t.IsExpired() {
			stats.ExpiredTokens++
		} else {
			stats.ValidTokens++
		}
	}

	return stats
}

// ============================================================================
// Report
// ============================================================================

func FormatAuthReport(s *AuthStore) string {
	stats := s.Stats()
	var sb strings.Builder

	sb.WriteString(strings.Repeat("═", 50) + "\n")
	sb.WriteString("          AXAR AUTH MIDDLEWARE REPORT\n")
	sb.WriteString(strings.Repeat("═", 50) + "\n\n")

	sb.WriteString(fmt.Sprintf("  Principals:  %d (active: %d, locked: %d)\n",
		stats.TotalPrincipals, stats.ActivePrincipals, stats.LockedPrincipals))
	sb.WriteString(fmt.Sprintf("  Tokens:      %d (valid: %d, expired: %d, revoked: %d)\n",
		stats.TotalTokens, stats.ValidTokens, stats.ExpiredTokens, stats.RevokedTokens))
	sb.WriteString(fmt.Sprintf("  Roles:       %d\n", stats.TotalRoles))
	sb.WriteString(fmt.Sprintf("  Audit Log:   %d entries\n", stats.AuditEntries))
	sb.WriteString("\n")

	sb.WriteString("  ── Roles ─────────────────────────────────\n")
	s.mu.RLock()
	for name, role := range s.roles {
		perms := make([]string, len(role.Permissions))
		for i, p := range role.Permissions {
			perms[i] = string(p)
		}
		sys := ""
		if role.IsSystem {
			sys = " [system]"
		}
		sb.WriteString(fmt.Sprintf("  %-12s %s%s\n", name, strings.Join(perms, ", "), sys))
	}
	s.mu.RUnlock()

	sb.WriteString("\n" + strings.Repeat("═", 50) + "\n")
	return sb.String()
}

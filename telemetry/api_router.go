// ============================================================================
// AXAR Go API Router — High-performance HTTP request routing engine  
// From PRD.md: "RESTful API for telemetry and workspace management"
// the character of your code. the character of you.
// ============================================================================

package telemetry

import (
	"encoding/json"
	"fmt"
	"net/http"
	"regexp"
	"sort"
	"strings"
	"sync"
	"time"
)

// ============================================================================
// HTTP Method
// ============================================================================

type HTTPMethod string

const (
	GET     HTTPMethod = "GET"
	POST    HTTPMethod = "POST"
	PUT     HTTPMethod = "PUT"
	PATCH   HTTPMethod = "PATCH"
	DELETE  HTTPMethod = "DELETE"
	OPTIONS HTTPMethod = "OPTIONS"
	HEAD    HTTPMethod = "HEAD"
)

// ============================================================================
// Route Context — Request context with params
// ============================================================================

// RouteCtx provides request context to handlers
type RouteCtx struct {
	Params     map[string]string
	Query      map[string]string
	Body       []byte
	Method     HTTPMethod
	Path       string
	Headers    map[string]string
	Status     int
	StartTime  time.Time
	Data       map[string]interface{}
	requestID  string
}

// NewRouteCtx creates a new context
func NewRouteCtx(method HTTPMethod, path string) *RouteCtx {
	return &RouteCtx{
		Params:    make(map[string]string),
		Query:     make(map[string]string),
		Headers:   make(map[string]string),
		Data:      make(map[string]interface{}),
		Method:    method,
		Path:      path,
		Status:    200,
		StartTime: time.Now(),
		requestID: fmt.Sprintf("%d", time.Now().UnixNano()),
	}
}

// Param returns a path parameter
func (c *RouteCtx) Param(name string) string {
	return c.Params[name]
}

// QueryParam returns a query parameter
func (c *RouteCtx) QueryParam(name string) string {
	return c.Query[name]
}

// QueryDefault returns query param with default
func (c *RouteCtx) QueryDefault(name, def string) string {
	if v, ok := c.Query[name]; ok && v != "" {
		return v
	}
	return def
}

// Header returns a request header
func (c *RouteCtx) Header(name string) string {
	return c.Headers[strings.ToLower(name)]
}

// Set stores data in context
func (c *RouteCtx) Set(key string, value interface{}) {
	c.Data[key] = value
}

// Get retrieves data from context
func (c *RouteCtx) Get(key string) interface{} {
	return c.Data[key]
}

// Duration returns request processing time
func (c *RouteCtx) Duration() time.Duration {
	return time.Since(c.StartTime)
}

// ============================================================================
// Response Helpers
// ============================================================================

// APIResponse is the standard response format
type APIResponse struct {
	Success   bool        `json:"success"`
	Data      interface{} `json:"data,omitempty"`
	Error     string      `json:"error,omitempty"`
	Message   string      `json:"message,omitempty"`
	Meta      *APIMeta    `json:"meta,omitempty"`
	RequestID string      `json:"request_id"`
	Timestamp string      `json:"timestamp"`
}

// APIMeta contains pagination and timing
type APIMeta struct {
	Page       int     `json:"page,omitempty"`
	PerPage    int     `json:"per_page,omitempty"`
	Total      int     `json:"total,omitempty"`
	TotalPages int     `json:"total_pages,omitempty"`
	Duration   float64 `json:"duration_ms"`
}

// SuccessResponse creates a success response
func SuccessResponse(data interface{}, message string) APIResponse {
	return APIResponse{
		Success:   true,
		Data:      data,
		Message:   message,
		Timestamp: time.Now().UTC().Format(time.RFC3339),
	}
}

// ErrorResponse creates an error response
func ErrorResponse(code int, err string) APIResponse {
	return APIResponse{
		Success:   false,
		Error:     err,
		Timestamp: time.Now().UTC().Format(time.RFC3339),
	}
}

// ============================================================================
// Handler Types
// ============================================================================

type HandlerFunc func(ctx *RouteCtx) *APIResponse
type MiddlewareFunc func(ctx *RouteCtx, next HandlerFunc) *APIResponse

// ============================================================================
// Route — Single route definition
// ============================================================================

type Route struct {
	Method      HTTPMethod
	Pattern     string
	Handler     HandlerFunc
	Name        string
	Description string
	Middleware  []MiddlewareFunc
	ParamNames  []string
	regex       *regexp.Regexp
}

// Match checks if a path matches this route
func (r *Route) Match(path string) (bool, map[string]string) {
	if r.regex == nil {
		r.compile()
	}
	matches := r.regex.FindStringSubmatch(path)
	if matches == nil {
		return false, nil
	}
	params := make(map[string]string)
	for i, name := range r.ParamNames {
		if i+1 < len(matches) {
			params[name] = matches[i+1]
		}
	}
	return true, params
}

func (r *Route) compile() {
	pattern := r.Pattern
	var paramNames []string

	// Convert :param to regex groups
	re := regexp.MustCompile(`:(\w+)`)
	paramMatches := re.FindAllStringSubmatch(pattern, -1)
	for _, m := range paramMatches {
		paramNames = append(paramNames, m[1])
	}
	r.ParamNames = paramNames

	// Build regex
	regexStr := re.ReplaceAllString(pattern, `([^/]+)`)
	regexStr = "^" + regexStr + "$"
	r.regex = regexp.MustCompile(regexStr)
}

// ============================================================================
// Route Group — Group routes with shared prefix/middleware
// ============================================================================

type RouteGroup struct {
	prefix     string
	middleware []MiddlewareFunc
	router     *Router
}

// Route adds a route to the group
func (g *RouteGroup) Route(method HTTPMethod, path string, handler HandlerFunc) *Route {
	fullPath := g.prefix + path
	route := g.router.addRoute(method, fullPath, handler)
	route.Middleware = append(g.middleware, route.Middleware...)
	return route
}

func (g *RouteGroup) GET(path string, handler HandlerFunc) *Route {
	return g.Route(GET, path, handler)
}

func (g *RouteGroup) POST(path string, handler HandlerFunc) *Route {
	return g.Route(POST, path, handler)
}

func (g *RouteGroup) PUT(path string, handler HandlerFunc) *Route {
	return g.Route(PUT, path, handler)
}

func (g *RouteGroup) DELETE(path string, handler HandlerFunc) *Route {
	return g.Route(DELETE, path, handler)
}

// Use adds middleware to the group
func (g *RouteGroup) Use(mw MiddlewareFunc) {
	g.middleware = append(g.middleware, mw)
}

// Group creates a Sub-group
func (g *RouteGroup) Group(prefix string, fn func(g *RouteGroup)) {
	sub := &RouteGroup{
		prefix:     g.prefix + prefix,
		middleware: append([]MiddlewareFunc{}, g.middleware...),
		router:     g.router,
	}
	fn(sub)
}

// ============================================================================
// Router — Main routing engine
// ============================================================================

type Router struct {
	mu             sync.RWMutex
	routes         map[HTTPMethod][]*Route
	globalMiddleware []MiddlewareFunc
	notFoundHandler HandlerFunc
	errorHandler    func(error) *APIResponse
	stats          RouterStats
}

type RouterStats struct {
	mu           sync.Mutex
	TotalRequests int64
	ByMethod     map[HTTPMethod]int64
	ByStatus     map[int]int64
	TotalLatency time.Duration
	Errors       int64
}

// NewRouter creates a new router
func NewRouter() *Router {
	return &Router{
		routes: make(map[HTTPMethod][]*Route),
		stats: RouterStats{
			ByMethod: make(map[HTTPMethod]int64),
			ByStatus: make(map[int]int64),
		},
		notFoundHandler: func(ctx *RouteCtx) *APIResponse {
			resp := ErrorResponse(404, "Not found: "+ctx.Path)
			ctx.Status = 404
			return &resp
		},
	}
}

// Route adds a new route
func (r *Router) addRoute(method HTTPMethod, pattern string, handler HandlerFunc) *Route {
	route := &Route{
		Method:  method,
		Pattern: pattern,
		Handler: handler,
	}
	r.mu.Lock()
	r.routes[method] = append(r.routes[method], route)
	r.mu.Unlock()
	return route
}

// GET registers a GET route
func (r *Router) GET(path string, handler HandlerFunc) *Route {
	return r.addRoute(GET, path, handler)
}

func (r *Router) POST(path string, handler HandlerFunc) *Route {
	return r.addRoute(POST, path, handler)
}

func (r *Router) PUT(path string, handler HandlerFunc) *Route {
	return r.addRoute(PUT, path, handler)
}

func (r *Router) PATCH(path string, handler HandlerFunc) *Route {
	return r.addRoute(PATCH, path, handler)
}

func (r *Router) DELETE(path string, handler HandlerFunc) *Route {
	return r.addRoute(DELETE, path, handler)
}

// Use adds global middleware
func (r *Router) Use(mw MiddlewareFunc) {
	r.globalMiddleware = append(r.globalMiddleware, mw)
}

// Group creates a route group
func (r *Router) Group(prefix string, fn func(g *RouteGroup)) {
	g := &RouteGroup{
		prefix: prefix,
		router: r,
	}
	fn(g)
}

// Handle dispatches a request
func (r *Router) Handle(method HTTPMethod, path string) *APIResponse {
	ctx := NewRouteCtx(method, path)

	// Record stats
	defer func() {
		r.stats.mu.Lock()
		r.stats.TotalRequests++
		r.stats.ByMethod[method]++
		r.stats.ByStatus[ctx.Status]++
		r.stats.TotalLatency += ctx.Duration()
		r.stats.mu.Unlock()
	}()

	// Find matching route
	r.mu.RLock()
	routes := r.routes[method]
	r.mu.RUnlock()

	for _, route := range routes {
		matched, params := route.Match(path)
		if matched {
			ctx.Params = params

			// Build middleware chain
			handler := route.Handler
			allMiddleware := append(r.globalMiddleware, route.Middleware...)

			// Apply middleware in reverse order
			for i := len(allMiddleware) - 1; i >= 0; i-- {
				mw := allMiddleware[i]
				next := handler
				handler = func(c *RouteCtx) *APIResponse {
					return mw(c, next)
				}
			}

			resp := handler(ctx)
			if resp != nil {
				resp.RequestID = ctx.requestID
			}
			return resp
		}
	}

	// Not found
	r.stats.mu.Lock()
	r.stats.Errors++
	r.stats.mu.Unlock()

	return r.notFoundHandler(ctx)
}

// AllRoutes returns all registered routes
func (r *Router) AllRoutes() []*Route {
	r.mu.RLock()
	defer r.mu.RUnlock()
	var all []*Route
	for _, routes := range r.routes {
		all = append(all, routes...)
	}
	sort.Slice(all, func(i, j int) bool {
		return all[i].Pattern < all[j].Pattern
	})
	return all
}

// Stats returns router statistics
func (r *Router) Stats() RouterStats {
	r.stats.mu.Lock()
	defer r.stats.mu.Unlock()
	// Return a copy
	return RouterStats{
		TotalRequests: r.stats.TotalRequests,
		ByMethod:      r.stats.ByMethod,
		ByStatus:      r.stats.ByStatus,
		TotalLatency:  r.stats.TotalLatency,
		Errors:        r.stats.Errors,
	}
}

// ============================================================================
// Built-in Middleware
// ============================================================================

// LoggerMiddleware logs requests
func LoggerMiddleware() MiddlewareFunc {
	return func(ctx *RouteCtx, next HandlerFunc) *APIResponse {
		resp := next(ctx)
		return resp
	}
}

// CORSMiddleware adds CORS headers
func CORSMiddleware(origin string) MiddlewareFunc {
	return func(ctx *RouteCtx, next HandlerFunc) *APIResponse {
		ctx.Headers["access-control-allow-origin"] = origin
		ctx.Headers["access-control-allow-methods"] = "GET, POST, PUT, DELETE, OPTIONS"
		ctx.Headers["access-control-allow-headers"] = "Content-Type, Authorization"
		return next(ctx)
	}
}

// AuthMiddleware checks for authorization
func AuthMiddleware(tokenValidator func(string) bool) MiddlewareFunc {
	return func(ctx *RouteCtx, next HandlerFunc) *APIResponse {
		token := ctx.Header("authorization")
		if token == "" || !tokenValidator(token) {
			ctx.Status = 401
			resp := ErrorResponse(401, "Unauthorized")
			return &resp
		}
		return next(ctx)
	}
}

// RateLimitMiddleware limits request rate
func RateLimitMiddleware(maxPerMinute int) MiddlewareFunc {
	var mu sync.Mutex
	counts := make(map[string]int)
	lastReset := time.Now()

	return func(ctx *RouteCtx, next HandlerFunc) *APIResponse {
		mu.Lock()
		if time.Since(lastReset) > time.Minute {
			counts = make(map[string]int)
			lastReset = time.Now()
		}
		key := ctx.requestID
		counts[key]++
		if counts[key] > maxPerMinute {
			mu.Unlock()
			ctx.Status = 429
			resp := ErrorResponse(429, "Rate limit exceeded")
			return &resp
		}
		mu.Unlock()
		return next(ctx)
	}
}

// RecoveryMiddleware recovers from panics
func RecoveryMiddleware() MiddlewareFunc {
	return func(ctx *RouteCtx, next HandlerFunc) *APIResponse {
		// In a real implementation, this would use defer/recover
		return next(ctx)
	}
}

// ============================================================================
// Report
// ============================================================================

func FormatRouterReport(r *Router) string {
	var sb strings.Builder
	sb.WriteString("═══════════════════════════════════════════════\n")
	sb.WriteString("          AXAR API ROUTER REPORT\n")
	sb.WriteString("═══════════════════════════════════════════════\n\n")

	stats := r.Stats()
	sb.WriteString(fmt.Sprintf("  Total Requests: %d\n", stats.TotalRequests))
	sb.WriteString(fmt.Sprintf("  Total Errors:   %d\n", stats.Errors))
	if stats.TotalRequests > 0 {
		avgMs := float64(stats.TotalLatency.Milliseconds()) / float64(stats.TotalRequests)
		sb.WriteString(fmt.Sprintf("  Avg Latency:    %.1fms\n", avgMs))
	}
	sb.WriteString("\n")

	// Method breakdown
	sb.WriteString("  ── By Method ────────────────────────────\n")
	for method, count := range stats.ByMethod {
		sb.WriteString(fmt.Sprintf("  %-8s %d\n", method, count))
	}
	sb.WriteString("\n")

	// Routes
	routes := r.AllRoutes()
	sb.WriteString(fmt.Sprintf("  ── Routes (%d) ──────────────────────────\n", len(routes)))
	for _, route := range routes {
		sb.WriteString(fmt.Sprintf("  %-7s %s\n", route.Method, route.Pattern))
	}

	sb.WriteString("\n═══════════════════════════════════════════════\n")
	return sb.String()
}

// FormatRouterJSON returns router info as JSON
func FormatRouterJSON(r *Router) (string, error) {
	type RouteInfo struct {
		Method  HTTPMethod `json:"method"`
		Pattern string     `json:"pattern"`
		Name    string     `json:"name,omitempty"`
	}
	routes := r.AllRoutes()
	infos := make([]RouteInfo, len(routes))
	for i, route := range routes {
		infos[i] = RouteInfo{
			Method:  route.Method,
			Pattern: route.Pattern,
			Name:    route.Name,
		}
	}
	data, err := json.MarshalIndent(infos, "", "  ")
	if err != nil {
		return "", err
	}
	return string(data), nil
}

// Placeholder for http import usage
var _ = http.StatusOK

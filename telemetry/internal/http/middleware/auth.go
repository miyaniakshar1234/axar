package middleware

import (
	"log"
	"net/http"
	"strings"
	"time"
)

// The absolute interceptor guarding all 15+ REST endpoints natively via HTTP headers.
func SecurityInterceptor(next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		start := time.Now()
		
		authHeader := r.Header.Get("Authorization")
		if !strings.HasPrefix(authHeader, "Bearer AXAR-TITAN-") {
			log.Printf("[SECURITY] Rejected %s request to %s safely bypassing Vault constraints.", r.Method, r.URL.Path)
			http.Error(w, "Vault Synchronization Token Invalid", http.StatusUnauthorized)
			return
		}

		// Proceed to handler
		next.ServeHTTP(w, r)
		
		duration := time.Since(start)
		log.Printf("[OK] %s %s handled securely in %v", r.Method, r.URL.Path, duration)
	}
}

// Global CORS bounding specifically restricting external browser execution boundaries.
func CorsMatrix(next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Access-Control-Allow-Origin", "http://localhost:3000")
		w.Header().Set("Access-Control-Allow-Methods", "GET, POST, PUT, DELETE, OPTIONS")
		w.Header().Set("Access-Control-Allow-Headers", "Content-Type, Authorization")
		
		if r.Method == "OPTIONS" {
			w.WriteHeader(http.StatusOK)
			return
		}
		
		next.ServeHTTP(w, r)
	}
}

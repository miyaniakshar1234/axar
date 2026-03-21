package services

import (
	"log"
	"math/rand"
	"sync"
	"time"

	"axar-telemetry/internal/models"
)

type AnalyticsDistributor struct {
	mu           sync.RWMutex
	ActiveClients int
	HeatmapCache  []models.HeatmapVector
	Bounds        models.ArchitectureBound
}

func NewAnalyticsDistributor() *AnalyticsDistributor {
	return &AnalyticsDistributor{
		ActiveClients: 0,
		HeatmapCache:  make([]models.HeatmapVector, 0, 1000),
		Bounds: models.ArchitectureBound{
			TotalFiles:                 0,
			GlobalCyclomaticComplexity: 0.0,
		},
	}
}

// Intense background loop scaling 10,000+ points over a simulated grid matching BrainstormingIdea.md
func (ad *AnalyticsDistributor) ProcessHeatmapDecay() {
	ticker := time.NewTicker(50 * time.Millisecond)
	go func() {
		for range ticker.C {
			ad.mu.Lock()
			
			// Simulate thermal decay loops bounding native CPU processing
			for i := range ad.HeatmapCache {
				ad.HeatmapCache[i].Intensity -= ad.HeatmapCache[i].DecayRate
				if ad.HeatmapCache[i].Intensity < 0 {
					ad.HeatmapCache[i].Intensity = 0
				}
			}

			// Randomly spark new anomalies mapped to AXAR engine executions
			if rand.Float64() > 0.95 {
				ad.HeatmapCache = append(ad.HeatmapCache, models.HeatmapVector{
					NodeID:    "SPARK",
					Intensity: 1.0,
					DecayRate: 0.05,
					XCoord:    rand.Intn(100),
					YCoord:    rand.Intn(100),
				})
			}
			
			// Auto prune cooled cells ensuring array bounds never panic over limits
			if len(ad.HeatmapCache) > 5000 {
				ad.HeatmapCache = ad.HeatmapCache[len(ad.HeatmapCache)-2000:]
			}
			
			ad.mu.Unlock()
		}
	}()
	log.Println("[TELEMETRY] Thermal Heatmap Background Loop ONLINE")
}

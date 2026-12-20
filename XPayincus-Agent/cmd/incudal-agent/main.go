package main

import (
	"context"
	"flag"
	"fmt"
	"log"
	"os"
	"os/signal"
	"path/filepath"
	"sync/atomic"
	"syscall"
	"time"

	"github.com/XiaoLong-Taiwan/XPayincus-Agent/internal/config"
	"github.com/XiaoLong-Taiwan/XPayincus-Agent/internal/panel"
	"github.com/XiaoLong-Taiwan/XPayincus-Agent/internal/report"
	"github.com/XiaoLong-Taiwan/XPayincus-Agent/internal/tunnel"
	"github.com/XiaoLong-Taiwan/XPayincus-Agent/internal/upgrade"
)

var version = "v1.0.42"
var operationStatePath string

func main() {
	configPath := flag.String("config", "/etc/incudal-agent/config.yaml", "agent config file")
	once := flag.Bool("once", false, "send one heartbeat and exit")
	showVersion := flag.Bool("version", false, "print agent version and exit")
	flag.Parse()
	if *showVersion {
		fmt.Println(version)
		return
	}

	cfg, err := config.Load(*configPath)
	if err != nil {
		log.Fatalf("load config: %v", err)
	}

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	operationStatePath = filepath.Join(cfg.StateDir, "upgrade.json")
	report.StartCollector(ctx, cfg.MonitoringInterval)
	client := panel.New(cfg)
	if *once {
		if _, err := sendHeartbeat(ctx, client, cfg.HeartbeatIntervalSeconds); err != nil {
			log.Fatalf("heartbeat: %v", err)
		}
		return
	}

	go tunnel.Run(ctx, cfg)
	go sendRealtimeMonitoring(ctx, client, cfg.MonitoringIntervalSeconds, cfg.MonitoringInterval)
	hostSampler := &report.HostRealtimeSampler{}
	go runHostRealtime(ctx, 3*time.Second, hostSampler.Sample, client.HostRealtimeMonitoring)
	log.Printf("incudal-agent started: panel=%s heartbeat=%s monitoring=%s", cfg.PanelURL, cfg.HeartbeatInterval, cfg.MonitoringInterval)
	upgradeRunner := upgrade.DefaultRunner(cfg)
	var upgradeInProgress atomic.Bool
	heartbeatLogState := newHeartbeatLogState()
	if result, err := sendHeartbeat(ctx, client, cfg.HeartbeatIntervalSeconds); err != nil {
		heartbeatLogState.logFailure(err)
	} else {
		heartbeatLogState.logSuccess(result)
		scheduleAgentUpgrade(ctx, upgradeRunner, result, &upgradeInProgress)
	}

	ticker := time.NewTicker(cfg.HeartbeatInterval)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			log.Printf("incudal-agent stopped")
			return
		case <-ticker.C:
			if result, err := sendHeartbeat(ctx, client, cfg.HeartbeatIntervalSeconds); err != nil {
				heartbeatLogState.logFailure(err)
			} else {
				heartbeatLogState.logSuccess(result)
				scheduleAgentUpgrade(ctx, upgradeRunner, result, &upgradeInProgress)
			}
		}
	}
}

func sendRealtimeMonitoring(ctx context.Context, client *panel.Client, intervalSeconds int, interval time.Duration) {
	send := func() {
		if err := client.RealtimeMonitoring(ctx, report.RealtimeInstancePayload(intervalSeconds)); err != nil {
			log.Printf("realtime monitoring failed: %v", err)
		}
	}
	send()
	ticker := time.NewTicker(interval)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			send()
		}
	}
}

func sendHeartbeat(ctx context.Context, client *panel.Client, heartbeatIntervalSeconds int) (panel.HeartbeatResult, error) {
	payload := report.HeartbeatPayload(version, heartbeatIntervalSeconds)
	if state, err := upgrade.ReadOperation(operationStatePath, version); err == nil && state != nil {
		payload["upgradeStatus"] = state
	}
	result, err := client.Heartbeat(ctx, payload)
	if err != nil {
		return result, err
	}
	if resources, ok := payload["resources"].(map[string]any); ok && resources["memoryTotalMb"] != nil {
		if err := upgrade.ConfirmHealthy(operationStatePath, version); err != nil {
			log.Printf("persist upgrade health confirmation failed")
		}
	}
	return result, nil
}

type heartbeatLogState struct {
	successCount   int64
	failureCount   int64
	lastSuccessLog time.Time
	lastFailureLog time.Time
}

func newHeartbeatLogState() *heartbeatLogState {
	return &heartbeatLogState{}
}

func (state *heartbeatLogState) logSuccess(result panel.HeartbeatResult) {
	state.successCount++
	upgradeAvailable := result.Upgrade != nil && result.Upgrade.Available
	now := time.Now()
	if state.successCount == 1 || upgradeAvailable || now.Sub(state.lastSuccessLog) >= 10*time.Minute {
		log.Printf("heartbeat ok: status=%d latencyMs=%d upgrade=%t count=%d", result.StatusCode, result.LatencyMs, upgradeAvailable, state.successCount)
		state.lastSuccessLog = now
	}
}

func (state *heartbeatLogState) logFailure(err error) {
	state.failureCount++
	now := time.Now()
	if state.failureCount == 1 || now.Sub(state.lastFailureLog) >= time.Minute {
		log.Printf("heartbeat failed: %v count=%d", err, state.failureCount)
		state.lastFailureLog = now
	}
}

func scheduleAgentUpgrade(ctx context.Context, runner *upgrade.Runner, result panel.HeartbeatResult, upgradeInProgress *atomic.Bool) {
	if result.Upgrade == nil || !result.Upgrade.Available {
		return
	}
	if !upgradeInProgress.CompareAndSwap(false, true) {
		log.Printf("agent upgrade already scheduled: version=%s", result.Upgrade.Version)
		return
	}

	instruction := *result.Upgrade
	proceed, err := runner.Schedule(instruction, version)
	if err != nil || !proceed {
		upgradeInProgress.Store(false)
		if err != nil {
			log.Printf("persist agent upgrade schedule failed")
		}
		return
	}
	log.Printf("agent upgrade scheduled: version=%s", instruction.Version)
	go func() {
		defer upgradeInProgress.Store(false)

		if delay := upgrade.RandomJitter(5 * time.Minute); delay > 0 {
			timer := time.NewTimer(delay)
			select {
			case <-ctx.Done():
				timer.Stop()
				return
			case <-timer.C:
			}
		}

		upgradeCtx, cancel := context.WithTimeout(context.Background(), 10*time.Minute)
		defer cancel()
		if err := runner.Apply(upgradeCtx, instruction, version); err != nil {
			log.Printf("agent upgrade failed: version=%s error=%v", instruction.Version, err)
			return
		}
		log.Printf("agent upgrade applied: version=%s", instruction.Version)
	}()
}

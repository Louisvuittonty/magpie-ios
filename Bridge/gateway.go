package main

import (
	"crypto/rand"
	"crypto/subtle"
	"encoding/hex"
	"fmt"
	"github.com/yetone/magpie/internal/gateway"
	"github.com/yetone/magpie/internal/provider"
	"io"
	"log"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"runtime/debug"
	"strings"
	"sync/atomic"
	"time"
)

type command struct {
	Op, Dir, Key, Period string
	Port                 int
	Item                 endpoint
}
type result struct {
	Error     string     `json:"error,omitempty"`
	Usage     totals     `json:"usage"`
	Models    []string   `json:"models"`
	Running   bool       `json:"running"`
	Port      int        `json:"port"`
	Started   int64      `json:"started"`
	Key       string     `json:"key,omitempty"`
	Providers []endpoint `json:"providers"`
	Calls     []activity `json:"calls"`
}
type activity struct {
	ID     uint64 `json:"id"`
	Date   int64  `json:"date"`
	Model  string `json:"model"`
	Source string `json:"source"`
	Status int    `json:"status"`
	Millis int64  `json:"ms"`
	Input  int    `json:"input"`
	Output int    `json:"output"`
}

var engine *gateway.Server
var server *http.Server
var serving atomic.Pointer[http.Server]
var access atomic.Value
var keyFile string
var port = 3425
var started int64

func rotate() error {
	var raw [32]byte
	if _, err := rand.Read(raw[:]); err != nil {
		return err
	}
	k := "mp-" + hex.EncodeToString(raw[:])
	if err := os.WriteFile(keyFile+".tmp", []byte(k), 0600); err != nil {
		return err
	}
	if err := os.Rename(keyFile+".tmp", keyFile); err != nil {
		return err
	}
	access.Store(k)
	return nil
}
func prepare(dir string) error {
	if !filepath.IsAbs(dir) {
		return os.ErrInvalid
	}
	debug.SetMemoryLimit(180 << 20)
	log.SetOutput(io.Discard)
	for _, x := range []string{"CONFIG", "DATA", "STATE", "CACHE"} {
		d := filepath.Join(dir, strings.ToLower(x))
		if err := os.MkdirAll(d, 0700); err != nil {
			return err
		}
		if err := os.Setenv("XDG_"+x+"_HOME", d); err != nil {
			return err
		}
	}
	os.Setenv("MAGPIE_NO_ACCOUNTS", "1")
	os.Setenv("MAGPIE_NO_KEYCHAIN", "1")
	os.Setenv("MAGPIE_NO_STATS", "1")
	keyFile = filepath.Join(dir, "local-access")
	if k, err := os.ReadFile(keyFile); err == nil && len(k) == 67 && strings.HasPrefix(string(k), "mp-") {
		access.Store(string(k))
	} else if os.IsNotExist(err) {
		if err := rotate(); err != nil {
			return err
		}
	} else {
		return os.ErrPermission
	}
	privacy := func() bool { return true }
	gateway.InGatewayMode.Store(&privacy)
	engine = newGateway()
	return nil
}

// This gate is outside Magpie's router. No desktop administration, remote
// management, diagnostics or discovery endpoints are exposed to other apps.
func restrict(next http.Handler, addr string) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Cache-Control", "no-store")
		token := strings.TrimPrefix(r.Header.Get("Authorization"), "Bearer ")
		if token == "" {
			token = r.Header.Get("X-Api-Key")
		}
		if r.Host != addr || r.Header.Get("Origin") != "" || subtle.ConstantTimeCompare([]byte(token), []byte(access.Load().(string))) != 1 {
			http.Error(w, "A local Magpie key is required", 401)
			return
		}
		switch r.Method + " " + r.URL.Path {
		case "GET /v1/models", "POST /v1/chat/completions", "POST /v1/responses", "POST /v1/messages", "POST /v1/messages/count_tokens", "POST /v1/embeddings":
		default:
			http.NotFound(w, r)
			return
		}
		r.Header.Del("X-Api-Key")
		r.Header.Del("Proxy-Authorization")
		r.Header.Set("Authorization", "Bearer "+gateway.Token)
		r.Body = http.MaxBytesReader(w, r.Body, 32<<20)
		next.ServeHTTP(w, r)
	})
}
func start(n int) string {
	if n < 1024 || n > 65535 {
		return "请输入 1024 到 65535 之间的端口。"
	}
	if serving.Load() != nil && n == port {
		return ""
	}
	addr := fmt.Sprintf("127.0.0.1:%d", n)
	h := restrict(engine.Handler(), addr)
	ln, err := net.Listen("tcp4", addr)
	if err != nil {
		return "无法监听此端口。请在设置中选择其他端口。"
	}
	if server != nil {
		server.Close()
	}
	os.Setenv("MAGPIE_ADDR", addr)
	port = n
	started = time.Now().Unix()
	server = &http.Server{Handler: h, ReadHeaderTimeout: 8 * time.Second, IdleTimeout: 65 * time.Second, MaxHeaderBytes: 65536}
	serving.Store(server)
	go func(s *http.Server) { defer serving.CompareAndSwap(s, nil); s.Serve(ln) }(server)
	return ""
}

func run(c command) (out result) {
	out.Usage.Bars = []int{}
	if engine == nil {
		if err := prepare(c.Dir); err != nil {
			out.Error = "无法打开本机配置文件，请解锁设备重试。"
			return
		}
	}
	switch c.Op {
	case "start":
		out.Error = start(c.Port)
	case "stop":
		if server != nil {
			server.Close()
			serving.Store(nil)
			server = nil
		}
		started = 0
	case "rotate":
		if err := rotate(); err != nil {
			out.Error = "无法重置密钥。"
		}
	case "access":
		out.Key = access.Load().(string)
		return
	case "save", "toggle", "delete":
		out.Error = modify(c)
	case "status":
	default:
		out.Error = "未知操作。"
		return
	}
	out.Running = serving.Load() != nil
	out.Usage = stats(c.Period)
	out.Models = append([]string{}, provider.IDs()...)
	out.Port = port
	out.Started = started
	out.Providers = []endpoint{}
	out.Calls = []activity{}
	for _, p := range provider.All() {
		if p.Account == nil {
			out.Providers = append(out.Providers, summary(p))
		}
	}
	for _, a := range engine.Recent() {
		out.Calls = append(out.Calls, activity{a.ID, a.Time.Unix(), a.Model, a.Provider, a.Status, a.Millis, a.Usage.Input, a.Usage.Output})
	}
	return
}

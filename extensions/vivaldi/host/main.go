package main

import (
	"bytes"
	"encoding/binary"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strconv"
	"time"
)

const hostName = "com.flclashx.browser"
const extensionOrigin = "chrome-extension://fdohldkphnipaphfpgfekfgaeagfajdd/"
const maxMessage = 4096

type request struct {
	Command string `json:"command"`
	Origin  string `json:"origin,omitempty"`
}

type reply struct {
	State    string `json:"state,omitempty"`
	Error    string `json:"error,omitempty"`
	Username string `json:"username,omitempty"`
	Password string `json:"password,omitempty"`
}

type endpoint struct {
	Port  int    `json:"port"`
	Token string `json:"token"`
}

func main() {
	if len(os.Args) == 2 && os.Args[1] == "register" {
		if err := register(); err != nil {
			fmt.Fprintln(os.Stderr, err)
			os.Exit(1)
		}
		return
	}
	if len(os.Args) < 2 || os.Args[1] != extensionOrigin {
		os.Exit(1)
	}
	writeReply(os.Stdout, serve(os.Stdin))
}

func serve(input io.Reader) reply {
	var size uint32
	if err := binary.Read(input, binary.LittleEndian, &size); err != nil || size == 0 || size > maxMessage {
		return reply{Error: "invalid_request"}
	}
	message := make([]byte, size)
	if _, err := io.ReadFull(input, message); err != nil {
		return reply{Error: "invalid_request"}
	}
	var command request
	if err := json.Unmarshal(message, &command); err != nil {
		return reply{Error: "invalid_request"}
	}
	switch command.Command {
	case "status", "connect", "disconnect", "direct_prepare", "direct_stop":
		if command.Origin == "" {
			return execute(command)
		}
	case "direct_open":
		if len(command.Origin) > 0 && len(command.Origin) <= 2048 {
			return execute(command)
		}
	}
	return reply{Error: "invalid_request"}
}

func writeReply(out io.Writer, response reply) {
	data, err := json.Marshal(response)
	if err != nil {
		return
	}
	if binary.Write(out, binary.LittleEndian, uint32(len(data))) == nil {
		_, _ = out.Write(data)
	}
}

func execute(command request) reply {
	directory, err := bridgeDirectory()
	if err != nil {
		return reply{Error: "client_unavailable"}
	}
	file, err := os.Open(filepath.Join(directory, "endpoint.json"))
	if err != nil {
		return reply{Error: "client_unavailable"}
	}
	info, err := file.Stat()
	if err != nil || !info.Mode().IsRegular() ||
		(runtime.GOOS == "darwin" && info.Mode().Perm()&0077 != 0) {
		file.Close()
		return reply{Error: "client_unavailable"}
	}
	data, err := io.ReadAll(io.LimitReader(file, maxMessage+1))
	file.Close()
	var server endpoint
	if err != nil || len(data) > maxMessage || json.Unmarshal(data, &server) != nil ||
		server.Port < 1 || server.Port > 65535 || len(server.Token) != 64 {
		return reply{Error: "client_unavailable"}
	}

	target := url.URL{
		Scheme: "http",
		Host:   "127.0.0.1:" + strconv.Itoa(server.Port),
		Path:   "/" + command.Command,
	}
	if command.Origin != "" {
		target.RawQuery = url.Values{"origin": {command.Origin}}.Encode()
	}
	call, err := http.NewRequest(http.MethodPost, target.String(), bytes.NewReader(nil))
	if err != nil {
		return reply{Error: "client_unavailable"}
	}
	call.Header.Set("Authorization", "Bearer "+server.Token)
	client := &http.Client{
		Timeout:   12 * time.Second,
		Transport: &http.Transport{DisableKeepAlives: true},
		CheckRedirect: func(*http.Request, []*http.Request) error {
			return http.ErrUseLastResponse
		},
	}
	response, err := client.Do(call)
	if err != nil {
		return reply{Error: "client_unavailable"}
	}
	defer response.Body.Close()
	var result reply
	data, err = io.ReadAll(io.LimitReader(response.Body, maxMessage+1))
	if response.StatusCode != http.StatusOK || err != nil || len(data) > maxMessage ||
		json.Unmarshal(data, &result) != nil {
		return reply{Error: "client_unavailable"}
	}
	return result
}

func bridgeDirectory() (string, error) {
	switch runtime.GOOS {
	case "darwin":
		home, err := os.UserHomeDir()
		return filepath.Join(home, "Library", "Application Support", "FlClashX Browser Bridge"), err
	case "windows":
		base := os.Getenv("LOCALAPPDATA")
		if !filepath.IsAbs(base) {
			return "", errors.New("LOCALAPPDATA is unavailable")
		}
		return filepath.Join(base, "FlClashX Browser Bridge"), nil
	default:
		return "", errors.New("the browser host supports macOS and Windows")
	}
}

func register() error {
	executable, err := os.Executable()
	if err != nil {
		return err
	}
	directory, err := bridgeDirectory()
	if err != nil {
		return err
	}
	if runtime.GOOS == "darwin" {
		home, err := os.UserHomeDir()
		if err != nil {
			return err
		}
		directory = filepath.Join(home, "Library", "Application Support", "Vivaldi", "NativeMessagingHosts")
	}
	if err := os.MkdirAll(directory, 0700); err != nil {
		return err
	}
	manifest, err := json.MarshalIndent(map[string]any{
		"name":            hostName,
		"description":     "FlClashX browser bridge",
		"type":            "stdio",
		"path":            executable,
		"allowed_origins": []string{extensionOrigin},
	}, "", "  ")
	if err != nil {
		return err
	}
	path := filepath.Join(directory, hostName+".json")
	if err := os.WriteFile(path, manifest, 0600); err != nil {
		return err
	}
	if runtime.GOOS == "windows" {
		key := `HKCU\Software\Google\Chrome\NativeMessagingHosts\` + hostName
		output, err := exec.Command("reg.exe", "ADD", key, "/ve", "/t", "REG_SZ", "/d", path, "/f").CombinedOutput()
		if err != nil {
			return fmt.Errorf("register native messaging host: %w (%s)", err, output)
		}
	}
	fmt.Println(path)
	return nil
}

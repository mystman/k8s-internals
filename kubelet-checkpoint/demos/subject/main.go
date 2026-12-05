// subject holds four kinds of runtime state that only exist in the process:
// an in-memory counter, an open file descriptor, an established TCP connection,
// and a child process. It prints one status line per second so a checkpoint /
// restore round trip can be judged from the container log alone.
//
//	subject serve   -- TCP peer, echoes a line every 2s
//	subject run     -- the checkpoint subject
package main

import (
	"bufio"
	"flag"
	"fmt"
	"net"
	"os"
	"os/exec"
	"syscall"
	"time"
)

func serve() {
	ln, err := net.Listen("tcp", ":9000")
	if err != nil {
		panic(err)
	}
	fmt.Println("peer listening on :9000")
	for {
		c, err := ln.Accept()
		if err != nil {
			continue
		}
		go func(c net.Conn) {
			defer c.Close()
			for i := 0; ; i++ {
				if _, err := fmt.Fprintf(c, "beat %d\n", i); err != nil {
					return
				}
				time.Sleep(2 * time.Second)
			}
		}(c)
	}
}

var (
	wantFile  = flag.Bool("file", false, "hold an open file descriptor")
	wantChild = flag.Bool("child", false, "fork a child process")
	wantTCP   = flag.Bool("tcp", false, "hold an established TCP connection")
	secret    = flag.String("secret", "", "hold this string in memory only; never written to disk")
	allocMB   = flag.Int("alloc", 0, "allocate and touch this many MiB of anonymous memory")
)

func run() {
	peer := os.Getenv("PEER")
	if peer == "" {
		peer = "peer:9000"
	}

	// 0. optional ballast: anonymous memory, touched so it is resident
	var ballast []byte
	if *allocMB > 0 {
		ballast = make([]byte, *allocMB<<20)
		for i := 0; i < len(ballast); i += 4096 {
			ballast[i] = byte(i)
		}
		fmt.Printf("BALLAST %d MiB resident\n", *allocMB)
	}
	_ = ballast

	// 1. in-memory counter — exists nowhere on disk
	counter := 0

	// 5. a secret held only in process memory. It is never written to a file,
	// never logged, and never placed in the environment.
	sv := *secret
	if sv == "" {
		sv = os.Getenv("SECRET_VALUE")
	}
	var held []byte
	if sv != "" {
		held = []byte(sv)
		fmt.Printf("SECRET-LOADED len=%d (value never printed)\n", len(held))
	}
	_ = held

	// 2. an open file descriptor, written before any checkpoint
	var f *os.File
	if *wantFile {
		if h, ferr := os.Create("/held.txt"); ferr == nil {
			f = h
			fmt.Fprintln(f, "written-before-checkpoint")
			f.Sync()
		}
	}

	// 3. an established TCP connection to the peer
	var conn net.Conn
	var rd *bufio.Reader
	for attempt := 0; *wantTCP && attempt < 20 && conn == nil; attempt++ {
		c, err := net.DialTimeout("tcp", peer, 3*time.Second)
		if err != nil {
			time.Sleep(time.Second)
			continue
		}
		conn = c
		rd = bufio.NewReader(c)
		go func() {
			for {
				if _, err := rd.ReadString('\n'); err != nil {
					return
				}
			}
		}()
	}

	// 4. a child process
	var child *exec.Cmd
	if *wantChild {
		child = exec.Command("/proc/self/exe", "sleeper")
		_ = child.Start()
	}

	fmt.Printf("BOOT pid=%d child=%d fd=%v peer=%v\n",
		os.Getpid(), childPid(child), f != nil, conn != nil)

	for {
		counter++
		fmt.Printf("tick=%d child=%s fd=%s tcp=%s\n",
			counter, childState(child), fdState(f), tcpState(conn))
		time.Sleep(time.Second)
	}
}

func childPid(c *exec.Cmd) int {
	if c != nil && c.Process != nil {
		return c.Process.Pid
	}
	return -1
}

func childState(c *exec.Cmd) string {
	if c == nil || c.Process == nil {
		return "none"
	}
	// signal 0 probes liveness without delivering anything
	if err := c.Process.Signal(syscall.Signal(0)); err != nil {
		return "DEAD"
	}
	return fmt.Sprintf("alive(%d)", c.Process.Pid)
}

func fdState(f *os.File) string {
	if f == nil {
		return "none"
	}
	if _, err := f.WriteString("."); err != nil {
		return "BROKEN"
	}
	return fmt.Sprintf("ok(%d)", f.Fd())
}

func tcpState(c net.Conn) string {
	if c == nil {
		return "none"
	}
	if err := c.SetWriteDeadline(time.Now().Add(2 * time.Second)); err != nil {
		return "BROKEN"
	}
	if _, err := c.Write([]byte("p\n")); err != nil {
		return "BROKEN"
	}
	return "ok(" + c.LocalAddr().String() + ")"
}

func main() {
	mode := "run"
	if len(os.Args) > 1 {
		mode = os.Args[1]
	}
	if len(os.Args) > 1 {
		_ = flag.CommandLine.Parse(os.Args[2:])
	}
	switch mode {
	case "serve":
		serve()
	case "sleeper":
		select {}
	default:
		run()
	}
}

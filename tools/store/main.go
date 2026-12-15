package main

import (
	"flag"
	"fmt"
	"net/http"
	"os"
	"strings"
	"time"
)

func main() {
	if err := run(); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func run() error {
	publish := flag.Bool("publish", false, "publish from the master push workflow")
	out := flag.String("out", "", "keep dry-run files in a new directory relative to repository root")
	ref := flag.String("commit", "", "full local commit hash for an offline dry run (defaults to HEAD)")
	flag.Parse()
	if flag.NArg() != 0 {
		return fmt.Errorf("unexpected arguments")
	}
	dir, err := git("rev-parse", "--show-toplevel")
	if err != nil {
		return err
	}
	if err = os.Chdir(strings.TrimSpace(string(dir))); err != nil {
		return err
	}
	head, err := git("rev-parse", "HEAD")
	if err != nil {
		return err
	}
	commit := strings.TrimSpace(string(head))
	if *publish {
		if *ref != "" || *out != "" || os.Getenv("GITHUB_ACTIONS") != "true" ||
			os.Getenv("GITHUB_EVENT_NAME") != "push" || os.Getenv("GITHUB_REF") != "refs/heads/master" ||
			os.Getenv("GITHUB_REPOSITORY") != repository || os.Getenv("GITHUB_TOKEN") == "" {
			return fmt.Errorf("publishing requires the store master push workflow and no dry-run options")
		}
	} else if *ref != "" {
		commit = *ref
	}
	if !fullSHA.MatchString(commit) {
		return fmt.Errorf("expected full source commit SHA")
	}
	if *out == "" {
		*out, err = os.MkdirTemp("", "store-")
		if err != nil {
			return err
		}
		defer os.RemoveAll(*out)
	} else if err = os.Mkdir(*out, 0o755); err != nil {
		return err
	}

	b := newBuild(commit, *out)
	if err := readPlugins(commit, b.add); err != nil {
		return err
	}
	if err := b.finish(); err != nil {
		return err
	}
	if *publish {
		g := github{client: &http.Client{Timeout: 5 * time.Minute}, token: os.Getenv("GITHUB_TOKEN"), writeInterval: time.Second}
		return g.publish(b, os.Getenv("STORE_PUSH_BEFORE"))
	}
	return nil
}

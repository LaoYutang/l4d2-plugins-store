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
	maxWorkers := 4
	workers := flag.Int("workers", maxWorkers, "parallel ZIP workers (1 for serial packaging)")
	flag.Parse()
	if *workers < 1 || *workers > maxWorkers {
		return fmt.Errorf("workers must be between 1 and %d", maxWorkers)
	}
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
	tag, err := commitTag(commit)
	if err != nil {
		return err
	}
	keep := *out != ""
	if keep {
		err = os.Mkdir(*out, 0o755)
	} else {
		*out, err = os.MkdirTemp("", "store-")
	}
	if err != nil {
		return err
	}
	complete := false
	defer func() {
		if !keep || !complete {
			os.RemoveAll(*out)
		}
	}()

	start := time.Now()
	b := newBuild(commit, *out)
	if err := b.pack(*workers, readPlugins); err != nil {
		return err
	}
	fmt.Printf("Built and verified %d ZIPs for %s in %s (%d workers).\n", len(b.Plugins), commit, time.Since(start).Round(time.Millisecond), *workers)
	if *publish {
		g := github{client: &http.Client{Timeout: 5 * time.Minute}, token: os.Getenv("GITHUB_TOKEN"), writeInterval: time.Second}
		return g.publish(b, tag, os.Getenv("STORE_PUSH_BEFORE"))
	}
	if _, err := b.writeCatalog(); err != nil {
		return err
	}
	complete = true
	fmt.Printf("Offline preview for %s: downloadUrl is null until upload.\n", tag)
	return nil
}

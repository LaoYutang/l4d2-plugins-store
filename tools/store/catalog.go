package main

import (
	"crypto/sha256"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"slices"
	"strings"
)

const (
	repository  = "LaoYutang/l4d2-plugins-store"
	tagPrefix   = "store-"
	catalogName = "plugins.json"
)

type catalog struct {
	Commit  string   `json:"commit"`
	Plugins []plugin `json:"plugins"`
}

type plugin struct {
	Name        string `json:"name"`
	DownloadURL string `json:"downloadUrl"`
	SHA256      string `json:"sha256"`
	Size        int64  `json:"size"`
}

type artifact struct {
	Name   string
	SHA256 string
	Size   int64
}

type build struct {
	catalog
	out     string
	uploads []artifact
}

func newBuild(commit, out string) *build {
	return &build{catalog: catalog{Commit: commit, Plugins: []plugin{}}, out: out}
}

// 完整目录路径只用于生成安全的附件名。每次都从当前提交重新打包。
func (b *build) add(directory string, files []packageFile) error {
	filename := fmt.Sprintf("%x.zip", sha256.Sum256([]byte("plugins/"+directory)))
	dest := filepath.Join(b.out, filename)
	if err := writePackage(dest, directory, files); err != nil {
		return err
	}
	file, err := os.Open(dest)
	if err != nil {
		return err
	}
	defer file.Close()
	h := sha256.New()
	size, err := io.Copy(h, file)
	if err != nil {
		return err
	}
	digest := fmt.Sprintf("%x", h.Sum(nil))
	link := "https://github.com/" + repository + "/releases/download/" + tagPrefix + b.Commit + "/" + filename
	b.Plugins = append(b.Plugins, plugin{directory, link, digest, size})
	b.uploads = append(b.uploads, artifact{filename, digest, size})
	return nil
}

func (b *build) finish() error {
	slices.SortFunc(b.Plugins, func(a, b plugin) int { return strings.Compare(a.Name, b.Name) })
	data, err := json.MarshalIndent(b.catalog, "", "  ")
	if err != nil {
		return err
	}
	data = append(data, '\n')
	if err := os.WriteFile(filepath.Join(b.out, catalogName), data, 0o644); err != nil {
		return err
	}
	b.uploads = append(b.uploads, artifact{catalogName, fmt.Sprintf("%x", sha256.Sum256(data)), int64(len(data))})
	fmt.Printf("Built %d ZIPs and %s for %s.\n", len(b.Plugins), catalogName, b.Commit)
	return nil
}

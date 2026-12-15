package main

import (
	"context"
	"crypto/sha256"
	"encoding/json"
	"fmt"
	"io"
	"net/url"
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
	Name        string  `json:"name"`
	DownloadURL *string `json:"downloadUrl"`
	ReadmeURL   *string `json:"readmeUrl"`
	SHA256      string  `json:"sha256"`
	Size        int64   `json:"size"`
}

type artifact struct {
	Name   string
	SHA256 string
	Size   int64
}

func (p plugin) zip() artifact {
	return artifact{p.Name + ".zip", p.SHA256, p.Size}
}

func (f artifact) fallbackName() string {
	return fmt.Sprintf("plugin-%x.zip", sha256.Sum256([]byte(f.Name)))
}

// 本地文件系统的单段长度可能比 Git 目录名加上 .zip 更短。
func (f artifact) localName() string {
	if len(f.Name) > 255 {
		return f.fallbackName()
	}
	return f.Name
}

type build struct {
	catalog
	out string
}

func newBuild(commit, out string) *build {
	return &build{catalog: catalog{Commit: commit, Plugins: []plugin{}}, out: out}
}

func (b *build) compress(ctx context.Context, group sourcePackage) (plugin, error) {
	p := plugin{Name: group.directory}
	dest := filepath.Join(b.out, p.zip().localName())
	if err := writePackage(ctx, dest, group.directory, group.files); err != nil {
		return plugin{}, err
	}
	file, err := os.Open(dest)
	if err != nil {
		return plugin{}, err
	}
	defer file.Close()
	h := sha256.New()
	p.Size, err = io.Copy(h, file)
	if err != nil {
		return plugin{}, err
	}
	p.SHA256 = fmt.Sprintf("%x", h.Sum(nil))
	for _, f := range group.files {
		if strings.EqualFold(f.Path, "README.md") {
			// 对目录名中的 & 和 + 也作百分号编码，路径里的空格用 %20。
			directory := strings.ReplaceAll(url.QueryEscape(p.Name), "+", "%20")
			link := "https://raw.githubusercontent.com/" + repository + "/" + b.Commit +
				"/plugins/" + directory + "/" + url.PathEscape(f.Path)
			p.ReadmeURL = &link
			break
		}
	}
	return p, nil
}

type pluginSource func(context.Context, string, func(sourcePackage) error) error

// Git 串行交付一个目录，达到上限后先收回一个结果才读取下一组。
// 只有生产者写清单。发生错误时停止读取，并等所有文件关闭后再返回。
func (b *build) pack(workers int, read pluginSource) error {
	ctx, cancel := context.WithCancelCause(context.Background())
	defer cancel(nil)
	results := make(chan plugin, workers)
	plugins := []plugin{}
	pending := 0
	collect := func() {
		plugins = append(plugins, <-results)
		pending--
	}
	err := read(ctx, b.Commit, func(group sourcePackage) error {
		if err := context.Cause(ctx); err != nil {
			return err
		}
		pending++
		go func() {
			p, err := b.compress(ctx, group)
			if err != nil {
				cancel(fmt.Errorf("%s: %w", group.directory, err))
			}
			results <- p
		}()
		if pending == workers {
			collect()
		}
		return context.Cause(ctx)
	})
	if err != nil {
		cancel(err)
	}
	for pending > 0 {
		collect()
	}
	if err := context.Cause(ctx); err != nil {
		return err
	}
	slices.SortFunc(plugins, func(a, b plugin) int { return strings.Compare(a.Name, b.Name) })
	b.Plugins = plugins
	return nil
}

func (b *build) writeCatalog() (artifact, error) {
	data, err := json.MarshalIndent(b.catalog, "", "  ")
	if err != nil {
		return artifact{}, err
	}
	data = append(data, '\n')
	if err := os.WriteFile(filepath.Join(b.out, catalogName), data, 0o644); err != nil {
		return artifact{}, err
	}
	return artifact{catalogName, fmt.Sprintf("%x", sha256.Sum256(data)), int64(len(data))}, nil
}

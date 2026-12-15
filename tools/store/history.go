package main

import (
	"crypto/sha256"
	"encoding/json"
	"errors"
	"fmt"
	"strconv"
	"strings"
	"time"
)

const (
	tagLayout       = "20060102-150405"
	maxCatalogBytes = 8 << 20
)

var errIndirectTag = errors.New("tag does not point directly to a commit")

func commitTag(commit string) (string, error) {
	data, err := git("show", "-s", "--format=%ct", commit, "--")
	if err != nil {
		return "", err
	}
	sec, err := strconv.ParseInt(strings.TrimSpace(string(data)), 10, 64)
	if err != nil {
		return "", fmt.Errorf("invalid committer timestamp: %w", err)
	}
	return time.Unix(sec, 0).In(time.FixedZone("UTC+8", 8*3600)).Format(tagLayout), nil
}

func storeTag(tag string) bool {
	if sha, ok := strings.CutPrefix(tag, tagPrefix); ok {
		return fullSHA.MatchString(sha)
	}
	t, err := time.Parse(tagLayout, tag)
	return err == nil && t.Format(tagLayout) == tag
}

// 返回空值仅表示标签不存在。限流、鉴权或网络失败都须停止发布。
func (g github) tagCommit(tag string) (string, error) {
	var ref struct{ Object struct{ SHA, Type string } }
	err := g.request("GET", api+"/git/ref/tags/"+tag, nil, &ref)
	if errors.Is(err, errNotFound) {
		return "", nil
	}
	if err != nil {
		return "", err
	}
	if ref.Object.Type != "commit" || !fullSHA.MatchString(ref.Object.SHA) {
		return "", fmt.Errorf("%s: %w", tag, errIndirectTag)
	}
	return ref.Object.SHA, nil
}

// 只从最近公开的商店清单选候选项。更早的 Release 仅用于核实该清单已引用的资产。
type history struct {
	previous *release
	public   map[string]release
	entries  map[string]plugin
	files    map[string]map[string]asset
}

func (g github) findReleases(tag string) (*release, *history, error) {
	h := &history{public: make(map[string]release), files: make(map[string]map[string]asset)}
	var current *release
	for page := 1; ; page++ {
		var batch []release
		if err := g.request("GET", fmt.Sprintf("%s/releases?per_page=100&page=%d", api, page), nil, &batch); err != nil {
			return nil, nil, err
		}
		if batch == nil {
			return nil, nil, fmt.Errorf("missing release list")
		}
		for _, r := range batch {
			r.Assets = nil // 以单独分页读取的附件列表为准。
			if r.Tag == tag {
				if current != nil {
					return nil, nil, fmt.Errorf("multiple releases for tag %s", tag)
				}
				current = &r
				continue
			}
			if !storeTag(r.Tag) || r.Draft || r.Prerelease || r.PublishedAt.IsZero() {
				continue
			}
			if _, exists := h.public[r.Tag]; exists {
				return nil, nil, fmt.Errorf("multiple public releases for tag %s", r.Tag)
			}
			h.public[r.Tag] = r
			prev := h.previous
			if prev == nil || r.PublishedAt.After(prev.PublishedAt) || (r.PublishedAt.Equal(prev.PublishedAt) && r.ID > prev.ID) {
				h.previous = &r
			}
		}
		if len(batch) < 100 {
			return current, h, nil
		}
	}
}

func (g github) trustedRelease(r release) (bool, error) {
	if r.ID <= 0 || !storeTag(r.Tag) || r.Draft || r.Prerelease || r.PublishedAt.IsZero() ||
		r.HTMLURL != releasePages+"tag/"+r.Tag || !fullSHA.MatchString(r.Target) ||
		(strings.HasPrefix(r.Tag, tagPrefix) && r.Tag != tagPrefix+r.Target) {
		return false, nil
	}
	sha, err := g.tagCommit(r.Tag)
	if errors.Is(err, errIndirectTag) {
		return false, nil
	}
	return sha == r.Target, err
}

// 每个实际引用的公开 Release 只分页读取一次。404 可安全回退，其他错误不得冒充缺失。
func (h *history) inventory(g github, tag string) (map[string]asset, error) {
	if files, ok := h.files[tag]; ok {
		return files, nil
	}
	r, exists := h.public[tag]
	if !exists {
		return nil, nil
	}
	valid, err := g.trustedRelease(r)
	if err != nil {
		return nil, err
	}
	var files map[string]asset
	if valid {
		files, err = g.assets(r.ID)
		if err != nil && !errors.Is(err, errNotFound) && !errors.Is(err, errDuplicateAsset) {
			return nil, err
		}
	}
	h.files[tag] = files
	return files, nil
}

func (h *history) load(g github) error {
	if h.previous == nil {
		return nil
	}
	r := *h.previous
	files, err := h.inventory(g, r.Tag)
	if err != nil {
		return err
	}
	if files == nil {
		h.previous = nil
		return nil
	}
	a := files[catalogName]
	if a.ID <= 0 || a.Size <= 0 || a.Size > maxCatalogBytes || a.DownloadURL != releasePages+"download/"+r.Tag+"/"+catalogName ||
		a.State != "uploaded" || a.Label != "" {
		return nil
	}
	var data []byte
	err = g.request("GET", fmt.Sprintf("%s/releases/assets/%d", api, a.ID), nil, &data)
	if errors.Is(err, errNotFound) {
		return nil
	}
	if err != nil {
		return err
	}
	var c catalog
	if int64(len(data)) != a.Size || fmt.Sprintf("sha256:%x", sha256.Sum256(data)) != a.Digest ||
		json.Unmarshal(data, &c) != nil || c.Commit != r.Target || c.Plugins == nil {
		return nil
	}
	entries := make(map[string]plugin, len(c.Plugins))
	for _, p := range c.Plugins {
		if _, duplicate := entries[p.Name]; duplicate || p.Name == "" || strings.Contains(p.Name, "/") || invalidComponent.MatchString(p.Name) {
			return nil
		}
		entries[p.Name] = p
	}
	h.entries = entries
	return nil
}

func (h *history) reusable(g github, p plugin) (string, error) {
	prev, ok := h.entries[p.Name]
	if !ok || prev.SHA256 != p.SHA256 || prev.Size != p.Size || prev.DownloadURL == nil {
		return "", nil
	}
	file := p.zip()
	rest, ok := strings.CutPrefix(*prev.DownloadURL, releasePages+"download/")
	tag, name, found := strings.Cut(rest, "/")
	if !ok || !found || !storeTag(tag) || name != file.Name {
		return "", nil
	}
	files, err := h.inventory(g, tag)
	if err != nil {
		return "", err
	}
	a := files[name]
	// 首版 store- 哈希附件没有 label。新附件必须保留完整目录名。
	if strings.HasPrefix(tag, tagPrefix) && a.Label == "" {
		file.Label = ""
	}
	if a.DownloadURL != *prev.DownloadURL || !a.matches(file, h.public[tag]) {
		return "", nil
	}
	return a.DownloadURL, nil
}

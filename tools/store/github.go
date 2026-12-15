package main

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"time"
)

const api = "https://api.github.com/repos/" + repository
const uploads = "https://uploads.github.com/repos/" + repository + "/releases/"

var errNotFound = errors.New("GitHub resource not found")

type github struct {
	client        *http.Client
	token         string
	writeInterval time.Duration
}

type asset struct {
	Name, State, Digest string
	Size                int64
}

type release struct {
	ID                int64
	Tag               string `json:"tag_name"`
	Target            string `json:"target_commitish"`
	Draft, Prerelease bool
	PublishedAt       time.Time `json:"published_at"`
	UploadURL         string    `json:"upload_url"`
}

func (a asset) matches(file artifact) bool {
	return a.State == "uploaded" && a.Name == file.Name && a.Size == file.Size && a.Digest == "sha256:"+file.SHA256
}

// 所有写请求只发往固定的 GitHub API，正文和签名下载地址不写入日志。
func (g github) request(method, endpoint string, body any, result any) error {
	var reader io.Reader
	contentType := "application/json"
	switch v := body.(type) {
	case nil:
	case *os.File:
		reader = v
		contentType = "application/zip"
		if filepath.Base(v.Name()) == catalogName {
			contentType = "application/json"
		}
	default:
		data, err := json.Marshal(v)
		if err != nil {
			return err
		}
		reader = bytes.NewReader(data)
	}
	req, err := http.NewRequest(method, endpoint, reader)
	if err != nil {
		return err
	}
	if f, ok := body.(*os.File); ok {
		info, err := f.Stat()
		if err != nil {
			return err
		}
		req.ContentLength = info.Size()
	}
	req.Header.Set("Authorization", "Bearer "+g.token)
	req.Header.Set("Accept", "application/vnd.github+json")
	req.Header.Set("X-GitHub-Api-Version", "2026-03-10")
	if method != "GET" {
		req.Header.Set("Content-Type", contentType)
		time.Sleep(g.writeInterval)
	}
	resp, err := g.client.Do(req)
	if err != nil {
		if e, ok := err.(*url.Error); ok {
			err = e.Err // 不记录资产重定向后的临时签名地址。
		}
		return fmt.Errorf("%s %s: %w", method, endpoint, err)
	}
	defer resp.Body.Close()
	if resp.StatusCode == http.StatusNotFound {
		return fmt.Errorf("%s %s: %w", method, endpoint, errNotFound)
	}
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return fmt.Errorf("%s %s: %s", method, endpoint, resp.Status)
	}
	return json.NewDecoder(resp.Body).Decode(result)
}

func (g github) masterIs(commit string) error {
	var ref struct{ Object struct{ SHA string } }
	if err := g.request("GET", api+"/git/ref/heads/master", nil, &ref); err != nil {
		return err
	}
	if ref.Object.SHA != commit {
		return fmt.Errorf("master moved beyond %s, leaving release unpublished", commit)
	}
	return nil
}

// GitHub 遇到既有标签时会忽略 target_commitish，不能把包挂到无关提交上。
func (g github) checkTag(commit string) error {
	var ref struct{ Object struct{ SHA string } }
	err := g.request("GET", api+"/git/ref/tags/"+tagPrefix+commit, nil, &ref)
	if errors.Is(err, errNotFound) {
		return nil
	}
	if err != nil {
		return err
	}
	if ref.Object.SHA != commit {
		return fmt.Errorf("existing tag %s%s does not point directly to the release commit", tagPrefix, commit)
	}
	return nil
}

// 同一提交只发布一次。按实际公开时间选出上一份正式商店快照，忽略草稿和预发布。
func (g github) findReleases(tag string) (current, previous *release, err error) {
	for page := 1; ; page++ {
		var batch []release
		if err := g.request("GET", fmt.Sprintf("%s/releases?per_page=100&page=%d", api, page), nil, &batch); err != nil {
			return nil, nil, err
		}
		for _, r := range batch {
			if r.Tag == tag {
				current = &r
				continue
			}
			sha, ok := strings.CutPrefix(r.Tag, tagPrefix)
			if !ok || !fullSHA.MatchString(sha) || r.Draft || r.Prerelease || r.PublishedAt.IsZero() {
				continue
			}
			if previous == nil || r.PublishedAt.After(previous.PublishedAt) || (r.PublishedAt.Equal(previous.PublishedAt) && r.ID > previous.ID) {
				previous = &r
			}
		}
		if len(batch) < 100 {
			return current, previous, nil
		}
	}
}

func (g github) assets(id int64) (map[string]asset, error) {
	out := map[string]asset{}
	for page := 1; ; page++ {
		var items []asset
		url := fmt.Sprintf("%s/releases/%d/assets?per_page=100&page=%d", api, id, page)
		if err := g.request("GET", url, nil, &items); err != nil {
			return nil, err
		}
		for _, a := range items {
			if _, ok := out[a.Name]; ok {
				return nil, fmt.Errorf("duplicate asset %q", a.Name)
			}
			out[a.Name] = a
		}
		if len(items) < 100 {
			return out, nil
		}
	}
}

func (g github) publish(b *build, before string) error {
	tag := tagPrefix + b.Commit
	draft, previous, err := g.findReleases(tag)
	if err != nil {
		return err
	}
	if draft != nil && !draft.Draft {
		if draft.Prerelease {
			return fmt.Errorf("tag %s already used for a prerelease", tag)
		}
		fmt.Println("Already published", tag)
		return nil
	}
	if err := g.masterIs(b.Commit); err != nil {
		return err
	}
	notes, err := releaseNotes(len(b.Plugins), b.Commit, previous, before)
	if err != nil {
		return err
	}
	if draft == nil {
		draft = &release{}
		body := map[string]any{"tag_name": tag, "target_commitish": b.Commit, "name": "插件商店 " + b.Commit[:12], "draft": true, "prerelease": false}
		if err := g.request("POST", api+"/releases", body, draft); err != nil {
			return err
		}
	}
	upload := fmt.Sprintf("%s%d/assets", uploads, draft.ID)
	if !draft.Draft || draft.ID <= 0 || draft.Target != b.Commit || draft.Tag != tag ||
		strings.SplitN(draft.UploadURL, "{", 2)[0] != upload {
		return fmt.Errorf("unexpected draft for %s", tag)
	}
	endpoint := fmt.Sprintf("%s/releases/%d", api, draft.ID)
	existing, err := g.assets(draft.ID)
	if err != nil {
		return err
	}
	for _, file := range b.uploads {
		if a, ok := existing[file.Name]; ok {
			if a.matches(file) {
				continue
			}
			return fmt.Errorf("draft asset mismatch: %s", file.Name)
		}
		f, err := os.Open(filepath.Join(b.out, file.Name))
		if err != nil {
			return err
		}
		var saved asset
		err = g.request("POST", upload+"?name="+file.Name, f, &saved)
		f.Close()
		if err != nil {
			return err
		}
		if !saved.matches(file) {
			return fmt.Errorf("upload failed verification: %s", file.Name)
		}
	}
	verified, err := g.assets(draft.ID)
	if err != nil {
		return err
	}
	if len(verified) != len(b.uploads) {
		return fmt.Errorf("unexpected draft asset count")
	}
	for _, file := range b.uploads {
		if !verified[file.Name].matches(file) {
			return fmt.Errorf("draft failed verification: %s", file.Name)
		}
	}
	if err := g.checkTag(b.Commit); err != nil {
		return err
	}
	if err := g.masterIs(b.Commit); err != nil {
		return err
	}
	var published release
	if err := g.request("PATCH", endpoint, map[string]any{"body": notes, "draft": false, "prerelease": false, "make_latest": "true"}, &published); err != nil {
		return err
	}
	if published.Tag != tag || published.Draft || published.Prerelease {
		return fmt.Errorf("unexpected publication response for %s", tag)
	}
	fmt.Println("Published", tag)
	return nil
}

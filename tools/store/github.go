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
	"regexp"
	"strings"
	"time"
)

const api = "https://api.github.com/repos/" + repository
const uploads = "https://uploads.github.com/repos/" + repository + "/releases/"
const releasePages = "https://github.com/" + repository + "/releases/"

var draftSegment = regexp.MustCompile(`^untagged-[0-9a-f]+$`)
var errNotFound = errors.New("GitHub resource not found")
var errDuplicateAsset = errors.New("duplicate asset")

type github struct {
	client        *http.Client
	token         string
	writeInterval time.Duration
}

type asset struct {
	ID                         int64
	Name, Label, State, Digest string
	Size                       int64
	DownloadURL                string `json:"browser_download_url"`
}

type release struct {
	Name              string
	ID                int64
	Tag               string `json:"tag_name"`
	Target            string `json:"target_commitish"`
	Draft, Prerelease bool
	PublishedAt       time.Time `json:"published_at"`
	UploadURL         string    `json:"upload_url"`
	HTMLURL           string    `json:"html_url"`
	Assets            []asset   `json:"assets"`
}

// GitHub 草稿的附件链接可能使用临时段。只接受该草稿页面给出的段，
// 写入清单时仅替换标签，保留 GitHub 实际保存的文件名及其转义。
func (a asset) publicURL(r release) string {
	const prefix = releasePages + "download/"
	path, ok := strings.CutPrefix(a.DownloadURL, prefix)
	tag, escaped, found := strings.Cut(path, "/")
	if !ok || !found || escaped == "" || strings.ContainsAny(escaped, "/?#") {
		return ""
	}
	if tag != r.Tag && !(r.Draft && draftSegment.MatchString(tag) && r.HTMLURL == releasePages+"tag/"+tag) {
		return ""
	}
	name, err := url.PathUnescape(escaped)
	if err != nil || name != a.Name || strings.Contains(name, "/") || invalidComponent.MatchString(name) {
		return ""
	}
	return prefix + r.Tag + "/" + escaped
}

func (a asset) matches(file artifact, r release) bool {
	return a.State == "uploaded" && a.Size == file.Size && a.Digest == "sha256:"+file.SHA256 &&
		a.Name == file.Name && a.Label == file.Label && a.publicURL(r) == releasePages+"download/"+r.Tag+"/"+file.Name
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
	client := *g.client
	download, isDownload := result.(*[]byte)
	// 只有固定仓库的清单下载 API 可以跳转到 GitHub 附件存储，且不转发凭据。
	client.CheckRedirect = func(next *http.Request, via []*http.Request) error {
		u := next.URL
		if !isDownload || len(via) > 1 || u.Scheme != "https" || u.User != nil ||
			(u.Host != "release-assets.githubusercontent.com" && u.Host != "objects.githubusercontent.com") {
			return http.ErrUseLastResponse
		}
		next.Header.Del("Authorization")
		return nil
	}
	if isDownload {
		req.Header.Set("Accept", "application/octet-stream")
	}
	resp, err := client.Do(req)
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
	if isDownload {
		*download, err = io.ReadAll(io.LimitReader(resp.Body, maxCatalogBytes+1))
		return err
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

func (g github) assets(id int64) (map[string]asset, error) {
	out := map[string]asset{}
	for page := 1; ; page++ {
		var items []asset
		url := fmt.Sprintf("%s/releases/%d/assets?per_page=100&page=%d", api, id, page)
		if err := g.request("GET", url, nil, &items); err != nil {
			return nil, err
		}
		if items == nil {
			return nil, fmt.Errorf("missing asset list for release %d", id)
		}
		for _, a := range items {
			if _, ok := out[a.Name]; ok {
				return nil, fmt.Errorf("%w %q", errDuplicateAsset, a.Name)
			}
			out[a.Name] = a
		}
		if len(items) < 100 {
			return out, nil
		}
	}
}

func (g github) checkTag(tag, commit string) (bool, error) {
	sha, err := g.tagCommit(tag)
	if err != nil {
		return false, err
	}
	if sha != "" && sha != commit {
		return false, fmt.Errorf("tag collision: %s already points to %s, refusing to publish %s", tag, sha, commit)
	}
	return sha != "", nil
}

func (g github) publish(b *build, tag, before string) error {
	exists, err := g.checkTag(tag, b.Commit)
	if err != nil {
		return err
	}
	draft, h, err := g.findReleases(tag)
	if err != nil {
		return err
	}
	if draft != nil {
		if draft.Target != b.Commit || draft.Prerelease {
			return fmt.Errorf("release collision: %s already used for target %q", tag, draft.Target)
		}
		if !draft.Draft {
			if !exists || draft.PublishedAt.IsZero() || draft.HTMLURL != releasePages+"tag/"+tag {
				return fmt.Errorf("cannot verify existing release %s", tag)
			}
			fmt.Println("Already published", tag)
			return nil
		}
	}
	if err := g.masterIs(b.Commit); err != nil {
		return err
	}
	if err := h.load(g); err != nil {
		return err
	}
	if h.entries == nil {
		fmt.Println("No verified previous catalog. Staging all ZIPs.")
	}
	notes, err := releaseNotes(len(b.Plugins), b.Commit, h.previous, before)
	if err != nil {
		return err
	}
	if draft == nil {
		draft = &release{}
		body := map[string]any{"tag_name": tag, "target_commitish": b.Commit, "name": tag, "draft": true, "prerelease": false}
		if err := g.request("POST", api+"/releases", body, draft); err != nil {
			return err
		}
	}
	upload := fmt.Sprintf("%s%d/assets", uploads, draft.ID)
	if !draft.Draft || draft.Prerelease || draft.ID <= 0 || draft.Target != b.Commit || draft.Tag != tag ||
		strings.SplitN(draft.UploadURL, "{", 2)[0] != upload {
		return fmt.Errorf("unexpected draft for %s", tag)
	}
	if err := g.stage(b, *draft, upload, h); err != nil {
		return err
	}
	// 发布前不能将已经公开或被改过目标的 Release 当草稿覆盖。
	endpoint := fmt.Sprintf("%s/releases/%d", api, draft.ID)
	var latest release
	if err := g.request("GET", endpoint, nil, &latest); err != nil {
		return err
	}
	if !latest.Draft || latest.Prerelease || latest.ID != draft.ID || latest.Tag != tag || latest.Target != b.Commit {
		return fmt.Errorf("release %s is no longer the expected draft", tag)
	}
	if err := g.masterIs(b.Commit); err != nil {
		return err
	}
	if _, err := g.checkTag(tag, b.Commit); err != nil {
		return err
	}
	var published release
	body := map[string]any{"name": tag, "body": notes, "draft": false, "prerelease": false, "make_latest": "true"}
	if err := g.request("PATCH", endpoint, body, &published); err != nil {
		return err
	}
	if published.ID != draft.ID || published.Tag != tag || published.Name != tag || published.Draft || published.Prerelease {
		return fmt.Errorf("unexpected publication response for %s", tag)
	}
	for _, a := range published.Assets {
		if a.publicURL(published) == "" {
			return fmt.Errorf("unexpected published asset URL for %s", a.Name)
		}
	}
	fmt.Println("Published", tag)
	return nil
}

func (g github) uploadFile(out, endpoint string, file artifact) (asset, error) {
	f, err := os.Open(filepath.Join(out, file.Name))
	if err != nil {
		return asset{}, err
	}
	defer f.Close()
	query := url.Values{"name": {file.Name}}
	if file.Label != "" {
		query.Set("label", file.Label)
	}
	var saved asset
	err = g.request("POST", endpoint+"?"+query.Encode(), f, &saved)
	return saved, err
}

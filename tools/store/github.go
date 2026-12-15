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
var errAssetName = errors.New("GitHub rejected the asset name")

type github struct {
	client        *http.Client
	token         string
	writeInterval time.Duration
}

type asset struct {
	Name, Label, State, Digest string
	Size                       int64
	DownloadURL                string `json:"browser_download_url"`
}

type release struct {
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
	if a.State != "uploaded" || a.Size != file.Size || a.Digest != "sha256:"+file.SHA256 {
		return false
	}
	if file.Name == catalogName {
		if a.Name != catalogName || a.Label != "" {
			return false
		}
	} else if a.Label != file.Name || !strings.HasSuffix(a.Name, ".zip") {
		return false
	}
	return a.publicURL(r) != ""
}

// 422 也可能是限流或其他参数错误，只处理 GitHub 明确指向附件名的拒绝。
func rejectedAssetName(body io.Reader) bool {
	var detail struct {
		Errors []struct{ Resource, Field, Code string }
	}
	if json.NewDecoder(io.LimitReader(body, 64<<10)).Decode(&detail) != nil || len(detail.Errors) != 1 {
		return false
	}
	e := detail.Errors[0]
	return e.Resource == "ReleaseAsset" && e.Field == "name" &&
		(e.Code == "already_exists" || e.Code == "too_long" || e.Code == "invalid")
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
	if resp.StatusCode == http.StatusUnprocessableEntity && method == "POST" &&
		strings.HasPrefix(endpoint, uploads) && rejectedAssetName(resp.Body) {
		return errAssetName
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
	if err := g.stage(b, *draft, upload); err != nil {
		return err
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
	if published.ID != draft.ID || published.Tag != tag || published.Draft || published.Prerelease {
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

// 名称可由 GitHub 改写。用原始文件名作标签，重跑时不按摘要猜所属目录。
func (g github) uploadFile(out, endpoint string, file artifact, name string) (asset, error) {
	f, err := os.Open(filepath.Join(out, file.localName()))
	if err != nil {
		return asset{}, err
	}
	defer f.Close()
	query := url.Values{"name": {name}}
	if file.Name != catalogName {
		query.Set("label", file.Name)
	}
	var saved asset
	err = g.request("POST", endpoint+"?"+query.Encode(), f, &saved)
	return saved, err
}

func (g github) stage(b *build, draft release, upload string) error {
	start := time.Now()
	existing, err := g.assets(draft.ID)
	if err != nil {
		return err
	}
	byLabel := make(map[string]asset)
	for name, a := range existing {
		if name == catalogName {
			continue
		}
		if _, duplicate := byLabel[a.Label]; duplicate || a.Label == "" {
			return fmt.Errorf("missing or ambiguous draft label for %q", name)
		}
		byLabel[a.Label] = a
	}
	// 在续传前先拒绝未知、损坏或无法绑定到本次提交的附件。
	reused := 0
	for _, p := range b.Plugins {
		file := p.zip()
		if a, ok := byLabel[file.Name]; ok {
			if !a.matches(file, draft) {
				return fmt.Errorf("draft asset mismatch: %s", file.Name)
			}
			reused++
		}
	}
	if reused != len(byLabel) {
		return fmt.Errorf("unexpected ZIP in draft")
	}
	for i, p := range b.Plugins {
		file := p.zip()
		a, ok := byLabel[file.Name]
		if !ok {
			a, err = g.uploadFile(b.out, upload, file, file.Name)
			if errors.Is(err, errAssetName) {
				a, err = g.uploadFile(b.out, upload, file, file.fallbackName())
			}
			if err != nil {
				return err
			}
			if _, duplicate := existing[a.Name]; duplicate || !a.matches(file, draft) {
				return fmt.Errorf("upload failed verification: %s", file.Name)
			}
			existing[a.Name] = a
		}
		link := a.publicURL(draft)
		b.Plugins[i].DownloadURL = &link
	}

	// 所有 ZIP 都已确认保存名称和正式链接，才能生成和上传清单。
	file, err := b.writeCatalog()
	if err != nil {
		return err
	}
	saved, ok := existing[catalogName]
	if !ok {
		saved, err = g.uploadFile(b.out, upload, file, catalogName)
		if err != nil {
			return err
		}
		existing[catalogName] = saved
	}
	if !saved.matches(file, draft) {
		return fmt.Errorf("catalog failed verification")
	}
	fmt.Printf("Staged %d ZIPs (%d reused) and %s in %s.\n", len(b.Plugins), reused, catalogName, time.Since(start).Round(time.Millisecond))

	start = time.Now()
	verified, err := g.assets(draft.ID)
	if err != nil {
		return err
	}
	if len(verified) != len(b.Plugins)+1 {
		return fmt.Errorf("unexpected draft asset count")
	}
	for name, want := range existing {
		got := verified[name]
		got.DownloadURL = got.publicURL(draft)
		want.DownloadURL = want.publicURL(draft)
		if got.DownloadURL == "" || got != want {
			return fmt.Errorf("draft failed verification: %s", name)
		}
	}
	fmt.Printf("Verified %d draft assets in %s.\n", len(verified), time.Since(start).Round(time.Millisecond))
	return nil
}

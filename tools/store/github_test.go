package main

import (
	"bytes"
	"crypto/sha256"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"
)

// 拦截所有请求，测试不需要网络、凭据或真实的 Release。
type offlineGitHub func(*http.Request) any

func (mock offlineGitHub) RoundTrip(r *http.Request) (*http.Response, error) {
	if r.Body != nil {
		defer r.Body.Close()
	}
	reply := mock(r)
	if resp, ok := reply.(*http.Response); ok {
		return resp, nil
	}
	if reply == http.StatusNotFound {
		return &http.Response{StatusCode: http.StatusNotFound, Body: http.NoBody}, nil
	}
	if err, ok := reply.(error); ok {
		return nil, err
	}
	data, raw := reply.([]byte)
	if !raw {
		var err error
		data, err = json.Marshal(reply)
		if err != nil {
			return nil, err
		}
	}
	return &http.Response{StatusCode: 200, Body: io.NopCloser(bytes.NewReader(data))}, nil
}

func (mock offlineGitHub) client() github {
	return github{client: &http.Client{Transport: mock}}
}

func mockAsset(r *http.Request, tag, name string, data []byte) asset {
	return asset{Name: name, Label: r.URL.Query().Get("label"), State: "uploaded", Size: int64(len(data)),
		Digest:      fmt.Sprintf("sha256:%x", sha256.Sum256(data)),
		DownloadURL: "https://github.com/" + repository + "/releases/download/" + tag + "/" + url.PathEscape(name)}
}

func TestDraftPublication(t *testing.T) {
	const temp = "untagged-0123456789abcdef0123"
	for _, scenario := range []string{"success", "retry", "missing", "bad digest", "master moved", "duplicate", "conflicting tag", "late collision", "wrong URL", "bad label", "bad catalog", "changed URL", "network", "other draft", "draft after publish", "externally published"} {
		t.Run(scenario, func(t *testing.T) {
			const name = "1.11插件平台linux版(6968-1155)(必须先启用这个)"
			savedName := zipName(name)
			order := []string{savedName, catalogName}
			b := fixtureBuild(t, strings.Repeat("a", 40), 4, name)
			draft := release{ID: 7, Tag: "20261215-114707", Target: b.Commit, Draft: true, UploadURL: uploads + "7/assets{?name,label}", HTMLURL: releasePages + "tag/" + temp}
			publicLink := releasePages + "download/" + draft.Tag + "/" + url.PathEscape(savedName)
			stored := []asset{}
			created, verified, patched, interrupted := false, false, false, false
			g := offlineGitHub(func(r *http.Request) any {
				switch r.Method + " " + r.URL.String() {
				case "GET " + api + "/git/ref/tags/" + draft.Tag:
					if scenario == "duplicate" {
						return map[string]any{"object": map[string]string{"type": "commit", "sha": b.Commit}}
					}
					if scenario == "conflicting tag" || (scenario == "late collision" && verified) {
						return map[string]any{"object": map[string]string{"type": "commit", "sha": strings.Repeat("c", 40)}}
					}
					return http.StatusNotFound
				case "GET " + api + "/git/ref/heads/master":
					head := b.Commit
					if scenario == "master moved" && len(stored) > 0 {
						head = strings.Repeat("c", 40)
					}
					return map[string]any{"object": map[string]string{"sha": head}}
				case "POST " + api + "/releases":
					var body map[string]any
					if json.NewDecoder(r.Body).Decode(&body) != nil || created || body["draft"] != true || body["target_commitish"] != b.Commit || body["tag_name"] != draft.Tag || body["name"] != draft.Tag {
						t.Fatal("expected exactly one draft for this commit")
					}
					created = true
					return draft
				case "GET " + api + "/releases?per_page=100&page=1":
					if scenario == "duplicate" {
						return []release{{ID: 7, Tag: draft.Tag, Target: b.Commit, PublishedAt: time.Unix(10, 0), HTMLURL: releasePages + "tag/" + draft.Tag}}
					}
					if created {
						return []release{draft}
					}
					return []release{}
				case "GET " + api + "/releases/7/assets?per_page=100&page=1":
					if len(stored) == len(order) && stored[1].State == "uploaded" {
						if scenario == "missing" {
							return stored[1:]
						}
						if scenario == "changed URL" {
							stored[0].DownloadURL += "?changed"
						}
						if scenario == "retry" {
							stored[0].DownloadURL = publicLink
						}
						verified = true
					}
					return stored
				case "POST " + uploads + "7/assets?" + r.URL.RawQuery:
					name := r.URL.Query().Get("name")
					if !created || len(stored) >= len(order) || name != order[len(stored)] {
						t.Fatalf("unexpected or repeated upload %s", name)
					}
					if scenario == "retry" && name == catalogName && !interrupted {
						interrupted = true
						return fmt.Errorf("interrupted upload")
					}
					data, err := io.ReadAll(r.Body)
					if err != nil || int64(len(data)) != r.ContentLength {
						t.Fatal("incomplete upload")
					}
					if name != catalogName {
						if _, err := os.Stat(filepath.Join(b.out, catalogName)); !os.IsNotExist(err) || r.URL.Query().Get("label") != b.Plugins[0].Name+".zip" {
							t.Fatal("unexpected early catalog or missing original label")
						}
						if scenario == "network" {
							return fmt.Errorf("network failure")
						}
						name = savedName
					} else {
						var parsed catalog
						if json.Unmarshal(data, &parsed) != nil || len(parsed.Plugins) != 1 || parsed.Plugins[0].DownloadURL == nil ||
							*parsed.Plugins[0].DownloadURL != publicLink || parsed.Plugins[0].Name+".zip" != stored[0].Label || bytes.Contains(data, []byte("untagged-")) {
							t.Fatal("missing real ZIP URL")
						}
					}
					a := mockAsset(r, temp, name, data)
					if scenario == "other draft" && name == catalogName {
						a.DownloadURL = strings.Replace(a.DownloadURL, temp, "untagged-1234", 1)
					}
					if scenario == "wrong URL" {
						a.DownloadURL = strings.Replace(a.DownloadURL, temp, "other-tag", 1)
					}
					if scenario == "bad label" {
						a.Label = ""
					}
					if scenario == "bad digest" || (scenario == "bad catalog" && name == catalogName) {
						a.Digest = "wrong"
					}
					stored = append(stored, a)
					return a
				case "GET " + api + "/releases/7":
					if scenario == "externally published" {
						draft.Draft = false
					}
					return draft
				case "PATCH " + api + "/releases/7":
					var body map[string]any
					if !verified || patched || json.NewDecoder(r.Body).Decode(&body) != nil || body["draft"] != false || body["prerelease"] != false || body["name"] != draft.Tag || body["make_latest"] != "true" || !strings.Contains(fmt.Sprint(body["body"]), "首次发布当前全部 1 项") {
						t.Fatal("expected one final publication after verification")
					}
					patched = true
					if scenario != "draft after publish" {
						for i := range stored {
							stored[i].DownloadURL = strings.Replace(stored[i].DownloadURL, temp, draft.Tag, 1)
						}
					}
					return release{Tag: draft.Tag, Name: draft.Tag, ID: draft.ID, Assets: stored}
				}
				t.Fatalf("unexpected request %s %s", r.Method, r.URL)
				return nil
			}).client()
			err := g.publish(b, draft.Tag, "")
			if scenario == "conflicting tag" && (created || err == nil || !strings.Contains(err.Error(), "collision")) {
				t.Fatal("existing tag collision should stop before creating the draft", err)
			}
			if scenario == "late collision" && (!verified || err == nil || !strings.Contains(err.Error(), "collision")) {
				t.Fatal("tag appeared while staging", err)
			}
			if scenario == "retry" {
				if err == nil || patched || !interrupted {
					t.Fatal("interrupted upload must stay private")
				}
				err = g.publish(b, draft.Tag, "")
			}
			want := scenario == "success" || scenario == "retry"
			if patched != (want || scenario == "draft after publish") || (err == nil) != (want || scenario == "duplicate") || (scenario == "duplicate" && created) {
				t.Fatalf("published=%v, created=%v, error=%v", patched, created, err)
			}
		})
	}
}

func TestAssetPagination(t *testing.T) {
	g := offlineGitHub(func(r *http.Request) any {
		switch r.URL.Query().Get("page") {
		case "1":
			page := make([]asset, 100)
			for i := range page {
				page[i].Name = fmt.Sprintf("plugin-%d.zip", i)
			}
			return page
		case "2":
			return []asset{{Name: catalogName}}
		default:
			t.Fatal("unexpected page")
			return nil
		}
	}).client()
	files, err := g.assets(7)
	if err != nil || len(files) != 101 || files[catalogName].Name != catalogName {
		t.Fatal("incomplete draft inventory", err)
	}
}

func nameFailure(status int, field, code string) *http.Response {
	body := fmt.Sprintf(`{"errors":[{"resource":"ReleaseAsset","field":%q,"code":%q}]}`, field, code)
	return &http.Response{StatusCode: status, Status: http.StatusText(status), Body: io.NopCloser(strings.NewReader(body))}
}

func TestIdenticalContentAndRecovery(t *testing.T) {
	const first = "a (一)"
	const second = "a (二)"
	const endpoint = uploads + "7/assets"
	commit := strings.Repeat("b", 40)
	draft := release{ID: 7, Tag: tagPrefix + commit}
	var reference []byte
	for _, workers := range []int{1, 4} {
		b := fixtureBuild(t, commit, workers, second, first)
		secondZIP := zipName(second)
		stored := []asset{}
		var requests []string
		var manifest []byte
		fail := true
		g := offlineGitHub(func(r *http.Request) any {
			if r.Method == "GET" {
				return stored
			}
			q := r.URL.Query()
			name := q.Get("name")
			requests = append(requests, name)
			switch name {
			case zipName(first), secondZIP:
				if q.Get("label") != b.Plugins[len(stored)].Name+".zip" {
					t.Fatal("lost the original label")
				}
			case catalogName:
			default:
				t.Fatal("unexpected upload", name)
			}
			data, err := io.ReadAll(r.Body)
			if err != nil {
				t.Fatal(err)
			}
			a := mockAsset(r, draft.Tag, name, data)
			stored = append(stored, a)
			if name == secondZIP && fail {
				fail = false
				return fmt.Errorf("reply lost after storing ZIP")
			}
			if name == catalogName {
				manifest = data
			}
			return a
		}).client()
		if err := g.stage(b, draft, endpoint, &history{}); err == nil || len(stored) != 2 || stored[0].Digest != stored[1].Digest {
			t.Fatal("expected interrupted upload of identical ZIPs", err)
		}
		if _, err := os.Stat(filepath.Join(b.out, catalogName)); !os.IsNotExist(err) {
			t.Fatal("wrote catalog before receiving ZIP metadata")
		}
		slices.Reverse(stored)
		for range 2 {
			b = fixtureBuild(t, commit, workers, second, first)
			if err := g.stage(b, draft, endpoint, &history{}); err != nil {
				t.Fatal(err)
			}
		}
		if !slices.Equal(requests, []string{zipName(first), secondZIP, catalogName}) {
			t.Fatal("incorrect upload order or duplicate retry", requests)
		}
		var parsed catalog
		if json.Unmarshal(manifest, &parsed) != nil || len(parsed.Plugins) != 2 {
			t.Fatal("missing manifest")
		}
		for i, p := range parsed.Plugins {
			a := stored[1-i]
			if p.Name+".zip" != a.Label || p.DownloadURL == nil || *p.DownloadURL != a.DownloadURL {
				t.Fatal("matched two packages by digest alone", p)
			}
		}
		if reference != nil && !bytes.Equal(reference, manifest) {
			t.Fatal("different release catalog across worker counts")
		}
		reference = manifest
		stored[0].Label = stored[1].Label
		if g.stage(b, draft, endpoint, &history{}) == nil {
			t.Fatal("accepted duplicate labels")
		}
	}
}

func TestNoBlindFallback(t *testing.T) {
	for _, response := range []*http.Response{
		nameFailure(422, "name", "already_exists"), nameFailure(422, "label", "invalid"), nameFailure(422, "name", "other"),
		nameFailure(403, "name", "already_exists"), nameFailure(429, "name", "already_exists"),
	} {
		b := fixtureBuild(t, strings.Repeat("a", 40), 1, "test")
		calls := 0
		g := offlineGitHub(func(r *http.Request) any {
			if r.Method == "GET" {
				return []asset{}
			}
			calls++
			return response
		}).client()
		if err := g.stage(b, release{ID: 7, Tag: tagPrefix + b.Commit}, uploads+"7/assets", &history{}); err == nil || calls != 1 {
			t.Fatalf("unexpected retry on %v", response)
		}
	}
}

func TestAssetURL(t *testing.T) {
	const tag = "store-123"
	file := artifact{"b.zip", "a.zip", "abc", 42}
	a := asset{Name: "b.zip", Label: file.Label, State: "uploaded", Size: 42, Digest: "sha256:abc"}
	link := "https://github.com/" + repository + "/releases/download/" + tag + "/b.zip"
	for _, bad := range []string{"", strings.Replace(link, "https:", "http:", 1),
		strings.Replace(link, "github.com", "github.com.example.com", 1), strings.Replace(link, repository, "a/b", 1),
		strings.Replace(link, "b.zip", "a.zip", 1), link + "?token=bad", link + "#other"} {
		a.DownloadURL = bad
		if a.matches(file, release{Tag: tag}) {
			t.Fatalf("accepted %q", bad)
		}
	}
}

func TestDraftAssetURL(t *testing.T) {
	const temp = "untagged-0123456789abcdef0123"
	const filename = "24b1c82d681ac68a30fd45c6f62c7f64b4f263af6e55bd9bfd19004e2c494749.zip"
	const digest = "67449d3fa10064467d5657ae18ad3b0443206451aaa0b9b67b4e116229f0e867"
	file := artifact{filename, "1.11插件平台linux版(6968-1155)(必须先启用这个).zip", digest, 70039017}
	r := release{Tag: "20261215-114707", Draft: true, HTMLURL: releasePages + "tag/" + temp}
	a := asset{Name: filename, Label: file.Label, State: "uploaded", Size: file.Size, Digest: "sha256:" + digest,
		DownloadURL: releasePages + "download/" + temp + "/" + filename}
	if !a.matches(file, r) || a.publicURL(r) != releasePages+"download/"+r.Tag+"/"+filename {
		t.Fatal("rejected the normalized Linux package")
	}
	for _, bad := range []string{"", r.HTMLURL + "/other", r.HTMLURL + "?other",
		strings.Replace(r.HTMLURL, repository, "other/repo", 1),
		strings.Replace(r.HTMLURL, "github.com", "github.com.example.com", 1)} {
		wrong := r
		wrong.HTMLURL = bad
		if a.matches(file, wrong) {
			t.Fatalf("trusted unrelated draft page %q", bad)
		}
	}
	for _, change := range []func(*asset){
		func(b *asset) { b.State = "starter" },
		func(b *asset) { b.Size++ },
		func(b *asset) { b.Digest += "0" },
		func(b *asset) { b.Label = "\uFFFD.zip" },
		func(b *asset) { b.Name = "other.zip" },
		func(b *asset) { b.DownloadURL = strings.Replace(b.DownloadURL, temp, "untagged-1234", 1) },
		func(b *asset) {
			b.DownloadURL = strings.Replace(b.DownloadURL, "github.com", "github.com@other.com", 1)
		},
		func(b *asset) { b.DownloadURL = strings.Replace(b.DownloadURL, filename, "..%2F"+filename, 1) },
		func(b *asset) { b.DownloadURL = strings.Replace(b.DownloadURL, filename, "%ZZ.zip", 1) },
	} {
		wrong := a
		change(&wrong)
		if wrong.matches(file, r) {
			t.Fatalf("accepted mismatched asset %+v", wrong)
		}
	}
	a.Name = "更新 +.zip"
	const escaped = "%E6%9B%B4%E6%96%B0%20%2B.zip"
	a.DownloadURL = releasePages + "download/" + temp + "/" + escaped
	if got := a.publicURL(r); got != releasePages+"download/"+r.Tag+"/"+escaped {
		t.Fatal("changed filename escaping", got)
	}
	r.Draft = false
	if a.matches(file, r) {
		t.Fatal("published release accepted a draft link")
	}
}

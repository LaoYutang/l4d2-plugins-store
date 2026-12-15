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
	const name = "自选-示例(v1.0)(甲 & 乙+丙)"
	order := []string{name + ".zip", catalogName}
	for _, scenario := range []string{"success", "retry", "missing", "bad digest", "master moved", "duplicate", "conflicting tag", "wrong URL", "bad label", "bad catalog", "changed URL", "network"} {
		t.Run(scenario, func(t *testing.T) {
			b := fixtureBuild(t, strings.Repeat("a", 40), 4, name)
			draft := release{ID: 7, Tag: tagPrefix + b.Commit, Target: b.Commit, Draft: true, UploadURL: uploads + "7/assets{?name,label}"}
			var stored []asset
			created, verified, patched, interrupted := false, false, false, false
			g := offlineGitHub(func(r *http.Request) any {
				switch r.Method + " " + r.URL.String() {
				case "GET " + api + "/git/ref/tags/" + draft.Tag:
					if scenario == "conflicting tag" {
						return map[string]any{"object": map[string]string{"sha": strings.Repeat("c", 40)}}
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
					if json.NewDecoder(r.Body).Decode(&body) != nil || created || body["draft"] != true || body["target_commitish"] != b.Commit || body["tag_name"] != draft.Tag {
						t.Fatal("expected exactly one draft for this commit")
					}
					created = true
					return draft
				case "GET " + api + "/releases?per_page=100&page=1":
					if scenario == "duplicate" {
						return []release{{Tag: draft.Tag}}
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
						if _, err := os.Stat(filepath.Join(b.out, catalogName)); !os.IsNotExist(err) || r.URL.Query().Get("label") != name {
							t.Fatal("unexpected early catalog or missing original label")
						}
						if scenario == "network" {
							return fmt.Errorf("network failure")
						}
						name = "示例.v1.0.zip"
					} else {
						var parsed catalog
						if json.Unmarshal(data, &parsed) != nil || len(parsed.Plugins) != 1 || parsed.Plugins[0].DownloadURL == nil ||
							*parsed.Plugins[0].DownloadURL != stored[0].DownloadURL || parsed.Plugins[0].Name+".zip" != stored[0].Label {
							t.Fatal("missing real ZIP URL")
						}
					}
					a := mockAsset(r, draft.Tag, name, data)
					if scenario == "wrong URL" {
						a.DownloadURL = strings.Replace(a.DownloadURL, draft.Tag, "other-tag", 1)
					}
					if scenario == "bad label" {
						a.Label = ""
					}
					if scenario == "bad digest" || (scenario == "bad catalog" && name == catalogName) {
						a.Digest = "wrong"
					}
					stored = append(stored, a)
					return a
				case "PATCH " + api + "/releases/7":
					var body map[string]any
					if !verified || patched || json.NewDecoder(r.Body).Decode(&body) != nil || body["draft"] != false || body["prerelease"] != false || body["make_latest"] != "true" || !strings.Contains(fmt.Sprint(body["body"]), "首次发布当前全部 1 项") {
						t.Fatal("expected one final publication after verification")
					}
					patched = true
					return release{Tag: draft.Tag, ID: draft.ID}
				}
				t.Fatalf("unexpected request %s %s", r.Method, r.URL)
				return nil
			}).client()
			err := g.publish(b, "")
			if scenario == "retry" {
				if err == nil || patched || !interrupted {
					t.Fatal("interrupted upload must stay private")
				}
				err = g.publish(b, "")
			}
			want := scenario == "success" || scenario == "retry"
			if patched != want || (err == nil) != (want || scenario == "duplicate") || (scenario == "duplicate" && created) {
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

func TestRenamedAssetsAndRecovery(t *testing.T) {
	const first = "a (一)"
	const second = "a (二)"
	const endpoint = uploads + "7/assets"
	commit := strings.Repeat("b", 40)
	draft := release{ID: 7, Tag: tagPrefix + commit}
	var reference []byte
	for _, workers := range []int{1, 4} {
		b := fixtureBuild(t, commit, workers, second, first)
		fallback := b.Plugins[1].zip().fallbackName()
		var stored []asset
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
			case first + ".zip":
				name = "a.zip"
			case second + ".zip":
				return nameFailure(422, "name", "already_exists")
			case fallback:
				if q.Get("label") != second+".zip" {
					t.Fatal("fallback lost the original label")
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
			if name == fallback && fail {
				fail = false
				return fmt.Errorf("reply lost after storing ZIP")
			}
			if name == catalogName {
				manifest = data
			}
			return a
		}).client()
		if err := g.stage(b, draft, endpoint); err == nil || len(stored) != 2 || stored[0].Digest != stored[1].Digest {
			t.Fatal("expected interrupted upload of identical ZIPs", err)
		}
		if _, err := os.Stat(filepath.Join(b.out, catalogName)); !os.IsNotExist(err) {
			t.Fatal("wrote catalog before receiving ZIP metadata")
		}
		slices.Reverse(stored)
		for range 2 {
			b = fixtureBuild(t, commit, workers, second, first)
			if err := g.stage(b, draft, endpoint); err != nil {
				t.Fatal(err)
			}
		}
		if !slices.Equal(requests, []string{first + ".zip", second + ".zip", fallback, catalogName}) {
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
		if g.stage(b, draft, endpoint) == nil {
			t.Fatal("accepted duplicate labels")
		}
	}
}

func TestNoBlindFallback(t *testing.T) {
	for _, response := range []*http.Response{
		nameFailure(422, "label", "invalid"), nameFailure(422, "name", "other"),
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
		if err := g.stage(b, release{ID: 7, Tag: tagPrefix + b.Commit}, uploads+"7/assets"); err == nil || calls != 1 {
			t.Fatalf("unexpected retry on %v", response)
		}
	}
}

func TestAssetURL(t *testing.T) {
	const tag = "store-123"
	file := artifact{"a.zip", "abc", 42}
	a := asset{Name: "b.zip", Label: file.Name, State: "uploaded", Size: 42, Digest: "sha256:abc"}
	link := "https://github.com/" + repository + "/releases/download/" + tag + "/b.zip"
	for _, bad := range []string{"", strings.Replace(link, "https:", "http:", 1),
		strings.Replace(link, "github.com", "github.com.example.com", 1), strings.Replace(link, repository, "a/b", 1),
		strings.Replace(link, "b.zip", "a.zip", 1), link + "?token=bad", link + "#other"} {
		a.DownloadURL = bad
		if a.matches(file, tag) {
			t.Fatalf("accepted %q", bad)
		}
	}
}

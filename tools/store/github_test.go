package main

import (
	"bytes"
	"crypto/sha256"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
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

func releaseBuild(t *testing.T, commit string, names ...string) *build {
	t.Helper()
	b := newBuild(commit, t.TempDir())
	for _, name := range names {
		if err := b.add(name, []packageFile{{Path: "left4dead2/example.cfg", Data: []byte("ok")}}); err != nil {
			t.Fatal(err)
		}
	}
	if err := b.finish(); err != nil {
		t.Fatal(err)
	}
	return b
}

func TestDraftPublication(t *testing.T) {
	b := releaseBuild(t, strings.Repeat("a", 40), "自选-示例(v1.0)(甲)")
	if len(b.uploads) != 2 || b.uploads[1].Name != catalogName {
		t.Fatal("expected ZIP first and catalog last")
	}
	draft := release{ID: 7, Tag: tagPrefix + b.Commit, Target: b.Commit, Draft: true, UploadURL: uploads + "7/assets{?name,label}"}
	for _, scenario := range []string{"success", "retry", "missing", "bad digest", "master moved", "duplicate", "conflicting tag"} {
		t.Run(scenario, func(t *testing.T) {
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
					if len(stored) == len(b.uploads) && stored[1].State == "uploaded" {
						if scenario == "missing" {
							return stored[1:]
						}
						verified = true
					}
					return stored
				case "POST " + uploads + "7/assets?name=" + r.URL.Query().Get("name"):
					name := r.URL.Query().Get("name")
					if !created || len(stored) >= len(b.uploads) || name != b.uploads[len(stored)].Name {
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
					a := asset{Name: name, State: "uploaded", Size: r.ContentLength, Digest: fmt.Sprintf("sha256:%x", sha256.Sum256(data))}
					if scenario == "bad digest" {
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

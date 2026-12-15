package main

import (
	"bytes"
	"crypto/sha256"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"slices"
	"strings"
	"testing"
	"time"
)

func publicRelease(id int64, tag, sha string) release {
	return release{ID: id, Tag: tag, Target: sha, HTMLURL: releasePages + "tag/" + tag, PublishedAt: time.Unix(id, 0)}
}

func historicalZIP(r release, p plugin) asset {
	file := p.zip()
	return asset{Name: file.Name, Label: file.Label, State: "uploaded", Size: file.Size, Digest: "sha256:" + file.SHA256,
		DownloadURL: releasePages + "download/" + r.Tag + "/" + file.Name}
}

func TestDeltaStage(t *testing.T) {
	for _, tc := range []struct {
		name     string
		uploads  []string
		removals int
	}{
		{"unchanged", nil, 0},
		{"readable migration", []string{"a", "b", "c"}, 0},
		{"changed added renamed removed", []string{"b", "d", "e"}, 2},
		{"only deletions", nil, 2},
		{"missing release", []string{"a"}, 0},
		{"missing asset", []string{"b"}, 0},
		{"removed during upload", []string{"c", "a"}, 0},
		{"removed after catalog", nil, 0},
		{"missing catalog", []string{"a", "b", "c"}, 0},
		{"forged catalog", []string{"a", "b", "c"}, 0},
		{"different commit", []string{"a", "b", "c"}, 0},
		{"duplicate directory", []string{"a", "b", "c"}, 0},
		{"duplicate catalog", []string{"a", "b", "c"}, 0},
		{"wrong tag target", []string{"a", "b", "c"}, 0},
		{"missing tag", []string{"a", "b", "c"}, 0},
		{"catalog unavailable", nil, 0},
		{"rate limit", nil, 0},
	} {
		t.Run(tc.name, func(t *testing.T) {
			oldSHA := strings.Repeat("a", 40)
			old := publicRelease(1, tagPrefix+oldSHA, oldSHA)
			prev := publicRelease(2, "20261214-234501", strings.Repeat("b", 40))
			if tc.name == "readable migration" {
				prev = publicRelease(2, tagPrefix+prev.Target, prev.Target)
			}
			draft := release{ID: 3, Draft: true, Tag: "20261215-114707", Target: strings.Repeat("c", 40), HTMLURL: releasePages + "tag/untagged-abc"}
			base := fixtureBuild(t, prev.Target, 4, "a", "b", "c")
			b := fixtureBuild(t, draft.Target, 4, "c", "b", "a")
			if tc.name == "changed added renamed removed" {
				// d 是 c 改名，e 是新增。即使内容与旧包完全相同也应单独上传。
				b = fixtureBuild(t, draft.Target, 4, "e", "d", "b", "a")
				base.Plugins[1].SHA256 = strings.Repeat("b", 64)
				base.Plugins = append(base.Plugins, plugin{Name: "removed"})
			}
			if tc.name == "only deletions" {
				b = fixtureBuild(t, draft.Target, 4, "a")
			}
			if tc.name == "removed during upload" {
				base.Plugins[2].Size++
			}
			pinned := "https://raw.githubusercontent.com/" + repository + "/" + draft.Target + "/plugins/a/README.md"
			b.Plugins[0].ReadmeURL = &pinned
			legacy := historicalZIP(old, base.Plugins[0])
			legacy.Label = ""
			recent := []asset{}
			for i, p := range base.Plugins {
				a := historicalZIP(prev, p)
				switch {
				case tc.name == "readable migration":
					a.Name = p.Name + ".zip"
					a.DownloadURL = releasePages + "download/" + prev.Tag + "/" + a.Name
				case i == 0:
					base.Plugins[i].DownloadURL = &legacy.DownloadURL
					continue
				case tc.name == "missing asset" && i == 1:
					base.Plugins[i].DownloadURL = &a.DownloadURL
					continue
				}
				base.Plugins[i].DownloadURL = &a.DownloadURL
				recent = append(recent, a)
			}
			if tc.name == "different commit" {
				base.Commit = oldSHA
			}
			if tc.name == "duplicate directory" {
				base.Plugins = append(base.Plugins, base.Plugins[0])
			}
			data, err := json.Marshal(base.catalog)
			if err != nil {
				t.Fatal(err)
			}
			meta := asset{ID: 42, Name: catalogName, State: "uploaded", Size: int64(len(data)), Digest: fmt.Sprintf("sha256:%x", sha256.Sum256(data)), DownloadURL: releasePages + "download/" + prev.Tag + "/" + catalogName}
			if tc.name == "forged catalog" {
				meta.Digest += "0"
			}
			recent = append(recent, meta)
			if tc.name == "duplicate catalog" {
				recent = append(recent, meta)
			}

			stored := []asset{}
			var sent []string
			var manifest []byte
			g := offlineGitHub(func(r *http.Request) any {
				switch r.Method + " " + r.URL.String() {
				case "GET " + api + "/releases?per_page=100&page=1":
					if tc.name == "missing release" {
						return []release{prev, draft}
					}
					return []release{old, draft, prev}
				case "GET " + api + "/git/ref/tags/" + prev.Tag:
					if tc.name == "missing tag" {
						return http.StatusNotFound
					}
					if tc.name == "wrong tag target" {
						return map[string]any{"object": map[string]string{"type": "commit", "sha": oldSHA}}
					}
					return map[string]any{"object": map[string]string{"type": "commit", "sha": prev.Target}}
				case "GET " + api + "/git/ref/tags/" + old.Tag:
					return map[string]any{"object": map[string]string{"type": "commit", "sha": old.Target}}
				case "GET " + api + "/releases/1/assets?per_page=100&page=1":
					if tc.name == "rate limit" {
						return nameFailure(429, "", "")
					}
					if tc.name == "removed during upload" && len(sent) > 0 {
						return http.StatusNotFound
					}
					if tc.name == "removed after catalog" && manifest != nil {
						return []asset{}
					}
					return []asset{legacy}
				case "GET " + api + "/releases/2/assets?per_page=100&page=1":
					return recent
				case "GET " + api + "/releases/assets/42":
					if r.Header.Get("Accept") != "application/octet-stream" {
						t.Fatal("expected catalog bytes")
					}
					if tc.name == "missing catalog" {
						return http.StatusNotFound
					}
					if tc.name == "catalog unavailable" {
						return nameFailure(503, "", "")
					}
					return data
				case "GET " + api + "/releases/3/assets?per_page=100&page=1":
					return stored
				case "POST " + uploads + "3/assets?" + r.URL.RawQuery:
					q := r.URL.Query()
					name := q.Get("name")
					content, err := io.ReadAll(r.Body)
					if err != nil || manifest != nil {
						t.Fatal("upload after catalog or incomplete body")
					}
					if name == catalogName {
						manifest = content
					} else {
						dir := strings.TrimSuffix(q.Get("label"), ".zip")
						if name != zipName(dir) {
							t.Fatal("invalid hash or label")
						}
						sent = append(sent, dir)
					}
					saved := mockAsset(r, "untagged-abc", name, content)
					stored = append(stored, saved)
					return saved
				}
				t.Fatalf("unexpected request %s %s", r.Method, r.URL)
				return nil
			}).client()
			run := func() error {
				_, h, err := g.findReleases(draft.Tag)
				if err != nil {
					return err
				}
				if err = h.load(g); err != nil {
					return err
				}
				plan, err := g.plan(b, draft, map[string]asset{}, h)
				if err != nil {
					return err
				}
				if plan.removals != tc.removals {
					t.Fatalf("wrong removal count %d", plan.removals)
				}
				return g.stage(b, draft, uploads+"3/assets", h)
			}
			err = run()
			if tc.name == "removed after catalog" {
				if err == nil || manifest == nil || run() == nil || len(stored) != 1 {
					t.Fatal("must keep the stale draft private without overwriting its catalog", err)
				}
				return
			}
			if tc.name == "catalog unavailable" || tc.name == "rate limit" {
				if err == nil || len(stored) != 0 {
					t.Fatal("transient failure must stop staging", err)
				}
				return
			}
			if err != nil {
				t.Fatal(err)
			}
			if err = run(); err != nil {
				t.Fatal("could not resume", err)
			}
			if !slices.Equal(sent, tc.uploads) {
				t.Fatalf("sent %v instead of %v", sent, tc.uploads)
			}
			var c catalog
			if json.Unmarshal(manifest, &c) != nil || c.Commit != draft.Target || len(c.Plugins) != len(b.Plugins) ||
				bytes.Contains(manifest, []byte("untagged-")) || c.Plugins[0].ReadmeURL == nil || *c.Plugins[0].ReadmeURL != pinned {
				t.Fatalf("bad final catalog %s", manifest)
			}
			for i, p := range c.Plugins {
				tag := prev.Tag
				if p.Name == "a" {
					tag = old.Tag
				}
				if slices.Contains(sent, p.Name) {
					tag = draft.Tag
				}
				if p.Name != b.Plugins[i].Name || p.DownloadURL == nil || *p.DownloadURL != releasePages+"download/"+tag+"/"+zipName(p.Name) {
					t.Fatalf("wrong link or stale directory %s", manifest)
				}
			}
		})
	}
}

func TestUntrustedReferences(t *testing.T) {
	r := publicRelease(1, "20261215-114707", strings.Repeat("b", 40))
	p := plugin{Name: "自选-测试", SHA256: strings.Repeat("e", 64), Size: 42}
	a := historicalZIP(r, p)
	g := offlineGitHub(func(req *http.Request) any {
		t.Fatalf("unexpected request for untrusted URL: %s", req.URL)
		return nil
	}).client()
	h := history{public: map[string]release{r.Tag: r}, files: map[string]map[string]asset{r.Tag: {a.Name: a}}}
	check := func(link string, candidate asset, want bool) {
		t.Helper()
		prev := p
		prev.DownloadURL = &link
		h.entries = map[string]plugin{p.Name: prev}
		h.files[r.Tag][a.Name] = candidate
		got, err := h.reusable(g, p)
		if err != nil || (got != "") != want {
			t.Fatalf("reused=%q for %q with %+v: %v", got, link, candidate, err)
		}
	}
	link := a.DownloadURL
	check(link, a, true)
	for _, bad := range []string{
		strings.Replace(link, "https:", "http:", 1),
		strings.Replace(link, "github.com", "github.com@example.org", 1),
		strings.Replace(link, repository, "another/repo", 1),
		strings.Replace(link, r.Tag, "untagged-a123", 1),
		strings.Replace(link, r.Tag, "latest", 1),
		strings.Replace(link, a.Name, zipName("another"), 1),
		strings.Replace(link, a.Name, "%2F"+a.Name, 1),
		link + "#fragment", link + "?query", link + "/extra",
	} {
		check(bad, a, false)
	}
	for _, change := range []func(*asset){
		func(a *asset) { a.State = "starter" },
		func(a *asset) { a.Label = "wrong.zip" },
		func(a *asset) { a.Name = "other.zip" },
		func(a *asset) { a.Size++ },
		func(a *asset) { a.Digest = "sha256:" + strings.Repeat("f", 64) },
		func(a *asset) { a.DownloadURL += "?other" },
	} {
		bad := a
		change(&bad)
		check(link, bad, false)
	}
	for _, tag := range []string{"store-abc", "store-" + strings.Repeat("f", 41), "20260230-120000", "20261215-250100", "20261215-114707+08:00", "other"} {
		if storeTag(tag) {
			t.Fatal("invalid store tag", tag)
		}
	}
}

func TestCatalogRedirect(t *testing.T) {
	for _, host := range []string{"release-assets.githubusercontent.com", "api.github.com", "example.org"} {
		g := offlineGitHub(func(req *http.Request) any {
			if req.URL.String() == api+"/releases/assets/42" {
				return &http.Response{StatusCode: 302, Header: http.Header{"Location": {"https://" + host + "/signed"}}, Body: http.NoBody}
			}
			if host != "release-assets.githubusercontent.com" || req.Header.Get("Authorization") != "" {
				t.Fatal("unsafe redirect")
			}
			return []byte("catalog")
		}).client()
		g.token = "fixture"
		var result []byte
		err := g.request("GET", api+"/releases/assets/42", nil, &result)
		if host == "release-assets.githubusercontent.com" {
			if err != nil || string(result) != "catalog" {
				t.Fatal(err)
			}
		} else if err == nil {
			t.Fatal("accepted unexpected redirect")
		}
	}
}

func TestTimeTagCollision(t *testing.T) {
	const tag = "20261215-114707"
	b := fixtureBuild(t, strings.Repeat("b", 40), 1, "a")
	first := publicRelease(1, tag, strings.Repeat("a", 40))
	for _, releases := range [][]release{{first}, {{Tag: tag, Draft: true, Target: first.Target}}, {first, first}} {
		g := offlineGitHub(func(r *http.Request) any {
			switch r.Method + " " + r.URL.String() {
			case "GET " + api + "/git/ref/tags/" + tag:
				return http.StatusNotFound
			case "GET " + api + "/releases?per_page=100&page=1":
				return releases
			}
			t.Fatal("must stop before writing or using another commit's release", r.URL)
			return nil
		}).client()
		if err := g.publish(b, tag, ""); err == nil || !strings.Contains(err.Error(), tag) {
			t.Fatal("did not report tag collision", err)
		}
	}
}

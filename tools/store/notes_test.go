package main

import (
	"fmt"
	"net/http"
	"os/exec"
	"strings"
	"testing"
	"time"
)

func TestReleaseSelection(t *testing.T) {
	curr := tagPrefix + strings.Repeat("f", 40)
	now := time.Unix(100, 0).UTC()
	item := func(id int64, hex string) release {
		return release{ID: id, Tag: tagPrefix + strings.Repeat(hex, 40), PublishedAt: now.Add(time.Duration(id) * time.Minute)}
	}
	g := offlineGitHub(func(r *http.Request) any {
		switch r.URL.Query().Get("page") {
		case "1":
			releases := make([]release, 100)
			releases[0] = item(1, "a")
			releases[1] = item(4, "b")
			releases[1].Draft = true
			releases[2] = item(5, "c")
			releases[2].Prerelease = true
			releases[3] = item(6, "d")
			releases[3].Tag = "another-release"
			return releases
		case "2":
			return []release{item(2, "e"), {Tag: curr, Draft: true}}
		default:
			t.Fatal("unexpected page")
			return nil
		}
	}).client()
	draft, h, err := g.findReleases(curr)
	if err != nil || draft == nil || draft.Tag != curr || h.previous == nil || h.previous.ID != 2 {
		t.Fatal("unexpected release selection", draft, h, err)
	}
}

// 用临时裸仓库构造合并、改配置、换目录和下架。无远端，不读取或修改商店的引用。
func TestPluginChanges(t *testing.T) {
	t.Chdir(t.TempDir())
	t.Setenv("GIT_DIR", ".")
	t.Setenv("GIT_CONFIG_NOSYSTEM", "1")
	t.Setenv("GIT_CONFIG_GLOBAL", "")
	if _, err := git("init", "--bare", "--quiet", "--object-format=sha1", "."); err != nil {
		t.Fatal(err)
	}
	importData := func(input string) {
		t.Helper()
		cmd := exec.Command("git", "fast-import", "--quiet")
		cmd.Stdin = strings.NewReader(input)
		if out, err := cmd.CombinedOutput(); err != nil {
			t.Fatalf("%s: %v", out, err)
		}
	}
	ref := func(branch string) string {
		t.Helper()
		sha, err := git("rev-parse", "refs/heads/"+branch)
		if err != nil {
			t.Fatal(err)
		}
		return strings.TrimSpace(string(sha))
	}
	var input strings.Builder
	change := func(id int, branch, title, operations string) {
		message := title + "\n\n不应出现的提交正文\n"
		fmt.Fprintf(&input, "commit refs/heads/%s\nmark :%d\ncommitter Test <fixture@example.invalid> %d +0000\ndata %d\n%s%s\n\n", branch, id, 1000000000+id, len(message), message, operations)
	}
	change(1, "base", "首发前历史提交", "M 100644 inline plugins/old/left4dead2/a.cfg\ndata 1\na\nM 100644 inline plugins/remove/left4dead2/b.cfg\ndata 1\nb")
	change(2, "docs", "仅说明", "from :1\nM 100644 inline README.md\ndata 1\nc")
	change(3, "feature", "同版本改配置", "from :1\nM 100644 inline plugins/old/left4dead2/a.cfg\ndata 1\nd")
	change(4, "upgrade", "替换目录", "from :3\nR plugins/old plugins/new")
	change(5, "drop", "移除插件", "from :4\nD plugins/remove")
	change(6, "combined", "合并分支", "from :5\nmerge :2\nM 100644 inline README.md\ndata 1\nc")
	importData(input.String())
	base, current := ref("base"), ref("combined")
	prev := &release{Tag: tagPrefix + base, Target: base}
	tag, err := commitTag(base)
	if err != nil || tag != "20010909-094641" {
		t.Fatal("wrong UTC+8 release tag", tag, err)
	}
	importData("reset refs/tags/" + prev.Tag + "\nfrom " + base + "\n\n")
	for _, p := range []*release{nil, prev, {Tag: tag, Target: base}} {
		before := base
		if p != nil {
			before = ref("upgrade")
		}
		notes, err := releaseNotes(1, current, p, before)
		if err != nil {
			t.Fatal(err)
		}
		if (p == nil) != strings.Contains(notes, "首次发布当前全部 1 项") {
			t.Fatal(notes)
		}
		for _, want := range []string{"同版本改配置", "替换目录", "移除插件", "https://github.com/" + repository + "/commit/" + ref("feature")} {
			if strings.Count(notes, want) != 1 {
				t.Fatal(notes)
			}
		}
		for _, bad := range []string{"首发前历史提交", "仅说明", "合并分支", "提交正文", "fixture@example.invalid"} {
			if strings.Contains(notes, bad) {
				t.Fatal(notes)
			}
		}
	}
	notes, err := releaseNotes(2, ref("docs"), prev, "")
	if err != nil || !strings.Contains(notes, "没有涉及插件目录") {
		t.Fatal(notes, err)
	}
	notes, err = releaseNotes(1, current, nil, strings.Repeat("0", 40))
	if err != nil || !strings.Contains(notes, "未追溯") || strings.Contains(notes, "首发前历史提交") {
		t.Fatal(notes, err)
	}

	for commit, want := range map[string]string{base: "old,remove", current: "new"} {
		b := newBuild(commit, t.TempDir())
		if err := b.pack(4, readPlugins); err != nil {
			t.Fatal(err)
		}
		var got []string
		for _, p := range b.Plugins {
			got = append(got, p.Name)
		}
		if strings.Join(got, ",") != want {
			t.Fatalf("expected %q, got %v", want, got)
		}
	}
}

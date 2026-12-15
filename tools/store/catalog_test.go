package main

import (
	"crypto/sha256"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestCurrentSnapshot(t *testing.T) {
	const old = "自选-同名(v1.0)(作者)"
	const next = "自选-同名(v1.1)(作者)"
	const variant = "自选-同名(HUD禁用版)(作者)"
	const gone = "自选-下架"
	const plain = "自选-同名(另一作者)"
	const combo = "自选-组合(v1.5.2&v1.5.3)(原作者)"
	one := releaseBuild(t, strings.Repeat("a", 40), old, variant, gone, plain, combo)
	two := releaseBuild(t, strings.Repeat("b", 40), next, variant, plain, combo)
	for _, item := range []struct {
		b    *build
		want []string
	}{
		{one, []string{old, variant, gone, plain, combo}},
		{two, []string{next, variant, plain, combo}},
	} {
		b := item.b
		data, err := os.ReadFile(filepath.Join(b.out, catalogName))
		if err != nil {
			t.Fatal(err)
		}
		var raw map[string]json.RawMessage
		if err := json.Unmarshal(data, &raw); err != nil || len(raw) != 2 || string(raw["commit"]) != fmt.Sprintf("%q", b.Commit) {
			t.Fatal("unexpected snapshot metadata", err)
		}
		var records []map[string]json.RawMessage
		if err := json.Unmarshal(raw["plugins"], &records); err != nil || len(records) != len(item.want) {
			t.Fatal("wrong number of records", err)
		}
		entries, err := os.ReadDir(b.out)
		if err != nil || len(entries) != len(item.want)+1 {
			t.Fatal("extra or missing assets", err)
		}
		expected := map[string]bool{}
		for _, name := range item.want {
			expected[name] = true
		}
		var parsed catalog
		if err := json.Unmarshal(data, &parsed); err != nil {
			t.Fatal(err)
		}
		for i, p := range parsed.Plugins {
			if !expected[p.Name] || len(records[i]) != 4 {
				t.Fatalf("unexpected record %s", p.Name)
			}
			delete(expected, p.Name)
			file := fmt.Sprintf("%x.zip", sha256.Sum256([]byte("plugins/"+p.Name)))
			z, err := os.ReadFile(filepath.Join(b.out, file))
			if err != nil || int64(len(z)) != p.Size || fmt.Sprintf("%x", sha256.Sum256(z)) != p.SHA256 ||
				p.DownloadURL != "https://github.com/"+repository+"/releases/download/"+tagPrefix+b.Commit+"/"+file {
				t.Fatalf("wrong asset for %s", p.Name)
			}
		}
		if len(expected) != 0 {
			t.Fatal("missing directories", expected)
		}
	}
	empty := releaseBuild(t, strings.Repeat("c", 40))
	if len(empty.uploads) != 1 || len(empty.Plugins) != 0 {
		t.Fatal("last removal must result in an empty catalog")
	}
}

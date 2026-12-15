package main

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"
)

func fixtureBuild(t *testing.T, commit string, workers int, names ...string) *build {
	t.Helper()
	b := newBuild(commit, t.TempDir())
	err := b.pack(workers, func(ctx context.Context, commit string, visit func(sourcePackage) error) error {
		for _, name := range names {
			files := []packageFile{{Path: "left4dead2/example.cfg", Data: []byte("ok")}}
			if err := visit(sourcePackage{name, files}); err != nil {
				return err
			}
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	return b
}

func TestCurrentSnapshot(t *testing.T) {
	const old = "自选-同名(v1.0)(作者)"
	const next = "自选-同名(v1.1)(作者)"
	const variant = "自选-同名(HUD禁用版)(作者)"
	const gone = "自选-下架"
	const plain = "自选-同名(另一作者)"
	const combo = "自选-组合(v1.5.2&v1.5.3)(原作者)"
	one := fixtureBuild(t, strings.Repeat("a", 40), 4, old, variant, gone, plain, combo)
	two := fixtureBuild(t, strings.Repeat("b", 40), 4, next, variant, plain, combo)
	for _, item := range []struct {
		b    *build
		want []string
	}{
		{one, []string{old, variant, gone, plain, combo}},
		{two, []string{next, variant, plain, combo}},
	} {
		b := item.b
		if _, err := b.writeCatalog(); err != nil {
			t.Fatal(err)
		}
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
			if !expected[p.Name] || len(records[i]) != 5 || string(records[i]["downloadUrl"]) != "null" || string(records[i]["readmeUrl"]) != "null" {
				t.Fatalf("unexpected record %s", p.Name)
			}
			delete(expected, p.Name)
			file := fmt.Sprintf("%x.zip", sha256.Sum256([]byte("plugins/"+p.Name)))
			z, err := os.ReadFile(filepath.Join(b.out, file))
			if err != nil || int64(len(z)) != p.Size || fmt.Sprintf("%x", sha256.Sum256(z)) != p.SHA256 {
				t.Fatalf("wrong asset for %s", p.Name)
			}
		}
		if len(expected) != 0 {
			t.Fatal("missing directories", expected)
		}
	}
	empty := fixtureBuild(t, strings.Repeat("c", 40), 4)
	if _, err := empty.writeCatalog(); err != nil || len(empty.Plugins) != 0 {
		t.Fatal("last removal must result in an empty catalog")
	}
}

func TestParallelSnapshot(t *testing.T) {
	const commit = "0123456789abcdef0123456789abcdef01234567"
	const linux = "1.11插件平台linux版(6968-1155)(必须先启用这个)"
	if zipName(linux) != "24b1c82d681ac68a30fd45c6f62c7f64b4f263af6e55bd9bfd19004e2c494749.zip" {
		t.Fatal("changed the original public path hash")
	}
	const windows = "1.11插件平台windows版(6968-1155)(必须先启用这个)"
	const special = "中文(v1.0) 空格#%&+"
	source := func(ctx context.Context, sha string, visit func(sourcePackage) error) error {
		for _, name := range []string{special, windows, "a.b", "a", linux} {
			files := []packageFile{{Path: "left4dead2/README.md", Data: []byte("nested")}}
			switch name {
			case special:
				files = append(files, packageFile{Path: "Readme.md", Data: []byte("说明")})
			case "a.b":
				files = append(files, packageFile{Path: "README.md", Data: []byte("readme")})
			}
			if err := visit(sourcePackage{name, files}); err != nil {
				return err
			}
		}
		return nil
	}
	var reference string
	for _, n := range []int{1, 4} {
		b := newBuild(commit, t.TempDir())
		if err := b.pack(n, source); err != nil {
			t.Fatal(err)
		}
		if _, err := b.writeCatalog(); err != nil {
			t.Fatal(err)
		}
		var names []string
		want := map[string]string{special: "%E4%B8%AD%E6%96%87%28v1.0%29%20%E7%A9%BA%E6%A0%BC%23%25%26%2B/Readme.md", "a.b": "a.b/README.md"}
		for _, p := range b.Plugins {
			names = append(names, p.Name)
			if path, ok := want[p.Name]; ok {
				if p.ReadmeURL == nil || *p.ReadmeURL != "https://raw.githubusercontent.com/"+repository+"/"+commit+"/plugins/"+path {
					t.Fatalf("wrong pinned README for %q", p.Name)
				}
			} else if p.ReadmeURL != nil {
				t.Fatalf("invented README for %q", p.Name)
			}
		}
		if !slices.Equal(names, []string{linux, windows, "a", "a.b", special}) {
			t.Fatal("unexpected order", names)
		}
		if reference == "" {
			reference = b.out
			continue
		}
		for _, name := range append(names, "") {
			file := zipName(name)
			if name == "" {
				file = catalogName
			}
			a, e1 := os.ReadFile(filepath.Join(reference, file))
			z, e2 := os.ReadFile(filepath.Join(b.out, file))
			if e1 != nil || e2 != nil || !bytes.Equal(a, z) {
				t.Fatalf("different output for %s: %v %v", file, e1, e2)
			}
		}
	}
}

func TestPackCancellation(t *testing.T) {
	for _, workerFailure := range []bool{true, false} {
		b := newBuild(strings.Repeat("a", 40), t.TempDir())
		sourceErr := errors.New("source failed")
		err := b.pack(4, func(ctx context.Context, commit string, visit func(sourcePackage) error) error {
			if err := visit(sourcePackage{"good", []packageFile{{Path: "left4dead2/file"}}}); err != nil {
				return err
			}
			if !workerFailure {
				return sourceErr
			}
			if err := visit(sourcePackage{"rogue-next", rogueFixture()[:2]}); err != nil {
				return err
			}
			select {
			case <-ctx.Done():
				return ctx.Err()
			case <-time.After(5 * time.Second):
				t.Fatal("reader not cancelled")
				return nil
			}
		})
		if (workerFailure && (err == nil || !strings.Contains(err.Error(), "rogue-next"))) || (!workerFailure && !errors.Is(err, sourceErr)) {
			t.Fatal("missing original error", err)
		}
		if _, err := os.Stat(filepath.Join(b.out, catalogName)); !os.IsNotExist(err) {
			t.Fatal("wrote partial catalog")
		}
	}
}

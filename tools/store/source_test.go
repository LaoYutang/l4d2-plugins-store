package main

import (
	"bytes"
	"crypto/sha256"
	"fmt"
	"os"
	"testing"
)

func TestInventory(t *testing.T) {
	root := "plugins/自选-示例(v1.0)(作者)/"
	tree := "100644 blob a\t" + root + "AGENTS.md\x00" + "100644 blob b\t" + root + "Readme.md\x00" + "100644 blob c\t" + root + "left4dead2/file\x00"
	groups, ids, err := inventory([]byte(tree))
	if err != nil || len(groups) != 1 || len(groups[0].files) != 2 || ids != "b\nc\n" {
		t.Fatalf("wrong inventory: %v, %q, %v", groups, ids, err)
	}
	for _, bad := range []string{
		"100644 blob d\tplugins/empty/AGENTS.md",
		"120000 blob d\t" + root + "left4dead2/link",
		"160000 commit d\t" + root + "left4dead2/submodule",
		"100644 blob d\tplugins/../left4dead2/file",
		"100644 blob d\t" + root + "left4dead2/../../x",
		"100644 blob d\tplugins/stray.file",
	} {
		if _, _, err := inventory([]byte(tree + bad + "\x00")); err == nil {
			t.Fatalf("accepted %q", bad)
		}
	}
}

func TestLFS(t *testing.T) {
	root, err := os.OpenRoot(t.TempDir())
	if err != nil {
		t.Fatal(err)
	}
	defer root.Close()
	const filename = "GeoLite2-City.mmdb"
	data := []byte("database fixture")
	pointer := []byte(fmt.Sprintf("version https://git-lfs.github.com/spec/v1\noid sha256:%x\nsize %d\n", sha256.Sum256(data), len(data)))
	if _, err := resolveLFS(root, filename, pointer); err == nil {
		t.Fatal("accepted missing LFS file")
	}
	for _, bad := range [][]byte{pointer, {}, data[1:], bytes.Repeat([]byte("!"), len(data))} {
		if err := root.WriteFile(filename, bad, 0o600); err != nil {
			t.Fatal(err)
		}
		if _, err := resolveLFS(root, filename, pointer); err == nil {
			t.Fatal("accepted invalid LFS content")
		}
	}
	if err := root.WriteFile(filename, data, 0o600); err != nil {
		t.Fatal(err)
	}
	got, err := resolveLFS(root, filename, pointer)
	if err != nil || !bytes.Equal(got, data) {
		t.Fatalf("missing resolved database: %v", err)
	}
	if _, err := resolveLFS(root, filename, data); err == nil {
		t.Fatal("accepted missing LFS metadata")
	}
}

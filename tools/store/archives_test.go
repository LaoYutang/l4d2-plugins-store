package main

import (
	"archive/zip"
	"bytes"
	"encoding/binary"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"testing"
)

func TestPackageReproducible(t *testing.T) {
	files := []packageFile{
		{Path: "README.md", Data: []byte("说明")},
		{Path: "LICENSE", Data: []byte("license")},
		{Path: smRoot + "scripting/example.sp", Data: []byte("source fixture")},
		{Path: "left4dead2/scripts/vscripts/入口.nut", Data: []byte("script fixture")},
	}
	build := func() []byte {
		dest := filepath.Join(t.TempDir(), "plugin.zip")
		if err := writePackage(t.Context(), dest, "普通插件", files); err != nil {
			t.Fatal(err)
		}
		data, err := os.ReadFile(dest)
		if err != nil {
			t.Fatal(err)
		}
		return data
	}
	first := build()
	slices.Reverse(files)
	if !bytes.Equal(first, build()) {
		t.Fatal("different ZIP for same files")
	}
	r, err := zip.NewReader(bytes.NewReader(first), int64(len(first)))
	if err != nil {
		t.Fatal(err)
	}
	for _, f := range files {
		data, err := fs.ReadFile(r, f.Path)
		if err != nil || !bytes.Equal(data, f.Data) {
			t.Errorf("incorrect ZIP entry %q: %v", f.Path, err)
		}
	}
}

func TestPackagePaths(t *testing.T) {
	for _, bad := range []string{
		"../other", "/tmp/file", "left4dead2/../../file", "left4dead2/./file", "left4dead2//file",
		"left4dead2/..\\file", "left4dead2/cfg:stream", "left4dead2/nul.txt", "left4dead2/end. ",
		"left4dead2/left4dead2/file", "left4dead2/file\x00", "left4dead2/AGENTS.md", "AGENTS.md",
		"left4dead2/CFG/EXAMPLE", "left4dead2/cfg", "left4dead2/cfg/example/child", "other/file",
	} {
		if validatePackage("plugin", []packageFile{{Path: "left4dead2/cfg/example"}, {Path: bad}}) == nil {
			t.Errorf("accepted unsafe path %q", bad)
		}
	}
	if validatePackage("plugin", []packageFile{{Path: "README.md"}}) == nil {
		t.Fatal("missing runtime files")
	}
}

func rogueFixture() []packageFile {
	smx := make([]byte, 24)
	copy(smx, "FFPS")
	binary.LittleEndian.PutUint32(smx[7:], uint32(len(smx)))
	return []packageFile{
		{Path: "README.md", Data: []byte("说明")},
		{Path: smRoot + "gamedata/rogue_next.respawn.txt", Data: []byte("fixture")},
		{Path: smRoot + "gamedata/rogue_next.shotguns.txt", Data: []byte("fixture")},
		{Path: smRoot + "plugins/rogue_next.smx", Data: smx},
		{Path: "left4dead2/cfg/sourcemod/rogue_next.cfg", Data: []byte("fixture")},
	}
}

func TestRoguePackage(t *testing.T) {
	files := rogueFixture()
	dest := filepath.Join(t.TempDir(), "rogue.zip")
	if err := writePackage(t.Context(), dest, "Rogue-next", files); err != nil {
		t.Fatal(err)
	}
	r, err := zip.OpenReader(dest)
	if err != nil {
		t.Fatal(err)
	}
	defer r.Close()
	var got []string
	for _, f := range r.File {
		got = append(got, f.Name)
	}
	if !slices.Equal(got, roguePackages[0]) {
		t.Fatalf("unexpected Rogue entries %v", got)
	}
	if validatePackage("Rogue-next", files[:4]) == nil {
		t.Fatal("missing required configuration")
	}
	legacy := []packageFile{files[0], {Path: smRoot + "plugins/rogue_buff.smx", Data: files[3].Data}}
	if validatePackage("旧版肉鸽", legacy) != nil || validatePackage("Rogue-next", legacy) == nil {
		t.Fatal("incorrect legacy vs. Rogue-next package match")
	}
	for _, extra := range []string{"extra.sp", "extra.INC", "scripting/text.txt", "nested.zip", "test.md", "other.smx"} {
		if validatePackage("renamed", append(files, packageFile{Path: smRoot + extra})) == nil {
			t.Errorf("accepted %q under renamed Rogue plugin", extra)
		}
	}
	if validatePackage("ordinary", []packageFile{{Path: smRoot + "scripting/Rogue_Next.sp"}}) == nil {
		t.Fatal("accepted Rogue source in ordinary plugin")
	}
	nested, err := os.ReadFile(dest)
	if err != nil {
		t.Fatal(err)
	}
	for _, disguised := range [][]byte{nested, append([]byte("preamble"), nested...), []byte("~~~sourcepawn"), {0x1f, 0x8b, 0}} {
		files[0].Data = disguised
		bad := filepath.Join(t.TempDir(), "bad.zip")
		if writePackage(t.Context(), bad, "renamed", files) == nil {
			t.Error("did not reject disguised content")
		}
		if _, err := os.Stat(bad); !os.IsNotExist(err) {
			t.Error("unsafe data reached ZIP")
		}
	}
}

func TestStandaloneSIMutation(t *testing.T) {
	const dir = "自选-特感概率变异(提取自肉鸽)(v1.0.0)(laoyutang)"
	var files []packageFile
	for _, name := range []string{
		smRoot + "scripting/l4d2_si_mutation.sp", "README.md",
		smRoot + "plugins/l4d2_si_mutation.smx", "left4dead2/cfg/sourcemod/l4d2_si_mutation.cfg",
	} {
		data, err := os.ReadFile(filepath.Join("..", "..", "plugins", dir, name))
		if err != nil {
			t.Fatal(err)
		}
		// Windows 检出可能转换行尾，打包器读取的是 Git 中的 LF。
		if filepath.Ext(name) == ".sp" {
			data = bytes.ReplaceAll(data, []byte("\r\n"), []byte("\n"))
		}
		files = append(files, packageFile{Path: name, Data: data})
	}
	dest := filepath.Join(t.TempDir(), "standalone.zip")
	if err := writePackage(t.Context(), dest, dir, files); err != nil {
		t.Fatal(err)
	}
	for _, other := range []string{dir + "-改名", "其他肉鸽", "Rogue-next"} {
		if validatePackage(other, files) == nil {
			t.Errorf("accepted standalone source in %q", other)
		}
	}
	for _, extra := range []string{"scripting/private.sp", "scripting/private.inc", "scripting/rogue_next.sp", "plugins/rogue_next.smx"} {
		if validatePackage(dir, append(files, packageFile{Path: smRoot + extra})) == nil {
			t.Errorf("accepted extra file %q", extra)
		}
	}
	if validatePackage(dir, files[1:]) == nil || validatePackage(dir, rogueFixture()) == nil {
		t.Error("accepted incomplete or substituted package")
	}
	for i := range files {
		bad := slices.Clone(files)
		bad[i].Data = []byte("#include <private>")
		if filepath.Ext(bad[i].Path) == ".sp" {
			bad[i].Data = []byte("changed")
		}
		if writePackage(t.Context(), filepath.Join(t.TempDir(), "bad.zip"), dir, bad) == nil {
			t.Errorf("accepted unapproved source at %q", bad[i].Path)
		}
	}
}

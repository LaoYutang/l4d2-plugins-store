package main

import (
	"archive/zip"
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/binary"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path"
	"regexp"
	"slices"
	"strings"
	"time"
	"unicode/utf8"
)

type packageFile struct {
	Path string // 相对 ZIP 根目录，使用正斜杠。
	Data []byte
	lfs  *lfsObject
}

// 无论在哪个系统打包，都须能在 Linux 和 Windows 安全解压。
var invalidComponent = regexp.MustCompile(`(?i)[<>:"\\|?*\x00-\x1f]|[. ]$|^(con|prn|aux|nul|com[1-9¹²³]|lpt[1-9¹²³]) *(\.|$)`)

// 同时检查条目名和文件名，防止改名后绕过检查。按路径排序，必须整组匹配。
const smRoot = "left4dead2/addons/sourcemod/"

// 此独立版名称含“肉鸽”。仅允许这份已核对的单文件源码，其他文件仍做肉鸽内容检查。
const (
	siMutationDir    = "自选-特感概率变异(提取自肉鸽)(v1.0.0)(laoyutang)"
	siMutationSource = smRoot + "scripting/l4d2_si_mutation.sp"
	siMutationSHA256 = "7cd8782f2dc02356c0829219ff8e72b49ad159d47495830e558e3fcda61860f0"
)

var roguePackages = [][]string{
	{"README.md", smRoot + "gamedata/rogue_next.respawn.txt", smRoot + "gamedata/rogue_next.shotguns.txt",
		smRoot + "plugins/rogue_next.smx", "left4dead2/cfg/sourcemod/rogue_next.cfg"},
	{"README.md", smRoot + "plugins/rogue_buff.smx"},
	{"README.md", smRoot + "data/rogue_random_map.cfg", smRoot + "gamedata/rogue_random_map.txt",
		smRoot + "plugins/rogue_random_map.smx"},
}

var rogueName = regexp.MustCompile(`(?i)rogue|肉鸽`)
var rogueNextName = regexp.MustCompile(`(?i)rogue[-_ ]?next|完整战役rogue`)

func isRoguePackage(directory string, files []packageFile) bool {
	return rogueName.MatchString(directory) || slices.ContainsFunc(files, func(f packageFile) bool {
		return rogueName.MatchString(f.Path)
	})
}

func validatePackage(directory string, files []packageFile) error {
	if directory == "." || !fs.ValidPath(directory) || strings.Contains(directory, "/") || invalidComponent.MatchString(directory) {
		return fmt.Errorf("invalid plugin directory %q", directory)
	}
	seen := make(map[string]bool)
	hasRuntime := false
	for _, f := range files {
		name := f.Path
		if !fs.ValidPath(name) || strings.EqualFold(path.Base(name), "AGENTS.md") {
			return fmt.Errorf("invalid package path %q", name)
		}
		for part := range strings.SplitSeq(name, "/") {
			if invalidComponent.MatchString(part) {
				return fmt.Errorf("invalid package path %q", name)
			}
		}
		key := strings.ToLower(name)
		if seen[key] || strings.HasPrefix(key, "left4dead2/left4dead2/") {
			return fmt.Errorf("duplicate package path or runtime root %q", name)
		}
		seen[key] = true
		if strings.HasPrefix(name, "left4dead2/") {
			hasRuntime = true
		} else if !strings.EqualFold(name, "README.md") && name != "LICENSE" {
			return fmt.Errorf("unexpected file at package root %q", name)
		}
	}
	for name := range seen {
		for parent := path.Dir(name); parent != "."; parent = path.Dir(parent) {
			if seen[parent] {
				return fmt.Errorf("file/directory conflict at %q", parent)
			}
		}
	}
	if !hasRuntime {
		return fmt.Errorf("%q has no left4dead2 files", directory)
	}
	if !isRoguePackage(directory, files) {
		return nil
	}
	if rogueNextName.MatchString(directory) && !seen[smRoot+"plugins/rogue_next.smx"] {
		return fmt.Errorf("missing rogue_next.smx in %q", directory)
	}
	var names []string
	for _, f := range files {
		names = append(names, f.Path)
	}
	slices.Sort(names)
	packages := roguePackages
	if directory == siMutationDir {
		packages = [][]string{{
			"README.md", smRoot + "plugins/l4d2_si_mutation.smx", siMutationSource,
			"left4dead2/cfg/sourcemod/l4d2_si_mutation.cfg",
		}}
	}
	for _, allowed := range packages {
		if slices.Equal(names, allowed) {
			return nil
		}
	}
	return fmt.Errorf("files in %q do not match a Rogue allowlist", directory)
}

// 除路径白名单外，拦截文本中的二进制控制符和常见 SourcePawn 标记。
var unsafeRogueText = regexp.MustCompile(`(?im)[\x00-\x08\x0b\x0c\x0e-\x1f]|^\s*(` +
	`#(include|pragma|define|tryinclude)\b|(\x60{3}|~~~)\s*(sourcepawn|pawn|sp)\b|` +
	`(public|stock|native|forward|static|void|bool|float|int)\s+(\w+\s+)?\w+\s*[(])`)

func validRogueFile(directory, name string, data []byte) bool {
	if reader, _ := zip.NewReader(bytes.NewReader(data), int64(len(data))); reader != nil {
		return false // 包括附加在正常文件末尾的 ZIP。
	}
	if directory == siMutationDir && name == siMutationSource {
		return fmt.Sprintf("%x", sha256.Sum256(data)) == siMutationSHA256
	}
	if path.Ext(name) == ".smx" {
		// 核对编译后的 SMX 文件头以及其中声明的磁盘长度。
		return len(data) >= 24 && string(data[:4]) == "FFPS" && int(binary.LittleEndian.Uint32(data[7:])) == len(data)
	}
	data = bytes.TrimPrefix(data, []byte("\ufeff"))
	return len(data) > 0 && utf8.Valid(data) && !unsafeRogueText.Match(data)
}

func writePackage(ctx context.Context, dest, directory string, files []packageFile) error {
	if err := validatePackage(directory, files); err != nil {
		return err
	}
	rogue := isRoguePackage(directory, files)
	if rogue {
		for _, f := range files {
			if !validRogueFile(directory, f.Path, f.Data) {
				return fmt.Errorf("invalid Rogue file or embedded source/archive in %q", f.Path)
			}
		}
	}
	files = slices.Clone(files)
	slices.SortFunc(files, func(a, b packageFile) int { return strings.Compare(a.Path, b.Path) })
	out, err := os.OpenFile(dest, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0o644)
	if err != nil {
		return err
	}
	err = writeZip(ctx, out, files)
	if closeErr := out.Close(); err == nil {
		err = closeErr
	}
	if err != nil {
		return err
	}

	// 枚举真实 ZIP，与已校验的清单逐项比较，再检查肉鸽文件的实际内容。
	archive, err := zip.OpenReader(dest)
	if err != nil {
		return err
	}
	defer archive.Close()
	if len(archive.File) != len(files) {
		return fmt.Errorf("unexpected entry count in %q", dest)
	}
	// 每个包复用一块解压缓冲区，避免同时保留多份平台文件。
	var buf bytes.Buffer
	for i, entry := range archive.File {
		if err := context.Cause(ctx); err != nil {
			return err
		}
		file := files[i]
		size := int64(len(file.Data))
		if file.lfs != nil {
			size = file.lfs.size
		}
		if entry.Name != file.Path || !entry.Mode().IsRegular() || entry.UncompressedSize64 != uint64(size) {
			return fmt.Errorf("unexpected entry %q in %q", entry.Name, dest)
		}
		r, err := entry.Open()
		if err != nil {
			return err
		}
		if file.lfs != nil {
			err = file.lfs.verify(r, io.Discard)
		} else {
			buf.Reset()
			buf.Grow(len(file.Data) + bytes.MinRead)
			_, err = buf.ReadFrom(r)
			if err == nil && (!bytes.Equal(buf.Bytes(), file.Data) || (rogue && !validRogueFile(directory, entry.Name, buf.Bytes()))) {
				err = fmt.Errorf("invalid ZIP contents at %q", entry.Name)
			}
		}
		r.Close()
		if err != nil {
			return err
		}
	}
	return nil
}

func writeZip(ctx context.Context, out io.Writer, files []packageFile) error {
	w := zip.NewWriter(out)
	for _, file := range files {
		if err := context.Cause(ctx); err != nil {
			return err
		}
		header := &zip.FileHeader{Name: file.Path, Method: zip.Deflate, Modified: time.Date(1980, 1, 1, 0, 0, 0, 0, time.UTC)}
		header.SetMode(0o644)
		entry, err := w.CreateHeader(header)
		if err != nil {
			return err
		}
		if file.lfs != nil {
			err = file.lfs.copyTo(entry)
		} else {
			_, err = entry.Write(file.Data)
		}
		if err != nil {
			return err
		}
	}
	return w.Close()
}

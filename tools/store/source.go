package main

import (
	"bufio"
	"bytes"
	"context"
	"crypto/sha256"
	"fmt"
	"io"
	"io/fs"
	"os"
	"os/exec"
	"path"
	"regexp"
	"strconv"
	"strings"
	"unicode/utf8"
)

func git(args ...string) ([]byte, error) {
	cmd := exec.Command("git", args...)
	cmd.Stderr = os.Stderr
	return cmd.Output()
}

type sourcePackage struct {
	directory string
	files     []packageFile
}

// 按 Git 树的原始顺序保留文件清单，与 cat-file 输出一一对应。
func inventory(tree []byte) ([]sourcePackage, string, error) {
	var groups []sourcePackage
	var ids strings.Builder
	for _, item := range bytes.Split(bytes.TrimSuffix(tree, []byte{0}), []byte{0}) {
		if len(item) == 0 {
			continue
		}
		header, filename, ok := strings.Cut(string(item), "\t")
		fields := strings.Fields(header)
		parts := strings.SplitN(filename, "/", 3)
		if !ok || len(fields) != 3 || (fields[0] != "100644" && fields[0] != "100755") ||
			fields[1] != "blob" || len(parts) != 3 || parts[0] != "plugins" ||
			!fs.ValidPath(filename) || !utf8.ValidString(filename) || strings.ContainsAny(filename, "\\:\r\n\t") {
			return nil, "", fmt.Errorf("unsafe entry or non-regular file: %q", filename)
		}
		directory, rel := parts[1], parts[2]
		if len(groups) == 0 || groups[len(groups)-1].directory != directory {
			groups = append(groups, sourcePackage{directory: directory})
		}
		if rel == "AGENTS.md" {
			continue
		}
		group := &groups[len(groups)-1]
		group.files = append(group.files, packageFile{Path: rel})
		ids.WriteString(fields[2] + "\n")
	}
	for _, group := range groups {
		if err := validatePackage(group.directory, group.files); err != nil {
			return nil, "", fmt.Errorf("%s: %w", group.directory, err)
		}
	}
	return groups, ids.String(), nil
}

var lfsPointer = regexp.MustCompile(`^version https://git-lfs.github.com/spec/v1\noid sha256:([0-9a-f]{64})\nsize ([0-9]+)\n?$`)

type lfsObject struct {
	root, filename, digest string
	size                   int64
}

func resolveLFS(root *os.Root, filename string, data []byte) (*lfsObject, error) {
	if !bytes.HasPrefix(data, []byte("version https://git-lfs.github.com/")) {
		if strings.EqualFold(path.Ext(filename), ".mmdb") {
			return nil, fmt.Errorf("%s: missing Git LFS metadata", filename)
		}
		return nil, nil
	}
	pointer := lfsPointer.FindSubmatch(data)
	if pointer == nil {
		return nil, fmt.Errorf("%s: invalid Git LFS pointer", filename)
	}
	info, err := root.Lstat(filename)
	if err != nil {
		return nil, err
	}
	if !info.Mode().IsRegular() || info.Size() <= 0 || strconv.FormatInt(info.Size(), 10) != string(pointer[2]) {
		return nil, fmt.Errorf("%s: missing or wrong-sized LFS object, run git lfs pull", filename)
	}
	return &lfsObject{root.Name(), filename, string(pointer[1]), info.Size()}, nil
}

// 按需流式读取大对象，压缩和解压复核时都以提交中的指针为准。
func (o *lfsObject) copyTo(dst io.Writer) error {
	f, err := os.OpenInRoot(o.root, o.filename)
	if err != nil {
		return err
	}
	defer f.Close()
	return o.verify(f, dst)
}

func (o *lfsObject) verify(src io.Reader, dst io.Writer) error {
	r := bufio.NewReader(src)
	const prefix = "version https://git-lfs.github.com/"
	if head, _ := r.Peek(len(prefix)); string(head) == prefix {
		return fmt.Errorf("%s: unresolved Git LFS pointer", o.filename)
	}
	h := sha256.New()
	n, err := io.Copy(io.MultiWriter(dst, h), r)
	if err != nil {
		return err
	}
	if n != o.size || fmt.Sprintf("%x", h.Sum(nil)) != o.digest {
		return fmt.Errorf("%s: invalid Git LFS content", o.filename)
	}
	return nil
}

func readBlob(r *bufio.Reader) ([]byte, error) {
	line, err := r.ReadString('\n')
	if err != nil {
		return nil, err
	}
	fields := strings.Fields(line)
	if len(fields) != 3 || fields[1] != "blob" {
		return nil, fmt.Errorf("unexpected git cat-file response: %q", line)
	}
	size, err := strconv.ParseUint(fields[2], 10, 31)
	if err != nil {
		return nil, err
	}
	buf := make([]byte, size+1)
	if _, err := io.ReadFull(r, buf); err != nil {
		return nil, err
	}
	if buf[size] != '\n' {
		return nil, fmt.Errorf("missing blob terminator")
	}
	return buf[:size], nil
}

// 只读提交里的 blob，避免未跟踪文件、工作区改动和 autocrlf 影响发布。
func readPlugins(ctx context.Context, commit string, visit func(sourcePackage) error) error {
	tree, err := git("ls-tree", "-rz", commit, "--", "plugins")
	if err != nil {
		return err
	}
	groups, ids, err := inventory(tree)
	if err != nil {
		return err
	}
	root, err := os.OpenRoot(".")
	if err != nil {
		return err
	}
	defer root.Close()
	cmd := exec.CommandContext(ctx, "git", "cat-file", "--batch")
	cmd.Stdin, cmd.Stderr = strings.NewReader(ids), os.Stderr
	stdout, err := cmd.StdoutPipe()
	if err != nil {
		return err
	}
	if err = cmd.Start(); err != nil {
		return err
	}
	defer func() {
		if cmd.ProcessState == nil {
			stdout.Close()
			cmd.Wait()
		}
	}()
	r := bufio.NewReader(stdout)
	for g, group := range groups {
		dir, files := group.directory, group.files
		for i, f := range files {
			if err := context.Cause(ctx); err != nil {
				return err
			}
			data, err := readBlob(r)
			if err != nil {
				return err
			}
			obj, err := resolveLFS(root, "plugins/"+dir+"/"+f.Path, data)
			if err != nil {
				return err
			}
			if obj == nil {
				files[i].Data = data
			} else if isRoguePackage(dir, files) {
				// 肉鸽文件必须先做完整内容检查。
				var content bytes.Buffer
				if err := obj.copyTo(&content); err != nil {
					return err
				}
				files[i].Data = content.Bytes()
			} else {
				files[i].lfs = obj
			}
		}
		if err := visit(group); err != nil {
			return err
		}
		groups[g].files = nil
	}
	return cmd.Wait()
}

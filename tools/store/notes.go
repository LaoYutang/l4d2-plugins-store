package main

import (
	"fmt"
	"regexp"
	"strings"
)

var fullSHA = regexp.MustCompile("^[0-9a-f]{40}$")

// 正式发布使用上一次商店标签的实际提交，首发只追溯本次 push。
func releaseNotes(count int, current string, previous *release, before string) (string, error) {
	var notes strings.Builder
	notes.WriteString("## 插件变更\n\n")
	base := before
	if previous == nil {
		fmt.Fprintf(&notes, "首次发布当前全部 %d 项。\n\n", count)
	} else {
		fmt.Fprintf(&notes, "当前共 %d 项。以下是自上次发布以来的插件提交。\n\n", count)
		resolved, err := git("rev-parse", "--verify", "--quiet", "refs/tags/"+previous.Tag+"^{commit}")
		if err != nil {
			return "", fmt.Errorf("cannot resolve previous release tag %s: %w", previous.Tag, err)
		}
		base = strings.TrimSpace(string(resolved))
		if previous.Tag != tagPrefix+base {
			return "", fmt.Errorf("unexpected target for previous tag %s", previous.Tag)
		}
	}
	if !fullSHA.MatchString(base) || base == strings.Repeat("0", 40) {
		return notes.String() + "没有有效的推送起点，未追溯仓库旧记录。", nil
	}
	if _, err := git("merge-base", "--is-ancestor", base, current); err != nil {
		return notes.String() + "无法确认完整的提交范围，未列出变更记录。", nil
	}
	// 只取标题和完整提交哈希。排除合并提交，避免与分支上的原始提交重复。
	data, err := git("log", "--full-history", "--no-merges", "--reverse", "--topo-order", "--format=%H%x00%s", base+".."+current, "--", "plugins/")
	if err != nil {
		return "", err
	}
	if len(data) == 0 {
		return notes.String() + "本次没有涉及插件目录的提交。", nil
	}
	for line := range strings.SplitSeq(strings.TrimSuffix(string(data), "\n"), "\n") {
		sha, subject, ok := strings.Cut(line, "\x00")
		if !ok || !fullSHA.MatchString(sha) {
			return "", fmt.Errorf("invalid plugin commit in git log")
		}
		// 用行内代码呈现提交标题，避免标题里的 Markdown 产生链接或提及用户。
		subject = strings.ReplaceAll(strings.Join(strings.Fields(subject), " "), "\x60", "｀")
		if notes.Len()+len(subject) > 120000 {
			fmt.Fprintf(&notes, "\n其余记录请查看[完整提交范围](https://github.com/%s/compare/%s...%s)。", repository, base, current)
			break
		}
		fmt.Fprintf(&notes, "- [%s](https://github.com/%s/commit/%s) \x60%s\x60\n", sha[:8], repository, sha, subject)
	}
	return notes.String(), nil
}

package main

import (
	"fmt"
	"time"
)

type uploadPlan struct {
	pending                   []int
	reused, resumed, removals int
}

// 不能沿用旧的 Release 列表。有人可能已公开本草稿，或移除了清单依赖的 Release。
func (g github) refresh(draft release, previous *release) (*history, error) {
	current, fresh, err := g.findReleases(draft.Tag)
	if err != nil {
		return nil, err
	}
	if current == nil || !current.Draft || current.Prerelease || current.ID != draft.ID || current.Target != draft.Target {
		return nil, fmt.Errorf("draft changed during staging")
	}
	// 只认本次选定的前序。即使它已删除，也不能倒退到更早的清单。
	if previous != nil && fresh.previous != nil && fresh.previous.ID == previous.ID &&
		fresh.previous.Tag == previous.Tag && fresh.previous.Target == previous.Target {
		if err := fresh.load(g); err != nil {
			return nil, err
		}
	}
	return fresh, nil
}

// 清单始终取自本次完整构建。优先核对本草稿已保存的 ZIP，再按完整目录名查前序。
func (g github) plan(b *build, draft release, existing map[string]asset, h *history) (uploadPlan, error) {
	plan := uploadPlan{removals: len(h.entries)}
	for i, p := range b.Plugins {
		if _, present := h.entries[p.Name]; present {
			plan.removals--
		}
		file := p.zip()
		var link string
		if a, ok := existing[file.Name]; ok {
			if !a.matches(file, draft) {
				return plan, fmt.Errorf("draft asset mismatch: %s", file.Name)
			}
			plan.resumed++
			link = a.publicURL(draft)
		} else {
			var err error
			link, err = h.reusable(g, p)
			if err != nil {
				return plan, err
			}
			if link == "" {
				plan.pending = append(plan.pending, i)
				continue
			}
			plan.reused++
		}
		b.Plugins[i].DownloadURL = &link
	}
	known := plan.resumed
	if _, ok := existing[catalogName]; ok {
		if len(plan.pending) > 0 {
			return plan, fmt.Errorf("incomplete draft already contains %s, refusing to overwrite it", catalogName)
		}
		known++
	}
	if known != len(existing) {
		return plan, fmt.Errorf("unexpected asset in draft")
	}
	return plan, nil
}

func (g github) stage(b *build, draft release, upload string, h *history) error {
	start := time.Now()
	existing, err := g.assets(draft.ID)
	if err != nil {
		return err
	}
	plan, err := g.plan(b, draft, existing, h)
	if err != nil {
		return err
	}
	resumed, uploaded := plan.resumed, 0
	for len(plan.pending) > 0 {
		total := len(plan.pending)
		fmt.Printf("Uploading %d ZIPs serially.\n", total)
		for n, index := range plan.pending {
			file := b.Plugins[index].zip()
			large := file.Size >= 10<<20
			if large {
				fmt.Printf("Starting ZIP %d/%d (%d bytes): %s\n", n+1, total, file.Size, file.Label)
			}
			a, err := g.uploadFile(b.out, upload, file)
			if err != nil {
				return err
			}
			if !a.matches(file, draft) {
				return fmt.Errorf("upload failed verification: %s", file.Name)
			}
			existing[file.Name] = a
			link := a.publicURL(draft)
			b.Plugins[index].DownloadURL = &link
			uploaded++
			if large || (n+1)%20 == 0 || n+1 == total {
				fmt.Printf("Uploaded ZIP %d/%d: %s\n", n+1, total, file.Label)
			}
		}
		if plan.reused == 0 {
			break
		}
		// 上传期间旧资产可能已被移除。写清单前重新核对，每轮只补传失效项。
		fresh, err := g.refresh(draft, h.previous)
		if err != nil {
			return err
		}
		plan, err = g.plan(b, draft, existing, fresh)
		if err != nil {
			return err
		}
	}

	file, err := b.writeCatalog()
	if err != nil {
		return err
	}
	saved, ok := existing[catalogName]
	if !ok {
		saved, err = g.uploadFile(b.out, upload, file)
		if err != nil {
			return err
		}
		existing[catalogName] = saved
	}
	if !saved.matches(file, draft) {
		return fmt.Errorf("catalog failed verification")
	}
	fmt.Printf("Staged %d ZIPs and %s in %s. reused=%d uploaded=%d resumed=%d removals=%d\n",
		len(b.Plugins), catalogName, time.Since(start).Round(time.Millisecond), plan.reused, uploaded, resumed, plan.removals)

	start = time.Now()
	verified, err := g.assets(draft.ID)
	if err != nil {
		return err
	}
	if len(verified) != len(existing) {
		return fmt.Errorf("unexpected draft asset count")
	}
	for name, want := range existing {
		got := verified[name]
		got.DownloadURL = got.publicURL(draft)
		want.DownloadURL = want.publicURL(draft)
		if got.DownloadURL == "" || got != want {
			return fmt.Errorf("draft failed verification: %s", name)
		}
	}
	fmt.Printf("Verified %d draft assets in %s.\n", len(verified), time.Since(start).Round(time.Millisecond))
	if plan.reused > 0 {
		fresh, err := g.refresh(draft, h.previous)
		if err != nil {
			return err
		}
		for _, p := range b.Plugins {
			if _, staged := verified[zipName(p.Name)]; staged {
				continue
			}
			link, err := fresh.reusable(g, p)
			if err != nil {
				return err
			}
			if link == "" || p.DownloadURL == nil || link != *p.DownloadURL {
				return fmt.Errorf("public ZIP changed after staging: %s", p.Name)
			}
		}
	}
	return nil
}

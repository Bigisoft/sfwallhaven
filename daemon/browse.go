// Browse: pages of small previews to choose from, and the previews saved on
// the phone that Browse, History and Favorites show.
//
// All of this runs beside the main loop, which can be busy with a download for
// a while. It never touches the state; sync hands it a copy of what it needs.
package main

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"log"
	"math/rand"
	"net/url"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"sync"
	"time"
)

const (
	maxPreviewBytes = 2 << 20          // largest preview accepted
	previewLimit    = 20 << 20         // saved previews, not counting history and favorites
	previewSlots    = 6                // previews loaded at the same time
	knownSize       = 1000             // browsed wallpapers remembered for use
	callTime        = 20 * time.Second // the app stops waiting after 25
	openTime        = 2 * time.Minute  // for the full picture, on slow Wi-Fi too
	readyAge        = 24 * time.Hour   // how long a sorted page stays good
	readyRetry      = 15 * time.Minute

	stillLoading = "loading" // answer of open when the app should ask again
)

// browsePage is one page as the app gets it.
type browsePage struct {
	Items []entry `json:"items"`
	Seed  string  `json:"seed"`
	More  bool    `json:"more"`
	Error string  `json:"error,omitempty"`
}

// readyPage is the first page, loaded ahead on Wi-Fi.
type readyPage struct {
	browsePage
	Sig  string `json:"sig"`
	Time int64  `json:"time"`
}

type browser struct {
	dir     string // saved previews
	file    string // the ready page
	openDir string // the full picture opened last

	mu       sync.Mutex
	known    map[string]entry // browsed, by id
	order    []string         // ids in known, oldest first
	lists    map[string]entry // history, favorites and queue, by id
	keep     map[string]bool  // previews tidy leaves alone
	favs     map[string]bool
	blocked  map[string]bool
	ready    *readyPage
	retryAt  time.Time
	loading  map[string]chan struct{} // previews on their way
	openID   string
	openFile string
	stopOpen context.CancelFunc
	openDone chan struct{} // closed when the download ends, nil when none runs
	patience time.Duration // how long open keeps the app waiting

	slots     chan struct{}
	preparing sync.Mutex
}

var validSeed = regexp.MustCompile(`^[A-Za-z0-9]{0,16}$`)

func newBrowser(dir, file, openDir string) *browser {
	b := &browser{dir: dir, file: file, openDir: openDir, known: map[string]entry{},
		loading: map[string]chan struct{}{}, slots: make(chan struct{}, previewSlots), patience: callTime}
	// left behind by an earlier run
	for _, p := range []string{filepath.Join(openDir, "open-*"), filepath.Join(dir, "*.part")} {
		old, _ := filepath.Glob(p)
		for _, f := range old {
			os.Remove(f)
		}
	}
	if raw, err := os.ReadFile(file); err == nil {
		var r readyPage
		if json.Unmarshal(raw, &r) == nil && validSeed.MatchString(r.Seed) {
			items := r.Items[:0]
			for _, e := range r.Items {
				if validID.MatchString(e.ID) {
					e.File, e.Fav = "", false // never a part of a page
					items = append(items, sanitize(e))
				}
			}
			r.Items = items
			b.ready = &r
			b.remember(items)
		}
	}
	return b
}

// sync takes over what the main loop knows; called after every change of it.
func (b *browser) sync(st *state) {
	lists, keep := map[string]entry{}, map[string]bool{}
	favs, blocked := map[string]bool{}, map[string]bool{}
	for _, l := range [][]entry{st.Entries, st.Queue, st.Favorites} {
		for _, e := range l {
			lists[e.ID] = e
			keep[e.ID] = true
		}
	}
	for _, e := range st.Favorites {
		favs[e.ID] = true
	}
	for _, id := range st.Blocked {
		blocked[id] = true
		keep[id] = true // for the list of the blocked ones
	}
	b.mu.Lock()
	b.lists, b.keep, b.favs, b.blocked = lists, keep, favs, blocked
	b.mu.Unlock()
}

// remember keeps browsed wallpapers, so that they can be used later.
// The caller holds mu, or is the only one that knows b.
func (b *browser) remember(list []entry) {
	for _, e := range list {
		if _, ok := b.known[e.ID]; !ok {
			b.order = append(b.order, e.ID)
		}
		b.known[e.ID] = e
	}
	for len(b.order) > knownSize {
		delete(b.known, b.order[0])
		b.order = b.order[1:]
	}
}

func (b *browser) entry(id string) (entry, bool) {
	b.mu.Lock()
	defer b.mu.Unlock()
	if e, ok := b.lists[id]; ok {
		return e, true // may name a file on the phone
	}
	e, ok := b.known[id]
	return e, ok
}

// ---------- pages ----------

// load asks Wallhaven for one page.
func (b *browser) load(ctx context.Context, s settings, page int, seed string) (browsePage, error) {
	if s.sorting != "random" {
		seed = ""
	} else if seed == "" {
		seed = fmt.Sprintf("%06x", rand.Intn(1<<24))
	}
	r, err := search(ctx, s, page, seed)
	if err != nil {
		return browsePage{}, err
	}
	p := browsePage{Seed: seed, More: page < r.Meta.LastPage}
	for i := range r.Data {
		if w := &r.Data[i]; validID.MatchString(w.ID) && suits(w, s) {
			p.Items = append(p.Items, w.entry())
		}
	}
	b.mu.Lock()
	b.remember(p.Items)
	b.mu.Unlock()
	return p, nil
}

// page gives one page to the app; the first one may be ready already.
func (b *browser) page(n int, seed string) browsePage {
	if n < 1 {
		n = 1
	}
	if !validSeed.MatchString(seed) {
		seed = ""
	}
	s := loadSettings()
	if n == 1 && seed == "" {
		if p := b.takeReady(s); p != nil {
			return b.mark(*p)
		}
	}
	if s.wifiOnly && !onWifi() {
		return browsePage{Items: []entry{}, Error: "Waiting for Wi-Fi (Wi-Fi only is on)"}
	}
	ctx, cancel := context.WithTimeout(context.Background(), callTime)
	defer cancel()
	p, err := b.load(ctx, s, n, seed)
	if err != nil {
		return browsePage{Items: []entry{}, Error: err.Error()}
	}
	if n == 1 && s.sorting != "random" {
		b.store(p, s) // the next opening need not ask again
	}
	b.tidy(previewLimit) // before the previews of this page come
	return b.mark(p)
}

// mark leaves out blocked wallpapers and marks favorites.
func (b *browser) mark(p browsePage) browsePage {
	b.mu.Lock()
	defer b.mu.Unlock()
	out := []entry{}
	for _, e := range p.Items {
		if !b.blocked[e.ID] {
			e.Fav = b.favs[e.ID]
			out = append(out, e)
		}
	}
	p.Items = out
	return p
}

// takeReady gives the page loaded ahead, if it still fits. A random one is
// given once only, so that each opening shows other pictures.
func (b *browser) takeReady(s settings) *browsePage {
	b.mu.Lock()
	defer b.mu.Unlock()
	r := b.ready
	if r == nil || r.Sig != s.signature() {
		return nil
	}
	if s.sorting == "random" {
		b.ready = nil
		os.Remove(b.file)
	} else if age := time.Since(time.Unix(r.Time, 0)); age < 0 || age > readyAge {
		return nil
	}
	return &r.browsePage
}

// prepare loads the first page and its previews ahead, on Wi-Fi and only when
// there is none for the settings. An old sorted page is not renewed here, so
// nothing is loaded day after day for someone who never opens Browse.
func (b *browser) prepare() {
	if !b.preparing.TryLock() {
		return
	}
	defer b.preparing.Unlock()
	s := loadSettings()
	if s.source == "favorites" || s.prefetch == 0 || !onWifi() {
		return
	}
	b.mu.Lock()
	skip := b.ready != nil && b.ready.Sig == s.signature() || time.Now().Before(b.retryAt)
	b.mu.Unlock()
	if skip {
		return
	}
	ctx, cancel := context.WithTimeout(context.Background(), callTime)
	defer cancel()
	p, err := b.load(ctx, s, 1, "")
	if err != nil {
		log.Printf("browse: loading ahead failed (%v), next try in %v", err, readyRetry)
		b.mu.Lock()
		b.retryAt = time.Now().Add(readyRetry)
		b.mu.Unlock()
		return
	}
	var wg sync.WaitGroup
	for _, e := range p.Items {
		wg.Add(1)
		go func(id string) { defer wg.Done(); b.preview(id) }(e.ID)
	}
	wg.Wait()
	b.store(p, s)
	b.tidy(previewLimit)
}

// store keeps a first page for the next opening.
func (b *browser) store(p browsePage, s settings) {
	r := &readyPage{browsePage: p, Sig: s.signature(), Time: time.Now().Unix()}
	raw, _ := json.Marshal(r)
	b.mu.Lock()
	defer b.mu.Unlock()
	b.ready = r
	err := os.WriteFile(b.file+".tmp", raw, 0600)
	if err == nil {
		err = os.Rename(b.file+".tmp", b.file)
	}
	if err != nil {
		log.Printf("browse: %v", err)
	}
}

// ---------- previews ----------

// preview gives the local file with the small picture of a wallpaper, loading
// it when it is not there yet; "" when there is none to be had now.
func (b *browser) preview(id string) string {
	if !validID.MatchString(id) {
		return ""
	}
	file := filepath.Join(b.dir, id+".jpg")
	ctx, cancel := context.WithTimeout(context.Background(), callTime)
	defer cancel()
	for {
		if _, err := os.Stat(file); err == nil {
			now := time.Now()
			_ = os.Chtimes(file, now, now) // tidy drops the longest unused first
			return file
		}
		b.mu.Lock()
		wait, busy := b.loading[id]
		if !busy {
			b.loading[id] = make(chan struct{})
		}
		b.mu.Unlock()
		if !busy {
			break
		}
		select {
		case <-wait:
			if _, err := os.Stat(file); err != nil {
				return ""
			}
		case <-ctx.Done():
			return ""
		}
	}
	defer func() {
		b.mu.Lock()
		close(b.loading[id])
		delete(b.loading, id)
		b.mu.Unlock()
	}()
	e, ok := b.entry(id)
	b.mu.Lock()
	blocked := b.blocked[id]
	b.mu.Unlock()
	s := loadSettings()
	if !ok && !blocked || ok && e.Thumb == "" || (s.wifiOnly && !onWifi()) {
		return ""
	}
	select {
	case b.slots <- struct{}{}:
		defer func() { <-b.slots }()
	case <-ctx.Done():
		return ""
	}
	// the wait for a slot does not count for the download
	ctx, cancel = context.WithTimeout(context.Background(), callTime)
	defer cancel()
	if err := os.MkdirAll(b.dir, 0700); err != nil {
		log.Printf("preview: %v", err)
		return ""
	}
	if !ok { // of a blocked wallpaper only the id is known
		var err error
		if e, _, err = loadInfo(ctx, id, s.apiKey); err != nil {
			log.Printf("preview %s: %v", id, err)
			return ""
		}
	}
	if err := fetchFile(ctx, e.Thumb, file, maxPreviewBytes); err != nil {
		log.Printf("preview %s: %v", id, err)
		return ""
	}
	return file
}

// tag is one tag of a wallpaper; Wallhaven colours it by its purity.
type tag struct {
	Name   string `json:"name"`
	Purity string `json:"purity"` // sfw, sketchy or nsfw
}

// tags gives the tags of a wallpaper as JSON, kept beside its preview; "" when
// they are not to be had now.
func (b *browser) tags(id string) string {
	if !validID.MatchString(id) {
		return ""
	}
	file := filepath.Join(b.dir, id+".tags")
	if raw, err := os.ReadFile(file); err == nil {
		return string(raw)
	}
	s := loadSettings()
	if s.wifiOnly && !onWifi() {
		return ""
	}
	ctx, cancel := context.WithTimeout(context.Background(), callTime)
	defer cancel()
	_, list, err := loadInfo(ctx, id, s.apiKey)
	if err != nil {
		log.Printf("tags %s: %v", id, err)
		return ""
	}
	raw, _ := json.Marshal(list)
	if err := os.MkdirAll(b.dir, 0700); err == nil {
		// a name of its own, as two can ask at once
		tmp := fmt.Sprintf("%s.%06x.part", file, rand.Intn(1<<24))
		if os.WriteFile(tmp, raw, 0600) == nil {
			_ = os.Rename(tmp, file)
		}
	}
	return string(raw)
}

// loadInfo asks Wallhaven about one wallpaper.
func loadInfo(ctx context.Context, id, apiKey string) (entry, []tag, error) {
	u := "https://wallhaven.cc/api/v1/w/" + id
	if apiKey != "" {
		u += "?" + url.Values{"apikey": {apiKey}}.Encode()
	}
	resp, err := get(ctx, u)
	if err != nil {
		return entry{}, nil, err
	}
	defer resp.Body.Close()
	var r struct {
		Data struct {
			wallpaper
			Tags []tag `json:"tags"`
		} `json:"data"`
	}
	if err := json.NewDecoder(io.LimitReader(resp.Body, 1<<20)).Decode(&r); err != nil {
		return entry{}, nil, fmt.Errorf("bad answer from Wallhaven: %v", err)
	}
	r.Data.ID = id
	out := []tag{}
	for _, t := range r.Data.Tags {
		if t.Purity != "sfw" && t.Purity != "sketchy" && t.Purity != "nsfw" {
			t.Purity = ""
		}
		if t.Name != "" {
			out = append(out, t)
		}
	}
	return r.Data.entry(), out, nil
}

// tidy drops the previews unused for longest until the rest fits into limit.
// Those of history, favorites, blocked ones and the ready page stay and are not counted.
func (b *browser) tidy(limit int64) {
	b.mu.Lock()
	keep := map[string]bool{}
	for id := range b.keep {
		keep[id] = true
	}
	if b.ready != nil {
		for _, e := range b.ready.Items {
			keep[e.ID] = true
		}
	}
	b.mu.Unlock()
	list, err := os.ReadDir(b.dir)
	if err != nil {
		return
	}
	// tags whose preview is gone go too
	defer func() {
		for _, f := range list {
			id, isTags := strings.CutSuffix(f.Name(), ".tags")
			if !isTags || keep[id] {
				continue
			}
			if _, err := os.Stat(filepath.Join(b.dir, id+".jpg")); err != nil {
				os.Remove(filepath.Join(b.dir, f.Name()))
			}
		}
	}()
	var files []os.FileInfo
	var total int64
	for _, f := range list {
		id, isPreview := strings.CutSuffix(f.Name(), ".jpg")
		if !isPreview || keep[id] {
			continue
		}
		if i, err := f.Info(); err == nil {
			files = append(files, i)
			total += i.Size()
		}
	}
	sort.Slice(files, func(i, j int) bool { return files[i].ModTime().Before(files[j].ModTime()) })
	for _, f := range files {
		if total <= limit {
			return
		}
		if os.Remove(filepath.Join(b.dir, f.Name())) == nil {
			total -= f.Size()
		}
	}
}

// ---------- the opened wallpaper ----------

// open loads the full picture of a wallpaper that is looked at, on Wi-Fi only,
// and gives its file, or stillLoading when that takes longer than the app waits.
// Only the last one is kept; opening another one stops a download that runs.
func (b *browser) open(id string) string {
	if f := b.opened(id); f != "" {
		return f
	}
	e, ok := b.entry(id)
	if !ok || !validID.MatchString(id) {
		return ""
	}
	if e.File != "" {
		if _, err := os.Stat(e.File); err == nil {
			return e.File
		}
	}
	if !onWifi() {
		return ""
	}
	b.mu.Lock()
	if b.openID != id || b.openDone == nil {
		b.startOpen(e)
	}
	done := b.openDone
	b.mu.Unlock()
	select {
	case <-done:
		return b.opened(id)
	case <-time.After(b.patience):
		return stillLoading
	}
}

// startOpen begins the download of the full picture and stops an earlier one.
// The caller holds mu.
func (b *browser) startOpen(e entry) {
	if b.stopOpen != nil {
		b.stopOpen()
	}
	if b.openFile != "" {
		os.Remove(b.openFile)
	}
	ctx, cancel := context.WithTimeout(context.Background(), openTime)
	done := make(chan struct{})
	b.stopOpen, b.openID, b.openFile, b.openDone = cancel, e.ID, "", done
	// a name of its own, as the same wallpaper can be opened twice
	file := filepath.Join(b.openDir, fmt.Sprintf("open-%s-%06x%s", e.ID, rand.Intn(1<<24), e.ext()))
	go func() {
		defer cancel()
		err := fetchFile(ctx, e.Path, file, maxFileBytes)
		b.mu.Lock()
		defer b.mu.Unlock()
		defer close(done)
		if b.openDone != done { // another one was opened meanwhile
			os.Remove(file)
			return
		}
		b.openDone = nil
		if err != nil {
			log.Printf("open %s: %v", e.ID, err)
			return
		}
		b.openFile = file
	}()
}

// opened gives the full picture if this wallpaper is the one opened last.
func (b *browser) opened(id string) string {
	b.mu.Lock()
	defer b.mu.Unlock()
	if b.openID == id {
		return b.openFile
	}
	return ""
}

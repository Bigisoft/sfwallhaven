package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"image"
	"image/jpeg"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"
)

// fakeWeb answers in place of wallhaven.cc and counts what was asked for.
type fakeWeb struct {
	sync.Mutex
	hits   map[string]int // "search", "thumb", "full"
	seeds  []string
	items  []wallpaper
	last   int
	fail   int // status to answer with, 0 = fine
	bad    bool
	thumbs int       // bytes added to a preview
	tags   string    // the tags of every wallpaper, as JSON
	info   wallpaper // what a question for one wallpaper gives
	hold   chan struct{}
}

func (f *fakeWeb) RoundTrip(r *http.Request) (*http.Response, error) {
	f.Lock()
	kind := "full"
	if strings.Contains(r.URL.Path, "/search") {
		kind = "search"
		f.seeds = append(f.seeds, r.URL.Query().Get("seed"))
	} else if strings.Contains(r.URL.Path, "/api/v1/w/") {
		kind = "info"
	} else if strings.HasPrefix(r.URL.Host, "th.") {
		kind = "thumb"
	}
	f.hits[kind]++
	fail, bad, hold := f.fail, f.bad, f.hold
	var body []byte
	switch {
	case kind == "search":
		var res searchResult
		res.Data, res.Meta.LastPage = f.items, f.last
		body, _ = json.Marshal(res)
	case kind == "info":
		w, _ := json.Marshal(f.info)
		body = []byte(`{"data":` + string(w[:len(w)-1]) + `,"tags":` + f.tags + `}}`)
	case bad:
		body = []byte("<html>not a picture</html>")
	default:
		body = append(picture(), make([]byte, f.thumbs)...)
	}
	f.Unlock()
	if hold != nil {
		select {
		case <-hold:
		case <-r.Context().Done():
			return nil, r.Context().Err()
		}
	}
	code := 200
	if fail != 0 {
		code = fail
	}
	return &http.Response{StatusCode: code, Header: http.Header{}, Body: io.NopCloser(bytes.NewReader(body)),
		ContentLength: int64(len(body)), Request: r}, nil
}

func (f *fakeWeb) count(kind string) int {
	f.Lock()
	defer f.Unlock()
	return f.hits[kind]
}

func picture() []byte {
	var b bytes.Buffer
	_ = jpeg.Encode(&b, image.NewRGBA(image.Rect(0, 0, 6, 8)), nil)
	return b.Bytes()
}

func paper(id string) wallpaper {
	w := wallpaper{ID: id, Path: "https://w.wallhaven.cc/full/" + id + ".jpg", Resolution: "1200x2400",
		DimX: 1200, DimY: 2400, FileType: "image/jpeg"}
	w.Thumbs.Original = "https://th.wallhaven.cc/orig/" + id + ".jpg"
	w.Thumbs.Large = "https://th.wallhaven.cc/lg/" + id + ".jpg"
	return w
}

// setup gives a browser on an empty folder, a fake Wallhaven and Wi-Fi.
func setup(t *testing.T, ids ...string) (*browser, *fakeWeb) {
	t.Helper()
	dir := t.TempDir()
	web := &fakeWeb{hits: map[string]int{}, last: 3}
	for _, id := range ids {
		web.items = append(web.items, paper(id))
	}
	oldTransport, oldWifi, oldConf := client.Transport, onWifi, conf.m
	client.Transport = web
	onWifi = func() bool { return true }
	conf.m = map[string]string{}
	t.Cleanup(func() { client.Transport, onWifi, conf.m = oldTransport, oldWifi, oldConf })
	return newBrowser(filepath.Join(dir, "previews"), filepath.Join(dir, "browse.json"), dir), web
}

func set(key, value string) {
	conf.Lock()
	m := map[string]string{key: value}
	for k, v := range conf.m {
		if k != key {
			m[k] = v
		}
	}
	conf.m = m
	conf.Unlock()
}

func ids(p browsePage) string {
	var out []string
	for _, e := range p.Items {
		out = append(out, e.ID)
	}
	return strings.Join(out, " ")
}

func TestPageLeavesOutWhatIsNotWanted(t *testing.T) {
	b, web := setup(t, "aa1", "bb2", "cc3", "dd4", "../x")
	web.items[1].DimX = 3000 // landscape, while portrait only is on
	web.items[3].DimY = maxSide + 1
	b.sync(&state{Blocked: []string{"cc3"}, Favorites: []entry{{ID: "aa1"}}})
	p := b.page(1, "")
	if ids(p) != "aa1" || p.Error != "" || !p.More {
		t.Fatalf("got %q error %q more %v", ids(p), p.Error, p.More)
	}
	if !p.Items[0].Fav {
		t.Error("a favorite must be marked")
	}
	if p.Items[0].Thumb != "https://th.wallhaven.cc/orig/aa1.jpg" {
		t.Errorf("the uncropped preview is wanted, got %q", p.Items[0].Thumb)
	}
}

func TestRandomPagesShareOneSeed(t *testing.T) {
	b, web := setup(t, "aa1")
	p := b.page(1, "")
	if p.Seed == "" {
		t.Fatal("a random page needs a seed for the next one")
	}
	b.page(2, p.Seed)
	if len(web.seeds) != 2 || web.seeds[0] != p.Seed || web.seeds[1] != p.Seed {
		t.Fatalf("seeds %v, want twice %q", web.seeds, p.Seed)
	}
	if p := b.page(3, p.Seed); p.More {
		t.Error("the last page must say so")
	}
}

func TestPageSaysWhyItIsEmpty(t *testing.T) {
	b, web := setup(t, "aa1")
	web.fail = 429
	if p := b.page(1, ""); !strings.Contains(p.Error, "rate limit") {
		t.Errorf("error %q", p.Error)
	}
	set("wifionly", "true")
	onWifi = func() bool { return false }
	before := web.count("search")
	if p := b.page(1, ""); !strings.Contains(p.Error, "Wi-Fi") {
		t.Errorf("error %q", p.Error)
	}
	if web.count("search") != before {
		t.Error("mobile data was used with Wi-Fi only on")
	}
}

func TestPreviewIsKept(t *testing.T) {
	b, web := setup(t, "aa1")
	b.page(1, "")
	file := b.preview("aa1")
	if _, err := os.Stat(file); file == "" || err != nil {
		t.Fatalf("no preview: %q %v", file, err)
	}
	onWifi = func() bool { return false }
	set("wifionly", "true")
	if b.preview("aa1") != file || web.count("thumb") != 1 {
		t.Error("a saved preview must be used again, also without Wi-Fi")
	}
	if b.preview("zz9") != "" || b.preview("../aa1") != "" {
		t.Error("an unknown id must give nothing")
	}
}

func TestPreviewAskedTwiceLoadsOnce(t *testing.T) {
	b, web := setup(t, "aa1")
	b.page(1, "")
	web.Lock()
	web.hold = make(chan struct{})
	web.Unlock()
	var wg sync.WaitGroup
	got := make([]string, 5)
	for i := range got {
		wg.Add(1)
		go func() { defer wg.Done(); got[i] = b.preview("aa1") }()
	}
	time.Sleep(50 * time.Millisecond)
	close(web.hold)
	wg.Wait()
	for _, g := range got {
		if g == "" {
			t.Fatal("one of the askers got nothing")
		}
	}
	if n := web.count("thumb"); n != 1 {
		t.Errorf("loaded %d times", n)
	}
}

func TestPreviewRefusesWhatIsNoPicture(t *testing.T) {
	b, web := setup(t, "aa1")
	b.page(1, "")
	web.bad = true
	if f := b.preview("aa1"); f != "" {
		t.Errorf("got %q", f)
	}
	web.bad, web.thumbs = false, maxPreviewBytes
	if f := b.preview("aa1"); f != "" {
		t.Errorf("too large, got %q", f)
	}
	if left, _ := os.ReadDir(b.dir); len(left) != 0 {
		t.Errorf("%d files left behind", len(left))
	}
}

func TestTidyKeepsHistoryAndFavorites(t *testing.T) {
	b, _ := setup(t)
	_ = os.MkdirAll(b.dir, 0700)
	old := time.Now().Add(-time.Hour)
	for i := 0; i < 10; i++ {
		f := filepath.Join(b.dir, fmt.Sprintf("p%d.jpg", i))
		_ = os.WriteFile(f, make([]byte, 1000), 0600)
		_ = os.Chtimes(f, old, old.Add(time.Duration(i)*time.Minute))
	}
	b.sync(&state{Entries: []entry{{ID: "p0"}}, Favorites: []entry{{ID: "p1"}}})
	b.tidy(3000)
	var left []string
	files, _ := os.ReadDir(b.dir)
	for _, f := range files {
		left = append(left, strings.TrimSuffix(f.Name(), ".jpg"))
	}
	if s := strings.Join(left, " "); s != "p0 p1 p7 p8 p9" {
		t.Errorf("left %q", s)
	}
}

func TestReadyPageOpensWithoutTheNetwork(t *testing.T) {
	b, web := setup(t, "aa1", "bb2")
	b.prepare()
	if web.count("search") != 1 || web.count("thumb") != 2 {
		t.Fatalf("prepared with %v", web.hits)
	}
	b.prepare()
	if web.count("search") != 1 {
		t.Error("a ready page must not be prepared again")
	}
	// it survives a restart of the service, and leaves out what was blocked since
	b = newBrowser(b.dir, b.file, b.openDir)
	b.sync(&state{Blocked: []string{"bb2"}})
	p := b.page(1, "")
	if ids(p) != "aa1" || p.Seed == "" || web.count("search") != 1 {
		t.Fatalf("got %q, %d searches", ids(p), web.count("search"))
	}
	// random: the next opening shows other pictures
	b.page(1, "")
	if web.count("search") != 2 {
		t.Error("the same random page was shown twice")
	}
}

func TestReadyPageGoesWithTheSettings(t *testing.T) {
	b, web := setup(t, "aa1")
	b.prepare()
	set("query", "'forest'")
	b.page(1, "")
	if web.count("search") != 2 {
		t.Error("the page of the old search was shown")
	}
	set("sorting", "'toplist'")
	b.prepare()
	b.page(1, "")
	b.page(1, "")
	if web.count("search") != 3 {
		t.Errorf("a sorted page stays good for a while, %d searches", web.count("search"))
	}
	b.ready.Time = time.Now().Add(-2 * readyAge).Unix()
	b.page(1, "")
	if web.count("search") != 4 {
		t.Error("an old sorted page was shown")
	}
}

func TestPrepareOnlyWhenWanted(t *testing.T) {
	for name, stop := range map[string]func(){
		"mobile data":      func() { onWifi = func() bool { return false } },
		"favorites only":   func() { set("source", "'favorites'") },
		"pre-download off": func() { set("prefetch", "0") },
	} {
		b, web := setup(t, "aa1")
		stop()
		b.prepare()
		if web.count("search") != 0 {
			t.Errorf("%s: prepared anyway", name)
		}
	}
	b, web := setup(t, "aa1")
	web.fail = 500
	b.prepare()
	b.prepare()
	if web.count("search") != 1 {
		t.Error("tried again right after a failure")
	}
}

func TestOpenLoadsTheSharpPictureOnWifiOnly(t *testing.T) {
	b, web := setup(t, "aa1", "bb2")
	b.page(1, "")
	onWifi = func() bool { return false }
	if b.open("aa1") != "" || web.count("full") != 0 {
		t.Fatal("the full picture was loaded over mobile data")
	}
	onWifi = func() bool { return true }
	first := b.open("aa1")
	if first == "" || b.opened("aa1") != first {
		t.Fatalf("got %q, opened %q", first, b.opened("aa1"))
	}
	second := b.open("bb2")
	if second == "" || b.opened("aa1") != "" {
		t.Error("only the last opened picture is kept")
	}
	if _, err := os.Stat(first); err == nil {
		t.Error("the earlier picture is still on the phone")
	}
}

func TestOpenStopsTheEarlierDownload(t *testing.T) {
	b, web := setup(t, "aa1", "bb2")
	b.page(1, "")
	web.Lock()
	web.hold = make(chan struct{})
	web.Unlock()
	done := make(chan string, 1)
	go func() { done <- b.open("aa1") }()
	for web.count("full") == 0 {
		time.Sleep(time.Millisecond)
	}
	last := make(chan string, 1)
	go func() { last <- b.open("bb2") }()
	select {
	case f := <-done:
		if f != "" {
			t.Errorf("got %q", f)
		}
	case <-time.After(3 * time.Second):
		t.Error("the earlier download went on")
	}
	close(web.hold)
	if <-last == "" {
		t.Error("the later one was stopped too")
	}
}

func TestLookupFindsABrowsedWallpaper(t *testing.T) {
	b, _ := setup(t, "aa1")
	d := &daemon{st: &state{}, br: b}
	if d.lookup("aa1") != nil {
		t.Fatal("found before it was shown")
	}
	b.page(1, "")
	if e := d.lookup("aa1"); e == nil || e.Path != "https://w.wallhaven.cc/full/aa1.jpg" {
		t.Fatalf("got %+v", e)
	}
}

func TestFetchUsesTheOpenedPicture(t *testing.T) {
	b, web := setup(t, "aa1")
	d := &daemon{st: &state{}, br: b}
	b.page(1, "")
	b.open("aa1")
	dst := filepath.Join(t.TempDir(), "x.jpg")
	if err := d.fetch(*d.lookup("aa1"), dst); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(dst); err != nil || web.count("full") != 1 {
		t.Errorf("%v, loaded %d times", err, web.count("full"))
	}
}

func TestTagsAreKept(t *testing.T) {
	b, web := setup(t, "aa1")
	web.tags = `[{"name":"forest","purity":"sfw"},{"name":"thigh strap","purity":"sketchy"},{"name":"odd","purity":"<b>"},{"name":"","purity":"sfw"}]`
	want := `[{"name":"forest","purity":"sfw"},{"name":"thigh strap","purity":"sketchy"},{"name":"odd","purity":""}]`
	if got := b.tags("aa1"); got != want {
		t.Fatalf("got %s", got)
	}
	onWifi = func() bool { return false }
	set("wifionly", "true")
	if got := b.tags("aa1"); got != want || web.count("info") != 1 {
		t.Errorf("saved tags must be used again, got %s after %d requests", got, web.count("info"))
	}
	if b.tags("bb2") != "" || b.tags("../aa1") != "" || web.count("info") != 1 {
		t.Error("nothing may be asked over mobile data or for a bad id")
	}
}

func TestTagsNoneIsAnAnswerAndAFailureIsNot(t *testing.T) {
	b, web := setup(t)
	web.tags = `[]`
	if got := b.tags("aa1"); got != "[]" {
		t.Errorf("got %q", got)
	}
	web.fail = 429
	if got := b.tags("bb2"); got != "" {
		t.Errorf("got %q", got)
	}
	web.fail = 0
	if got := b.tags("bb2"); got != "[]" {
		t.Errorf("a failure was kept: %q", got)
	}
}

func TestTidyDropsTagsWithTheirPreview(t *testing.T) {
	b, _ := setup(t)
	_ = os.MkdirAll(b.dir, 0700)
	for _, f := range []string{"p0.jpg", "p0.tags", "p1.jpg", "p1.tags", "p2.tags", "p3.tags"} {
		_ = os.WriteFile(filepath.Join(b.dir, f), make([]byte, 1000), 0600)
	}
	b.sync(&state{Entries: []entry{{ID: "p0"}, {ID: "p3"}}})
	b.tidy(0)
	var left []string
	files, _ := os.ReadDir(b.dir)
	for _, f := range files {
		left = append(left, f.Name())
	}
	if s := strings.Join(left, " "); s != "p0.jpg p0.tags p3.tags" {
		t.Errorf("left %q", s)
	}
}

func TestOpenUsesAFavoriteOnThePhone(t *testing.T) {
	b, web := setup(t, "aa1")
	b.page(1, "")
	file := filepath.Join(t.TempDir(), "fav.jpg")
	_ = os.WriteFile(file, picture(), 0600)
	fav := entry{ID: "aa1", File: file}
	b.sync(&state{Favorites: []entry{fav}, Entries: []entry{{ID: "aa1"}}})
	if got := b.open("aa1"); got != file || web.count("full") != 0 {
		t.Errorf("got %q after %d downloads", got, web.count("full"))
	}
}

func TestBlockedShowAPreviewAndGoOneByOne(t *testing.T) {
	b, web := setup(t)
	old := stateFile
	stateFile = filepath.Join(t.TempDir(), "state.json")
	defer func() { stateFile = old }()
	web.tags = `[]`
	web.info = paper("aa1")
	d := &daemon{st: &state{Blocked: []string{"aa1", "bb2", "cc3"}}, br: b}
	b.sync(d.st)
	// only the id of a blocked wallpaper is known, the rest is asked for
	if f := b.preview("aa1"); f == "" || web.count("info") != 1 {
		t.Fatalf("got %q after %d requests", f, web.count("info"))
	}
	if b.preview("zz9") != "" || web.count("info") != 1 {
		t.Error("asked for a wallpaper nobody blocked")
	}
	b.tidy(0)
	if _, err := os.Stat(filepath.Join(b.dir, "aa1.jpg")); err != nil {
		t.Error("the preview of a blocked wallpaper was dropped")
	}
	if got, _ := d.blockedJSON(); got != `["cc3","bb2","aa1"]` {
		t.Errorf("newest first is wanted, got %s", got)
	}
	if msg, err := d.unblock("bb2"); err != nil || msg != "Unblocked" {
		t.Errorf("%q %v", msg, err)
	}
	if got, _ := d.blockedJSON(); got != `["cc3","aa1"]` {
		t.Errorf("got %s", got)
	}
	if _, err := d.unblock("bb2"); err == nil {
		t.Error("unblocked twice")
	}
}

func TestSearchTextLeavesOutTags(t *testing.T) {
	for _, c := range []struct{ query, exclude, want string }{
		{"", "", ""},
		{"forest", "", "forest"},
		{" forest ", "text, car", "forest -text -car"},
		{"", "night sky,Emma (Nikke) , ,", `-"night sky" -"Emma (Nikke)"`},
		{"", `-text, #car, "night sky", a"b`, `-text -car -"night sky" -ab`},
	} {
		if got := searchText(c.query, c.exclude); got != c.want {
			t.Errorf("%q without %q: got %q, want %q", c.query, c.exclude, got, c.want)
		}
	}
}

func TestScrollingKeepsTheLimit(t *testing.T) {
	b, _ := setup(t, "aa1")
	_ = os.MkdirAll(b.dir, 0700)
	f, err := os.Create(filepath.Join(b.dir, "old.jpg"))
	if err != nil {
		t.Fatal(err)
	}
	_ = f.Truncate(previewLimit + 1)
	f.Close()
	b.page(2, "abc")
	if _, err := os.Stat(filepath.Join(b.dir, "old.jpg")); err == nil {
		t.Error("the saved previews went past the limit while scrolling")
	}
}

func TestWifiOnlyHoldsForFavoriteAndSave(t *testing.T) {
	b, web := setup(t, "aa1")
	dir := t.TempDir()
	oldState, oldFav, oldPictures := stateFile, favDir, picturesDir
	stateFile, favDir, picturesDir = filepath.Join(dir, "state.json"), dir, filepath.Join(dir, "p")
	defer func() { stateFile, favDir, picturesDir = oldState, oldFav, oldPictures }()
	d := &daemon{st: &state{}, br: b}
	b.page(1, "")
	set("wifionly", "true")
	onWifi = func() bool { return false }
	if msg, err := d.saveToGallery("aa1"); err == nil || !strings.Contains(err.Error(), "Wi-Fi") {
		t.Errorf("save: %q %v", msg, err)
	}
	if msg, err := d.setFavorite("aa1", true); err == nil || !strings.Contains(err.Error(), "Wi-Fi") {
		t.Errorf("favorite: %q %v", msg, err)
	}
	if n := web.count("full"); n != 0 {
		t.Errorf("%d pictures loaded over mobile data", n)
	}
}

func TestSortedPageLoadedLiveIsReadyNextTime(t *testing.T) {
	b, web := setup(t, "aa1")
	set("sorting", "'toplist'")
	b.prepare()
	b.ready.Time = time.Now().Add(-2 * readyAge).Unix()
	b.page(1, "")
	b.page(1, "")
	if n := web.count("search"); n != 2 {
		t.Errorf("%d searches, the page loaded live was not kept", n)
	}
}

func TestReadyPageNamesNoFiles(t *testing.T) {
	b, _ := setup(t)
	raw := `{"items":[{"id":"aa1","file":"/etc/passwd","fav":true}],"seed":"","sig":"x","time":1}`
	_ = os.WriteFile(b.file, []byte(raw), 0600)
	b = newBrowser(b.dir, b.file, b.openDir)
	if e, ok := b.entry("aa1"); !ok || e.File != "" || e.Fav {
		t.Errorf("got %+v", e)
	}
}

func TestBlockTakesOnlyIds(t *testing.T) {
	b, _ := setup(t)
	d := &daemon{st: &state{}, br: b}
	if _, err := d.block("<b>x</b>"); err == nil || len(d.st.Blocked) != 0 {
		t.Errorf("blocked %v, %v", d.st.Blocked, err)
	}
}

func TestOpenGoesOnWhenTheAppStopsWaiting(t *testing.T) {
	b, web := setup(t, "aa1")
	b.page(1, "")
	b.patience = 20 * time.Millisecond
	web.Lock()
	web.hold = make(chan struct{})
	web.Unlock()
	if got := b.open("aa1"); got != stillLoading {
		t.Fatalf("got %q", got)
	}
	close(web.hold)
	b.patience = 5 * time.Second
	if got := b.open("aa1"); got == "" || got == stillLoading || web.count("full") != 1 {
		t.Errorf("got %q after %d downloads", got, web.count("full"))
	}
}

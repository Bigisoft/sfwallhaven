// sfwallhaven: changes the Sailfish OS ambience (home and lock screen
// wallpaper) to a Wallhaven image on a schedule. Settings live in dconf under
// /apps/sfwallhaven/ and are edited by the Wallhaven app; status is written
// back under /apps/sfwallhaven/status/. Runs as a systemd user service.
//
// Features: history, favorites (stored locally, can be the only source),
// blocking (ids and excluded tags) and pre-download of the next images on
// Wi-Fi so changes are instant and cost no mobile data. browse.go adds pages
// of previews to choose from.
package main

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"image"
	_ "image/jpeg"
	_ "image/png"
	"io"
	"log"
	"math/rand"
	"net/http"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/godbus/dbus/v5"
)

const (
	confPrefix   = "/apps/sfwallhaven/"
	busName      = "org.sfwallhaven"
	objPath      = "/org/sfwallhaven"
	ambienceType = int32(1) // ContentInfo.Ambience
	seenSize     = 300
	entriesSize  = 100
	retryDelay   = 15 * time.Minute
	userAgent    = "sfwallhaven/1.1 (Sailfish OS)"
	maxFileBytes = 64 << 20         // largest download accepted
	maxPixels    = 40_000_000       // largest image accepted, in pixels
	maxSide      = 10000            // longest side accepted, in pixels
	backoffMin   = time.Minute      // first wait after a failed pre-download
	backoffMax   = time.Hour        // longest wait after repeated failures
	confPoll     = 10 * time.Minute // fallback re-read of the settings
)

var (
	home        = os.Getenv("HOME")
	dataDir     = filepath.Join(home, ".local/share/sfwallhaven")
	cacheDir    = filepath.Join(dataDir, "cache")
	favDir      = filepath.Join(dataDir, "favorites")
	keptDir     = filepath.Join(dataDir, "kept")
	stateFile   = filepath.Join(dataDir, "state.json")
	previewDir  = filepath.Join(dataDir, "previews")
	browseFile  = filepath.Join(dataDir, "browse.json")
	picturesDir = filepath.Join(home, "Pictures", "Wallhaven")
)

// ---------- settings (dconf) ----------

type settings struct {
	interval   int    // minutes, 0 = off
	dailyAt    int    // with a daily interval: minutes after midnight to change at
	source     string // "search" or "favorites"
	query      string
	exclude    string // comma separated tags to leave out
	categories string // general/anime/people bits, e.g. "100"
	purity     string // sfw/sketchy/nsfw bits
	sorting    string // random, toplist, favorites, views, date_added
	topRange   string // 1d 3d 1w 1M 3M 6M 1y
	minRes     string // e.g. 1032x2272
	portrait   bool
	wifiOnly   bool
	prefetch   int // images to keep ready (downloaded on Wi-Fi)
	apiKey     string
}

// signature identifies the search, so ready images can be dropped when it changes.
func (s settings) signature() string {
	return strings.Join([]string{s.query, s.exclude, s.categories, s.purity, s.sorting, s.topRange,
		s.minRes, strconv.FormatBool(s.portrait), s.apiKey}, "|")
}

// The settings are read with one "dconf dump" into a cache, re-read when
// "dconf watch" reports a change (and every confPoll as a fallback), so idle
// minutes spawn no processes.
var conf = struct {
	sync.Mutex
	m map[string]string
}{m: map[string]string{}}

// refreshConf reloads the cache from dconf; on failure the old values stay.
func refreshConf() {
	out, err := exec.Command("dconf", "dump", confPrefix).Output()
	if err != nil {
		log.Printf("dconf dump: %v", err)
		return
	}
	m := map[string]string{}
	root := false
	for _, line := range strings.Split(string(out), "\n") {
		line = strings.TrimSpace(line)
		if strings.HasPrefix(line, "[") {
			root = line == "[/]" // settings live at the top of the dir
			continue
		}
		if i := strings.Index(line, "="); root && i > 0 {
			m[line[:i]] = line[i+1:]
		}
	}
	conf.Lock()
	conf.m = m
	conf.Unlock()
}

// watchConf keeps the cache fresh: it follows "dconf watch" (ignoring our own
// status/ writes) and restarts it with a growing wait if it dies.
func watchConf() {
	dirty := make(chan struct{}, 1)
	mark := func() {
		select {
		case dirty <- struct{}{}:
		default:
		}
	}
	go func() {
		wait := 5 * time.Second
		for {
			start := time.Now()
			cmd := exec.Command("dconf", "watch", confPrefix)
			out, err := cmd.StdoutPipe()
			if err == nil {
				err = cmd.Start()
			}
			if err == nil {
				sc := bufio.NewScanner(out)
				for sc.Scan() {
					if k := sc.Text(); strings.HasPrefix(k, confPrefix) && !strings.HasPrefix(k, confPrefix+"status/") {
						mark()
					}
				}
				err = cmd.Wait()
			}
			log.Printf("dconf watch ended: %v", err)
			if time.Since(start) > time.Minute {
				wait = 5 * time.Second
			}
			time.Sleep(wait)
			if wait *= 2; wait > 5*time.Minute {
				wait = 5 * time.Minute
			}
			mark() // a change may have gone unseen meanwhile
		}
	}()
	poll := time.NewTicker(confPoll)
	defer poll.Stop()
	for {
		select {
		case <-dirty:
			time.Sleep(500 * time.Millisecond) // let a burst of writes finish
			select {
			case <-dirty:
			default:
			}
			refreshConf()
		case <-poll.C:
			refreshConf()
		}
	}
}

func dconfRead(key string) string {
	conf.Lock()
	v := strings.TrimSpace(conf.m[key])
	conf.Unlock()
	// strip GVariant type prefixes such as "int64 180" or "uint32 5"
	if i := strings.LastIndex(v, " "); i > 0 && !strings.HasPrefix(v, "'") && !strings.HasPrefix(v, "\"") {
		v = v[i+1:]
	}
	if len(v) >= 2 && (v[0] == '\'' || v[0] == '"') && v[len(v)-1] == v[0] {
		v = v[1 : len(v)-1]
		v = strings.ReplaceAll(v, `\'`, `'`)
		v = strings.ReplaceAll(v, `\\`, `\`)
	}
	return v
}

func dconfWrite(key, value string) {
	esc := strings.ReplaceAll(value, `\`, `\\`)
	esc = strings.ReplaceAll(esc, `'`, `\'`)
	if err := exec.Command("dconf", "write", confPrefix+key, "'"+esc+"'").Run(); err != nil {
		log.Printf("dconf write %s: %v", key, err)
	}
}

func str(key, def string) string {
	if v := dconfRead(key); v != "" {
		return v
	}
	return def
}

func boolean(key string, def bool) bool {
	switch dconfRead(key) {
	case "true":
		return true
	case "false":
		return false
	}
	return def
}

func integer(key string, def int) int {
	if v, err := strconv.Atoi(dconfRead(key)); err == nil && v >= 0 {
		return v
	}
	return def
}

func flag(on bool) string {
	if on {
		return "1"
	}
	return ""
}

// clockMinutes turns "HH:MM" into minutes after midnight (0 when invalid).
func clockMinutes(v string) int {
	var h, m int
	if n, _ := fmt.Sscanf(v, "%d:%d", &h, &m); n != 2 || h < 0 || h > 23 || m < 0 || m > 59 {
		return 0
	}
	return h*60 + m
}

// lastDailySlot is the latest time at or before now when the daily change
// was due: today at the chosen time, or yesterday if that is still ahead.
func lastDailySlot(now time.Time, at int) time.Time {
	y, mo, d := now.Date()
	t := time.Date(y, mo, d, at/60, at%60, 0, 0, now.Location())
	if t.After(now) {
		t = t.AddDate(0, 0, -1)
	}
	return t
}

func loadSettings() settings {
	s := settings{
		interval:   integer("interval", 180),
		dailyAt:    clockMinutes(str("dailytime", "00:00")),
		source:     str("source", "search"),
		query:      str("query", ""),
		exclude:    str("exclude", ""),
		categories: str("categories", "100"),
		purity:     str("purity", "100"),
		sorting:    str("sorting", "random"),
		topRange:   str("toprange", "1M"),
		minRes:     str("minres", "1032x2272"),
		portrait:   boolean("portrait", true),
		wifiOnly:   boolean("wifionly", false),
		prefetch:   integer("prefetch", 3),
		apiKey:     str("apikey", ""),
	}
	if s.categories == "000" || len(s.categories) != 3 {
		s.categories = "100"
	}
	if s.purity == "000" || len(s.purity) != 3 {
		s.purity = "100"
	}
	if s.prefetch > 10 {
		s.prefetch = 10
	}
	return s
}

// ---------- state (file) ----------

// entry is one wallpaper as kept in history, favorites and the ready queue.
type entry struct {
	ID    string `json:"id"`
	Thumb string `json:"thumb"`
	Path  string `json:"path"` // full image URL
	URL   string `json:"url"`  // wallhaven.cc page
	Res   string `json:"res"`
	Type  string `json:"type"`
	Time  string `json:"time"`
	File  string `json:"file,omitempty"` // local copy (favorites, queue)
	Fav   bool   `json:"fav,omitempty"`  // filled in for the app only
}

func (e entry) ext() string {
	if e.Type == "image/png" {
		return ".png"
	}
	return ".jpg"
}

type state struct {
	LastChange  int64    `json:"last_change"`
	LastAttempt int64    `json:"last_attempt"`
	AmbienceID  int64    `json:"ambience_id"`
	File        string   `json:"file"`
	ID          string   `json:"id"`
	Kept        bool     `json:"kept"`
	Seen        []string `json:"history"` // ids already shown, to avoid repeats
	Entries     []entry  `json:"entries"` // history, newest first
	Favorites   []entry  `json:"favorites"`
	Blocked     []string `json:"blocked"`
	Queue       []entry  `json:"queue"` // pre-downloaded, ready to use
	QueueSig    string   `json:"queue_sig"`
}

func loadState() *state {
	st := &state{}
	if b, err := os.ReadFile(stateFile); err == nil {
		_ = json.Unmarshal(b, st)
	}
	// drop anything with an id that could not have come from Wallhaven
	clean := func(l []entry) []entry {
		out := l[:0]
		for _, e := range l {
			if validID.MatchString(e.ID) {
				f := e.File
				e = sanitize(e)
				e.File = f
				out = append(out, e)
			}
		}
		return out
	}
	st.Entries, st.Favorites, st.Queue = clean(st.Entries), clean(st.Favorites), clean(st.Queue)
	return st
}

func (st *state) save() {
	b, _ := json.MarshalIndent(st, "", "  ")
	tmp := stateFile + ".tmp"
	if os.WriteFile(tmp, b, 0600) == nil {
		_ = os.Rename(tmp, stateFile)
	}
}

func contains(list []string, id string) bool {
	for _, v := range list {
		if v == id {
			return true
		}
	}
	return false
}

func find(list []entry, id string) int {
	for i := range list {
		if list[i].ID == id {
			return i
		}
	}
	return -1
}

func remove(list []entry, id string) []entry {
	out := list[:0]
	for _, e := range list {
		if e.ID != id {
			out = append(out, e)
		}
	}
	return out
}

func (st *state) isFav(id string) bool { return find(st.Favorites, id) >= 0 }

// lookup finds metadata for an id in history, favorites or the queue.
func (st *state) lookup(id string) *entry {
	for _, l := range [][]entry{st.Entries, st.Favorites, st.Queue} {
		if i := find(l, id); i >= 0 {
			e := l[i]
			return &e
		}
	}
	return nil
}

func (st *state) addEntry(e entry) {
	e.File, e.Fav = "", false
	e.Time = time.Now().Format("2 Jan 15:04")
	out := []entry{e}
	for _, old := range st.Entries {
		if old.ID != e.ID && len(out) < entriesSize {
			out = append(out, old)
		}
	}
	st.Entries = out
	if !contains(st.Seen, e.ID) {
		st.Seen = append(st.Seen, e.ID)
		if len(st.Seen) > seenSize {
			st.Seen = st.Seen[len(st.Seen)-seenSize:]
		}
	}
}

// ---------- Wallhaven ----------

type wallpaper struct {
	ID         string `json:"id"`
	URL        string `json:"url"`
	Path       string `json:"path"`
	Resolution string `json:"resolution"`
	DimX       int    `json:"dimension_x"`
	DimY       int    `json:"dimension_y"`
	FileType   string `json:"file_type"`
	Thumbs     struct {
		Large    string `json:"large"`
		Original string `json:"original"` // small too, but not cropped
	} `json:"thumbs"`
}

func (w wallpaper) entry() entry {
	thumb := w.Thumbs.Original
	if thumb == "" {
		thumb = w.Thumbs.Large
	}
	return sanitize(entry{ID: w.ID, Thumb: thumb, Path: w.Path, URL: w.URL, Res: w.Resolution, Type: w.FileType})
}

// sanitize blanks any link that is not https on wallhaven.cc; the page link
// is always rebuilt from the id.
func sanitize(e entry) entry {
	ok := func(s string) string {
		if u, err := url.Parse(s); err == nil && allowedURL(u) {
			return s
		}
		return ""
	}
	e.Thumb, e.Path = ok(e.Thumb), ok(e.Path)
	e.URL = "https://wallhaven.cc/w/" + e.ID
	return e
}

type searchResult struct {
	Data []wallpaper `json:"data"`
	Meta struct {
		LastPage int `json:"last_page"`
	} `json:"meta"`
}

// validID: Wallhaven ids are short alphanumeric strings; they end up in
// file names, so anything else is refused.
var validID = regexp.MustCompile(`^[A-Za-z0-9]{1,16}$`)

// allowedURL accepts only https URLs on wallhaven.cc and its subdomains.
func allowedURL(u *url.URL) bool {
	h := strings.ToLower(u.Hostname())
	return u.Scheme == "https" && (h == "wallhaven.cc" || strings.HasSuffix(h, ".wallhaven.cc"))
}

var client = &http.Client{
	Timeout: 90 * time.Second,
	CheckRedirect: func(req *http.Request, via []*http.Request) error {
		if len(via) >= 5 || !allowedURL(req.URL) {
			return errors.New("redirect outside wallhaven.cc refused")
		}
		return nil
	},
}

// waitError is a failure that asks to wait before the next try.
type waitError struct {
	msg   string
	after time.Duration
}

func (e *waitError) Error() string { return e.msg }

func get(ctx context.Context, u string) (*http.Response, error) {
	if pu, err := url.Parse(u); err != nil || !allowedURL(pu) {
		return nil, errors.New("refused a download outside wallhaven.cc")
	}
	req, err := http.NewRequestWithContext(ctx, "GET", u, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("User-Agent", userAgent)
	resp, err := client.Do(req)
	if err != nil {
		return nil, fmt.Errorf("no connection to Wallhaven")
	}
	if resp.StatusCode != 200 {
		resp.Body.Close()
		switch resp.StatusCode {
		case 401:
			return nil, errors.New("Wallhaven refused the API key")
		case 429:
			var after time.Duration
			if n, err := strconv.Atoi(strings.TrimSpace(resp.Header.Get("Retry-After"))); err == nil && n > 0 {
				after = time.Duration(n) * time.Second
			}
			return nil, &waitError{"Wallhaven rate limit, try again in a minute", after}
		}
		return nil, fmt.Errorf("Wallhaven answered HTTP %d", resp.StatusCode)
	}
	return resp, nil
}

// searchText joins the search words and the tags to leave out. Wallhaven takes
// a tag of several words only in quotes; without them it is not left out.
func searchText(query, exclude string) string {
	parts := []string{}
	if q := strings.TrimSpace(query); q != "" {
		parts = append(parts, q)
	}
	for _, t := range strings.Split(exclude, ",") {
		t = strings.TrimSpace(strings.ReplaceAll(t, `"`, ""))
		t = strings.TrimSpace(strings.TrimLeft(t, "-#"))
		if t == "" {
			continue
		}
		if strings.ContainsAny(t, " ():") {
			t = `"` + t + `"`
		}
		parts = append(parts, "-"+t)
	}
	return strings.Join(parts, " ")
}

func search(ctx context.Context, s settings, page int, seed string) (*searchResult, error) {
	v := url.Values{}
	v.Set("q", searchText(s.query, s.exclude))
	v.Set("categories", s.categories)
	v.Set("purity", s.purity)
	v.Set("sorting", s.sorting)
	if s.sorting == "toplist" {
		v.Set("topRange", s.topRange)
	}
	if s.sorting == "random" && seed != "" {
		v.Set("seed", seed)
	}
	if s.minRes != "" {
		v.Set("atleast", s.minRes)
	}
	if s.portrait {
		v.Set("ratios", "portrait")
	}
	if s.apiKey != "" {
		v.Set("apikey", s.apiKey)
	}
	v.Set("page", strconv.Itoa(page))
	resp, err := get(ctx, "https://wallhaven.cc/api/v1/search?"+v.Encode())
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	var r searchResult
	if err := json.NewDecoder(io.LimitReader(resp.Body, 4<<20)).Decode(&r); err != nil {
		return nil, fmt.Errorf("bad answer from Wallhaven: %v", err)
	}
	return &r, nil
}

// pick finds a wallpaper that is not blocked, not current and not queued,
// preferring ones never shown before.
func pick(s settings, st *state) (*wallpaper, error) {
	seed := fmt.Sprintf("%06x", rand.Intn(1<<24))
	r, err := search(context.Background(), s, 1, seed)
	if err != nil {
		return nil, err
	}
	if len(r.Data) == 0 {
		return nil, errors.New("no wallpapers match these settings")
	}
	if s.sorting != "random" && r.Meta.LastPage > 1 {
		maxPage := r.Meta.LastPage
		if maxPage > 5 {
			maxPage = 5
		}
		if p := 1 + rand.Intn(maxPage); p > 1 {
			if r2, err := search(context.Background(), s, p, ""); err == nil && len(r2.Data) > 0 {
				r = r2
			}
		}
	}
	rand.Shuffle(len(r.Data), func(i, j int) { r.Data[i], r.Data[j] = r.Data[j], r.Data[i] })
	var fallback *wallpaper
	for i := range r.Data {
		w := &r.Data[i]
		if !validID.MatchString(w.ID) {
			continue
		}
		if !suits(w, s) || w.ID == st.ID || contains(st.Blocked, w.ID) || find(st.Queue, w.ID) >= 0 {
			continue
		}
		if !contains(st.Seen, w.ID) {
			return w, nil
		}
		if fallback == nil {
			fallback = w
		}
	}
	if fallback != nil {
		return fallback, nil
	}
	return nil, errors.New("no new wallpapers match these settings")
}

// suits tells whether a wallpaper fits the settings the search cannot check.
func suits(w *wallpaper, s settings) bool {
	return !oversized(w.DimX, w.DimY) && !(s.portrait && w.DimY <= w.DimX)
}

// oversized reports an image too large to hand to the system (0 = unknown).
func oversized(w, h int) bool {
	return w > maxSide || h > maxSide || w*h > maxPixels
}

// download saves the full image of e to dst.
func download(e entry, dst string) error {
	if !validID.MatchString(e.ID) {
		return errors.New("refused an invalid wallpaper id")
	}
	return fetchFile(context.Background(), e.Path, dst, maxFileBytes)
}

// fetchFile saves the picture at u to dst, if it is one and at most limit bytes.
func fetchFile(ctx context.Context, u, dst string, limit int64) error {
	resp, err := get(ctx, u)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	name := filepath.Base(dst)
	if resp.ContentLength > limit {
		log.Printf("download %s: %d bytes, over the limit", name, resp.ContentLength)
		return errors.New("the image is too large")
	}
	tmp := dst + ".part"
	f, err := os.Create(tmp)
	if err != nil {
		return err
	}
	n, err := io.Copy(f, io.LimitReader(resp.Body, limit+1))
	if cerr := f.Close(); err == nil {
		err = cerr
	}
	if err != nil {
		os.Remove(tmp)
		return fmt.Errorf("download failed: %v", err)
	}
	if n > limit {
		os.Remove(tmp)
		log.Printf("download %s: over %d bytes, dropped", name, limit)
		return errors.New("the image is too large")
	}
	if !isImage(tmp) {
		os.Remove(tmp)
		return errors.New("the download was not a JPEG or PNG image")
	}
	if err := checkSize(tmp); err != nil {
		os.Remove(tmp)
		log.Printf("download %s: %v", name, err)
		return errors.New("the image is too large or not a JPEG or PNG")
	}
	return os.Rename(tmp, dst)
}

// checkSize reads only the image header and refuses other types and huge pixel sizes.
func checkSize(path string) error {
	f, err := os.Open(path)
	if err != nil {
		return err
	}
	defer f.Close()
	cfg, format, err := image.DecodeConfig(f)
	if err != nil {
		return err
	}
	if format != "jpeg" && format != "png" {
		return fmt.Errorf("type %s refused", format)
	}
	if oversized(cfg.Width, cfg.Height) {
		return fmt.Errorf("%dx%d pixels refused", cfg.Width, cfg.Height)
	}
	return nil
}

// isImage checks the file starts with a JPEG or PNG signature.
func isImage(path string) bool {
	f, err := os.Open(path)
	if err != nil {
		return false
	}
	defer f.Close()
	b := make([]byte, 8)
	if n, _ := io.ReadFull(f, b); n < 8 {
		return false
	}
	return (b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) ||
		string(b) == "\x89PNG\r\n\x1a\n"
}

func copyFile(src, dst string) error {
	b, err := os.ReadFile(src)
	if err != nil {
		return err
	}
	return os.WriteFile(dst, b, 0600)
}

// ---------- network ----------

// onWifi reports whether the default route goes through a Wi-Fi interface.
// (a variable, so that tests can choose)
var onWifi = func() bool {
	b, err := os.ReadFile("/proc/net/route")
	if err != nil {
		return false
	}
	for _, line := range strings.Split(string(b), "\n")[1:] {
		f := strings.Fields(line)
		if len(f) > 2 && f[1] == "00000000" && strings.HasPrefix(f[0], "wlan") {
			return true
		}
	}
	return false
}

// ---------- daemon ----------

type job struct {
	fn    func() (string, error)
	reply chan string
}

type daemon struct {
	conn *dbus.Conn
	st   *state
	br   *browser
	jobs chan job

	// pre-download backoff (main loop only)
	prefetchFails int
	prefetchNext  time.Time
}

// prefetchFailed waits longer after each failure (1 min, doubling, up to 1 h),
// or as long as the server asked.
func (d *daemon) prefetchFailed(err error) {
	d.prefetchFails++
	wait := backoffMin
	for i := 1; i < d.prefetchFails && wait < backoffMax; i++ {
		wait *= 2
	}
	var we *waitError
	if errors.As(err, &we) && we.after > wait {
		wait = we.after
	}
	if wait > backoffMax {
		wait = backoffMax
	}
	d.prefetchNext = time.Now().Add(wait)
	log.Printf("pre-download failed (%v), next try in %v", err, wait)
}

func (d *daemon) ambienced() dbus.BusObject {
	return d.conn.Object("com.jolla.ambienced", "/com/jolla/ambienced")
}

func (d *daemon) status(busy bool, msg string) {
	dconfWrite("status/busy", flag(busy))
	dconfWrite("status/error", msg)
}

func (d *daemon) publish() {
	st := d.st
	d.br.sync(st)
	dconfWrite("status/id", st.ID)
	dconfWrite("status/file", st.File)
	if st.LastChange > 0 {
		dconfWrite("status/changed", time.Unix(st.LastChange, 0).Format("2 Jan 15:04"))
	}
	dconfWrite("status/kept", flag(st.Kept))
	dconfWrite("status/fav", flag(st.isFav(st.ID)))
	dconfWrite("status/queued", strconv.Itoa(len(st.Queue)))
	dconfWrite("status/blocked", strconv.Itoa(len(st.Blocked)))
	dconfWrite("status/favorites", strconv.Itoa(len(st.Favorites)))
}

// change shows the next wallpaper: a random favorite, a pre-downloaded one,
// or a fresh one from Wallhaven.
func (d *daemon) change() error {
	refreshConf() // pick up a setting changed a moment ago
	s := loadSettings()
	d.st.LastAttempt = time.Now().Unix()
	d.st.save()
	d.status(true, "")
	err := d.changeWith(s)
	if err != nil {
		log.Printf("change failed: %v", err)
		d.status(false, err.Error())
		return err
	}
	d.status(false, "")
	return nil
}

func (d *daemon) changeWith(s settings) error {
	if s.source == "favorites" {
		var choices []entry
		for _, f := range d.st.Favorites {
			if f.ID != d.st.ID && f.File != "" {
				if _, err := os.Stat(f.File); err == nil {
					choices = append(choices, f)
				}
			}
		}
		if len(choices) == 0 {
			if len(d.st.Favorites) == 1 && d.st.Favorites[0].ID == d.st.ID {
				return errors.New("only one favorite, add more to rotate")
			}
			return errors.New("no favorites yet: tap the wallpaper and add some")
		}
		f := choices[rand.Intn(len(choices))]
		file := filepath.Join(dataDir, "wallhaven-"+f.ID+f.ext())
		if err := copyFile(f.File, file); err != nil {
			return err
		}
		return d.apply(f, file)
	}

	d.dropStaleQueue(s)
	for len(d.st.Queue) > 0 {
		q := d.st.Queue[0]
		d.st.Queue = d.st.Queue[1:]
		d.st.save()
		if contains(d.st.Blocked, q.ID) {
			os.Remove(q.File)
			continue
		}
		file := filepath.Join(dataDir, "wallhaven-"+q.ID+q.ext())
		if err := os.Rename(q.File, file); err == nil {
			return d.apply(q, file)
		}
	}

	if s.wifiOnly && !onWifi() {
		return errors.New("Waiting for Wi-Fi (Wi-Fi only is on)")
	}
	w, err := pick(s, d.st)
	if err != nil {
		return err
	}
	e := w.entry()
	file := filepath.Join(dataDir, "wallhaven-"+e.ID+e.ext())
	if err := download(e, file); err != nil {
		return err
	}
	return d.apply(e, file)
}

func (d *daemon) apply(e entry, file string) error {
	var id int64
	if err := d.ambienced().Call("com.jolla.ambienced.setAmbience", 0, "file://"+file).Store(&id); err != nil {
		os.Remove(file)
		return fmt.Errorf("could not set the ambience: %v", err)
	}
	prev := *d.st
	d.st.AmbienceID = id
	d.st.File = file
	d.st.ID = e.ID
	d.st.Kept = false
	d.st.LastChange = time.Now().Unix()
	d.st.addEntry(e)
	d.st.save()
	d.publish()
	log.Printf("wallpaper %s applied (ambience %d)", e.ID, id)
	go func() { // for the history and the first page
		d.br.preview(e.ID)
		d.br.tags(e.ID)
	}()

	// drop the previous automatic ambience unless it was kept
	if !prev.Kept && prev.AmbienceID != 0 && prev.AmbienceID != id {
		if c := d.ambienced().Call("com.jolla.ambienced.remove", 0, ambienceType, prev.AmbienceID); c.Err != nil {
			log.Printf("remove previous ambience %d: %v", prev.AmbienceID, c.Err)
		}
		if prev.File != "" && prev.File != file && filepath.Dir(prev.File) == dataDir {
			os.Remove(prev.File)
		}
	}
	return nil
}

// ---------- pre-download ----------

func (d *daemon) dropStaleQueue(s settings) {
	if d.st.QueueSig == s.signature() {
		return
	}
	for _, q := range d.st.Queue {
		os.Remove(q.File)
	}
	d.st.Queue = nil
	d.st.QueueSig = s.signature()
	d.st.save()
	d.publish()
}

// prefetchOne downloads one more image into the ready queue when on Wi-Fi.
func (d *daemon) prefetchOne() {
	s := loadSettings()
	if s.source == "favorites" {
		return
	}
	d.dropStaleQueue(s)
	for len(d.st.Queue) > s.prefetch { // setting lowered
		last := d.st.Queue[len(d.st.Queue)-1]
		os.Remove(last.File)
		d.st.Queue = d.st.Queue[:len(d.st.Queue)-1]
		d.st.save()
		d.publish()
	}
	if len(d.st.Queue) >= s.prefetch || !onWifi() || time.Now().Before(d.prefetchNext) {
		return
	}
	w, err := pick(s, d.st)
	if err != nil {
		d.prefetchFailed(err)
		return
	}
	e := w.entry()
	e.File = filepath.Join(cacheDir, "wallhaven-"+e.ID+e.ext())
	if err := download(e, e.File); err != nil {
		d.prefetchFailed(err)
		return
	}
	d.prefetchFails = 0
	d.st.Queue = append(d.st.Queue, e)
	d.st.save()
	d.publish()
	log.Printf("pre-downloaded %s (%d ready)", e.ID, len(d.st.Queue))
}

// lookup finds a wallpaper by id, also one that was only browsed so far.
func (d *daemon) lookup(id string) *entry {
	if e := d.st.lookup(id); e != nil {
		return e
	}
	if e, ok := d.br.entry(id); ok {
		return &e
	}
	return nil
}

// fetch puts the full picture of e at dst: from the phone when it is there
// already, else from Wallhaven.
func (d *daemon) fetch(e entry, dst string) error {
	for _, f := range []string{e.File, d.br.opened(e.ID)} {
		if f != "" && copyFile(f, dst) == nil {
			return nil
		}
	}
	if loadSettings().wifiOnly && !onWifi() {
		return errors.New("Waiting for Wi-Fi (Wi-Fi only is on)")
	}
	return download(e, dst)
}

// ---------- favorites, blocking, gallery ----------

func (d *daemon) setFavorite(id string, on bool) (string, error) {
	if id == "" {
		id = d.st.ID
	}
	if !on {
		if i := find(d.st.Favorites, id); i >= 0 {
			os.Remove(d.st.Favorites[i].File)
			d.st.Favorites = remove(d.st.Favorites, id)
			d.st.save()
			d.publish()
		}
		return "Removed from favorites", nil
	}
	if d.st.isFav(id) {
		return "Already a favorite", nil
	}
	e := d.lookup(id)
	if e == nil {
		return "", errors.New("that wallpaper is no longer in the history")
	}
	f := *e
	f.File = filepath.Join(favDir, "wallhaven-"+f.ID+f.ext())
	var err error
	if id == d.st.ID && d.st.File != "" {
		err = copyFile(d.st.File, f.File)
	} else {
		err = d.fetch(*e, f.File)
	}
	if err != nil {
		return "", err
	}
	f.Time = time.Now().Format("2 Jan 15:04")
	d.st.Favorites = append([]entry{f}, d.st.Favorites...)
	d.st.save()
	d.publish()
	log.Printf("favorite added: %s", id)
	return "Added to favorites", nil
}

func (d *daemon) block(id string) (string, error) {
	if id == "" {
		id = d.st.ID
	}
	if id == "" {
		return "", errors.New("nothing to block")
	}
	if !validID.MatchString(id) {
		return "", errors.New("that is not a wallpaper")
	}
	if !contains(d.st.Blocked, id) {
		d.st.Blocked = append(d.st.Blocked, id)
	}
	if i := find(d.st.Favorites, id); i >= 0 {
		os.Remove(d.st.Favorites[i].File)
		d.st.Favorites = remove(d.st.Favorites, id)
	}
	if i := find(d.st.Queue, id); i >= 0 {
		os.Remove(d.st.Queue[i].File)
		d.st.Queue = remove(d.st.Queue, id)
	}
	d.st.Entries = remove(d.st.Entries, id)
	d.st.save()
	d.publish()
	log.Printf("blocked %s", id)
	if id == d.st.ID {
		if err := d.change(); err != nil {
			return "Blocked; " + err.Error(), nil
		}
	}
	return "Blocked, it will not be shown again", nil
}

func (d *daemon) unblock(id string) (string, error) {
	for i, b := range d.st.Blocked {
		if b == id {
			d.st.Blocked = append(d.st.Blocked[:i:i], d.st.Blocked[i+1:]...)
			d.st.save()
			d.publish()
			log.Printf("unblocked %s", id)
			return "Unblocked", nil
		}
	}
	return "", errors.New("that wallpaper is not blocked")
}

// blockedJSON lists the ids of the blocked wallpapers, newest first.
func (d *daemon) blockedJSON() (string, error) {
	out := []string{}
	for i := len(d.st.Blocked) - 1; i >= 0; i-- {
		out = append(out, d.st.Blocked[i])
	}
	b, err := json.Marshal(out)
	return string(b), err
}

func (d *daemon) unblockAll() (string, error) {
	n := len(d.st.Blocked)
	d.st.Blocked = nil
	d.st.save()
	d.publish()
	return fmt.Sprintf("Unblocked %d wallpapers", n), nil
}

func (d *daemon) keepCurrent() (string, error) {
	if d.st.AmbienceID == 0 || d.st.File == "" {
		return "", errors.New("no wallpaper to keep yet")
	}
	if d.st.Kept {
		return "Already kept", nil
	}
	_ = os.MkdirAll(keptDir, 0700)
	dst := filepath.Join(keptDir, filepath.Base(d.st.File))
	if err := copyFile(d.st.File, dst); err != nil {
		return "", err
	}
	var id int64
	if err := d.ambienced().Call("com.jolla.ambienced.setAmbience", 0, "file://"+dst).Store(&id); err != nil {
		return "", fmt.Errorf("could not create the ambience: %v", err)
	}
	d.ambienced().Call("com.jolla.ambienced.setFavorite", 0, "file://"+dst, true)
	d.ambienced().Call("com.jolla.ambienced.remove", 0, ambienceType, d.st.AmbienceID)
	os.Remove(d.st.File)
	d.st.AmbienceID = id
	d.st.File = dst
	d.st.Kept = true
	d.st.save()
	d.publish()
	log.Printf("wallpaper %s kept", d.st.ID)
	return "Kept in Settings > Ambience", nil
}

func (d *daemon) saveToGallery(id string) (string, error) {
	if id == "" {
		id = d.st.ID
	}
	if err := os.MkdirAll(picturesDir, 0755); err != nil {
		return "", err
	}
	if id == d.st.ID && d.st.File != "" {
		dst := filepath.Join(picturesDir, "wallhaven-"+id+filepath.Ext(d.st.File))
		if err := copyFile(d.st.File, dst); err != nil {
			return "", err
		}
		return "Saved to Pictures/Wallhaven", nil
	}
	e := d.lookup(id)
	if e == nil {
		return "", errors.New("that wallpaper is no longer in the history")
	}
	dst := filepath.Join(picturesDir, "wallhaven-"+id+e.ext())
	if err := d.fetch(*e, dst); err != nil {
		return "", err
	}
	return "Saved to Pictures/Wallhaven", nil
}

func (d *daemon) useEntry(id string) (string, error) {
	if id == d.st.ID {
		return "", nil
	}
	e := d.lookup(id)
	if e == nil {
		return "", errors.New("that wallpaper is no longer in the history")
	}
	d.status(true, "")
	file := filepath.Join(dataDir, "wallhaven-"+e.ID+e.ext())
	err := d.fetch(*e, file)
	if err == nil {
		err = d.apply(*e, file)
	}
	if err != nil {
		d.status(false, err.Error())
		return "", err
	}
	d.status(false, "")
	return "", nil
}

func (d *daemon) listJSON(list []entry) (string, error) {
	out := make([]entry, len(list))
	for i, e := range list {
		e.File = ""
		e.Fav = d.st.isFav(e.ID)
		out[i] = e
	}
	b, err := json.Marshal(out)
	return string(b), err
}

// ---------- D-Bus interface for the app ----------

type iface struct{ d *daemon }

// run executes fn on the main loop and waits for its message.
func (i iface) run(fn func() (string, error)) string {
	j := job{fn, make(chan string, 1)}
	i.d.jobs <- j
	return <-j.reply
}

// start queues fn on the main loop and returns at once (for slow work).
func (i iface) start(fn func() (string, error)) string {
	select {
	case i.d.jobs <- job{fn, make(chan string, 1)}:
		return ""
	default:
		return "Busy, try again in a moment"
	}
}

func (i iface) Next() (string, *dbus.Error) {
	return i.start(func() (string, error) { return "", i.d.change() }), nil
}

func (i iface) Keep() (string, *dbus.Error) {
	return i.run(i.d.keepCurrent), nil
}

func (i iface) History() (string, *dbus.Error) {
	return i.run(func() (string, error) { return i.d.listJSON(i.d.st.Entries) }), nil
}

func (i iface) Favorites() (string, *dbus.Error) {
	return i.run(func() (string, error) { return i.d.listJSON(i.d.st.Favorites) }), nil
}

func (i iface) Favorite(id string, on bool) (string, *dbus.Error) {
	return i.run(func() (string, error) { return i.d.setFavorite(id, on) }), nil
}

func (i iface) Block(id string) (string, *dbus.Error) {
	return i.start(func() (string, error) { return i.d.block(id) }), nil
}

func (i iface) Blocked() (string, *dbus.Error) {
	return i.run(i.d.blockedJSON), nil
}

func (i iface) Unblock(id string) (string, *dbus.Error) {
	return i.run(func() (string, error) { return i.d.unblock(id) }), nil
}

func (i iface) UnblockAll() (string, *dbus.Error) {
	return i.run(i.d.unblockAll), nil
}

func (i iface) Save(id string) (string, *dbus.Error) {
	return i.run(func() (string, error) { return i.d.saveToGallery(id) }), nil
}

func (i iface) Use(id string) (string, *dbus.Error) {
	return i.start(func() (string, error) { return i.d.useEntry(id) }), nil
}

// Browse, Preview, Tags and Open do not wait for the main loop: a download there
// would keep the page empty for as long as it takes.

func (i iface) Browse(page int32, seed string) (string, *dbus.Error) {
	if page == 1 {
		refreshConf() // pick up a setting changed a moment ago
	}
	b, _ := json.Marshal(i.d.br.page(int(page), seed))
	return string(b), nil
}

func (i iface) Preview(id string) (string, *dbus.Error) {
	return i.d.br.preview(id), nil
}

func (i iface) Tags(id string) (string, *dbus.Error) {
	return i.d.br.tags(id), nil
}

func (i iface) Open(id string) (string, *dbus.Error) {
	return i.d.br.open(id), nil
}

// ---------- main ----------

func main() {
	log.SetFlags(0)
	for _, dir := range []string{dataDir, cacheDir, favDir} {
		if err := os.MkdirAll(dir, 0700); err != nil {
			log.Fatal(err)
		}
	}
	refreshConf()
	go watchConf()
	conn, err := dbus.ConnectSessionBus()
	if err != nil {
		log.Fatalf("session bus: %v", err)
	}
	d := &daemon{conn: conn, st: loadState(), jobs: make(chan job, 4),
		br: newBrowser(previewDir, browseFile, cacheDir)}
	d.br.sync(d.st)
	if err := conn.Export(iface{d}, objPath, busName); err != nil {
		log.Fatal(err)
	}
	reply, err := conn.RequestName(busName, dbus.NameFlagDoNotQueue)
	if err != nil || reply != dbus.RequestNameReplyPrimaryOwner {
		log.Fatalf("could not own %s (already running?)", busName)
	}
	d.publish()
	d.status(false, "")
	log.Printf("sfwallhaven started")

	// A tick at the start of every minute of the clock, so a daily change at
	// HH:MM runs on that minute. Timers stop during suspend, so a change that
	// fell due meanwhile runs at the first tick after the phone wakes up.
	nextMinute := func() time.Duration {
		now := time.Now()
		return now.Truncate(time.Minute).Add(time.Minute + 200*time.Millisecond).Sub(now)
	}
	tick := time.NewTimer(nextMinute())
	defer tick.Stop()
	due := func() bool {
		s := loadSettings()
		if s.interval == 0 {
			return false
		}
		now := time.Now().Unix()
		if d.st.LastAttempt > d.st.LastChange && now-d.st.LastAttempt < int64(retryDelay.Seconds()) {
			return false // failed recently, wait before retrying
		}
		if s.interval == 1440 {
			// every day at the chosen time; if the phone was off or asleep
			// then, once as soon as it is awake again
			return d.st.LastChange < lastDailySlot(time.Now(), s.dailyAt).Unix()
		}
		return now-d.st.LastChange >= int64(s.interval)*60
	}
	if due() {
		d.change()
	}
	for {
		select {
		case j := <-d.jobs:
			msg, err := j.fn()
			if err != nil {
				msg = err.Error()
			}
			j.reply <- msg
		case <-tick.C:
			tick.Reset(nextMinute())
			if due() {
				d.change()
			} else {
				d.prefetchOne()
			}
			go d.br.prepare()
		}
	}
}

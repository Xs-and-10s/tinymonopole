/*
The Domain library: every Domain file, parsed.

Domains are embedded in the binary at compile time with #load_directory, so
the iOS app needs no bundle resources and a Domain can never be missing at
run time. Desktop dev builds also get DOMAINS_DIR (scripts/run_desktop.sh
sets it to the repo's domains/ folder): the library then reads from disk and
reloads whenever a file changes, so you can edit a Domain while the game runs.
*/
package game

import "core:c"
import "core:fmt"
import "core:log"
import "core:mem"
import "core:mem/virtual"
import "core:slice"
import "core:strings"
import sdl "vendor:sdl3"

import "../world"

DOMAINS_DIR  :: #config(DOMAINS_DIR, "")     // set by run_desktop.sh for hot reload
START_DOMAIN :: #config(START_DOMAIN, "1.1") // -define:START_DOMAIN=1.2 to jump in

EMBEDDED_DOMAINS := #load_directory("../../domains")

RELOAD_CHECK_SECONDS :: 0.4

// Only the DOMAINS_DIR (desktop dev) path uses these.
_ :: c
_ :: fmt
_ :: sdl
_ :: strings // the embedded path

Library :: struct {
	arena:    virtual.Arena, // everything parsed lives here; reset on reload
	domains:  [dynamic]world.Domain,
	stamp:    i64, // DOMAINS_DIR's files' modify times, combined
	next_check: f64,
}

library_load :: proc(lib: ^Library) -> bool {
	virtual.arena_destroy(&lib.arena)
	lib^ = {stamp = lib.stamp, next_check = lib.next_check}
	if err := virtual.arena_init_growing(&lib.arena); err != nil {
		log.errorf("domain arena: %v", err)
		return false
	}
	alloc := virtual.arena_allocator(&lib.arena)
	lib.domains = make([dynamic]world.Domain, alloc)

	ok := true
	add :: proc(lib: ^Library, name: string, data: []byte, alloc: mem.Allocator, ok: ^bool) {
		f, err := world.parse_domain(data, alloc)
		if err != "" {
			log.errorf("%s: %s", name, err)
			ok^ = false
			return
		}
		append(&lib.domains, f)
	}

	when DOMAINS_DIR != "" {
		count: c.int
		names := sdl.GlobDirectory(DOMAINS_DIR, "*.json5", {}, &count)
		if names == nil {
			log.errorf("can't list %s: %s", DOMAINS_DIR, sdl.GetError())
			return false
		}
		defer sdl.free(rawptr(names))
		for i in 0 ..< int(count) {
			name := string(cstring(names[i]))
			path := fmt.ctprintf("%s/%s", DOMAINS_DIR, name)
			size: uint
			data := sdl.LoadFile(path, &size)
			if data == nil {
				log.errorf("can't read %s: %s", path, sdl.GetError())
				ok = false
				continue
			}
			add(lib, name, ([^]byte)(data)[:size], alloc, &ok)
			sdl.free(data)
		}
	} else {
		for file in EMBEDDED_DOMAINS {
			if !strings.has_suffix(file.name, ".json5") do continue
			add(lib, file.name, file.data, alloc, &ok)
		}
	}
	// Stable order for the desktop N/P keys.
	slice.sort_by(lib.domains[:], proc(a, b: world.Domain) -> bool { return a.id < b.id })
	log.infof("loaded %d domains", len(lib.domains))
	return ok && len(lib.domains) > 0
}


domain_index :: proc(lib: ^Library, id: string) -> int {
	for f, i in lib.domains {
		if f.id == id do return i
	}
	return -1
}

// Desktop hot reload: true when DOMAINS_DIR changed since the last check.
library_changed :: proc(lib: ^Library, now: f64) -> bool {
	when DOMAINS_DIR == "" {
		return false
	} else {
		if now < lib.next_check do return false
		lib.next_check = now + RELOAD_CHECK_SECONDS
		count: c.int
		names := sdl.GlobDirectory(DOMAINS_DIR, "*.json5", {}, &count)
		if names == nil do return false
		defer sdl.free(rawptr(names))
		stamp := i64(count)
		for i in 0 ..< int(count) {
			info: sdl.PathInfo
			path := fmt.ctprintf("%s/%s", DOMAINS_DIR, cstring(names[i]))
			if sdl.GetPathInfo(path, &info) do stamp = stamp * 31 + i64(info.modify_time)
		}
		if lib.stamp == 0 {
			lib.stamp = stamp // first look: just remember
			return false
		}
		if stamp == lib.stamp do return false
		lib.stamp = stamp
		return true
	}
}

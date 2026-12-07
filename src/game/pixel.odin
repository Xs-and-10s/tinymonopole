/*
The pixelated look: the game's look since 2026-12-07 (Mark chose 4-point
blocks over the whole scene). Setting `pixel: 0` in playtest.json5 turns it
off, back to the smooth look, for comparison.

The SDL way to pixelate: draw into a small render-target texture, then stretch
that texture over the screen with nearest-neighbour sampling, so each texel
becomes a hard-edged square block. Nothing else in the renderer changes. A
render scale of 1/block makes the target accept the same full-resolution
coordinates the rest of draw.odin uses (SDL scales the clip rect too).

`pixel` is a block size in points, not pixels, so it looks the same on a
desktop window and on a 3x Retina phone. The block is a whole number of
pixels and the texture covers the screen exactly once stretched, so blocks
are all the same size and line up with the screen's pixels.

Scope "scene" puts everything but the HUD (life dots, dev label) through the
target. Scope "stars" puts only the starfield through it, drawn over the
floor; the target starts transparent and holds premultiplied colour, which is
what alpha blending into a cleared texture produces.
*/
package game

import "core:c"
import "core:log"
import "core:math"
import sdl "vendor:sdl3"

Pixel_Target :: struct {
	tex:   ^sdl.Texture,
	w, h:  c.int,
	block: f32, // output pixels per texel
}

// The block size in output pixels for this frame, or 0 when the look is off.
pixel_block :: proc(s: ^State, r: ^sdl.Renderer) -> f32 {
	if s.settings.pixel < 2 do return 0
	density: f32 = 1
	if win := sdl.GetRenderWindow(r); win != nil {
		ww, wh: c.int
		if sdl.GetWindowSize(win, &ww, &wh) && ww > 0 do density = s.screen.x / f32(ww)
	}
	return max(math.round(f32(s.settings.pixel) * density), 2)
}

// Redirects drawing into the low-res target, cleared to `clear`. Returns
// false, drawing to the screen as usual, if the look is off or SDL can't
// make the texture.
pixel_begin :: proc(s: ^State, r: ^sdl.Renderer, clear: Color, blend: sdl.BlendMode) -> bool {
	block := pixel_block(s, r)
	if block <= 0 do return false
	p := &s.pixel
	w := c.int(math.ceil(s.screen.x / block))
	h := c.int(math.ceil(s.screen.y / block))
	if p.tex == nil || p.w != w || p.h != h {
		if p.tex != nil do sdl.DestroyTexture(p.tex)
		p.tex = sdl.CreateTexture(r, .RGBA32, .TARGET, w, h)
		if p.tex == nil {
			log.errorf("pixel target %dx%d: %s", w, h, sdl.GetError())
			return false
		}
		sdl.SetTextureScaleMode(p.tex, .NEAREST)
		p.w, p.h = w, h
	}
	p.block = block
	sdl.SetTextureBlendMode(p.tex, blend)
	sdl.SetRenderTarget(r, p.tex)
	sdl.SetRenderScale(r, 1 / block, 1 / block)
	sdl.SetRenderDrawBlendMode(r, sdl.BLENDMODE_NONE)
	sdl.SetRenderDrawColorFloat(r, clear.r, clear.g, clear.b, clear.a)
	sdl.RenderClear(r)
	sdl.SetRenderDrawBlendMode(r, sdl.BLENDMODE_BLEND)
	return true
}

// Back to the screen, and stretch the target over it.
pixel_end :: proc(s: ^State, r: ^sdl.Renderer) {
	p := &s.pixel
	sdl.SetRenderScale(r, 1, 1)
	sdl.SetRenderTarget(r, nil)
	dst := sdl.FRect{0, 0, f32(p.w) * p.block, f32(p.h) * p.block}
	sdl.RenderTexture(r, p.tex, nil, &dst)
}

// Desktop dev keys (app.odin): X steps the block size, Z swaps the scope.
PIXEL_STEPS :: [?]int{0, 2, 3, 4, 6}

cycle_pixel :: proc(s: ^State) {
	steps := PIXEL_STEPS
	next := steps[0]
	for v, i in steps {
		if v >= s.settings.pixel {
			next = steps[(i + 1) % len(steps)]
			break
		}
	}
	s.settings.pixel = next
	log.infof("pixel %d (%v)", s.settings.pixel, s.settings.pixel_scope)
}

toggle_pixel_scope :: proc(s: ^State) {
	s.settings.pixel_scope = s.settings.pixel_scope == .scene ? .stars : .scene
	log.infof("pixel %d (%v)", s.settings.pixel, s.settings.pixel_scope)
}

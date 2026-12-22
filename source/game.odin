/*
This file is the starting point of your game.

Some important procedures are:
- game_init_window: Opens the window
- game_init: Sets up the game state
- game_update: Run once per frame
- game_shutdown: Shuts down game and frees memory
- game_shutdown_window: Closes window

The procs above are used regardless if you compile using the `build_release`
script or the `build_hot_reload` script. However, in the hot reload case, the
contents of this file is compiled as part of `build/hot_reload/game.dll` (or
.dylib/.so on mac/linux). In the hot reload cases some other procedures are
also used in order to facilitate the hot reload functionality:

- game_memory: Run just before a hot reload. That way game_hot_reload.exe has a
	pointer to the game's memory that it can hand to the new game DLL.
- game_hot_reloaded: Run after a hot reload so that the `g` global
	variable can be set to whatever pointer it was in the old DLL.

NOTE: When compiled as part of `build_release`, `build_debug` or `build_web`
then this whole package is just treated as a normal Odin package. No DLL is
created.
*/

package game

import imgui "../vendor/odin-imgui"
import imsdl3 "../vendor/odin-imgui/imgui_impl_sdl3"
import imsdlrenderer3 "../vendor/odin-imgui/imgui_impl_sdlrenderer3"
import "core:fmt"
import "core:log"
import "core:math"
import "core:net"
import "core:strings"
import sdl "vendor:sdl3"

_ :: log
_ :: fmt

gm: ^GameMemory

DisplayKind :: enum u8 {
	// this one needs to come first unless we manually show windows. I want controls window to over top this one.
	Projection,
	Controls,
}

Display :: struct {
	kind:          DisplayKind,
	window:        ^sdl.Window,
	renderer:      ^sdl.Renderer,
	imgui_context: ^imgui.Context,
	io:            ^imgui.IO,
}

GameMemory :: struct {
	should_run:            bool,
	entities:              Entity_Store,
	projection_source:     ProjectionSource,
	projection_handle:     Entity_Handle,
	music_primary:         Entity_Handle,
	sound_settings:        ^SoundSettings,
	lighting:              struct {
		socket:         Maybe(net.UDP_Socket),
		endpoint:       net.Endpoint,
		fx_osc_address: [LightingFxKind]string,
	},
	active_tab:            Tab,
	timer_ui:              struct {
		label_input:   [64]u8,
		seconds_input: f32,
		width:         f32,
	},
	scores_ui:             struct {
		// Last selected board, remembered while the projection is hidden.
		board: int,
	},
	game_mode:             struct {
		sounds_like_a_song_playlist: Entity_Handle,
	},
	controls_mode:         Controls_Mode,
	cues_running:          [dynamic]Cue_Running,
	show_mode:             struct {
		step:           int,
		fired:          bool,
		fired_at_ms:    u64,
		scroll_pending: bool,
	},
	scores:                ^ScoreState,
	tracks:                map[string]GeneratedTrack,
	tracks_data:           []byte,
	frame:                 struct {
		last_time: u64,
		dt:        f32,
	},
	displays:              [DisplayKind]Display,
	imgui_alloc_func:      imgui.MemAllocFunc,
	imgui_free_func:       imgui.MemFreeFunc,
	imgui_alloc_user_data: rawptr,
}

// Points must be in ascending at_seconds order, starting at 0.
Envelope_Point :: struct {
	at_seconds: f32,
	value:      f32,
}

ENVELOPE_KEYS_MAX :: 8

envelope_value_at :: proc(keys: []Envelope_Point, elapsed_seconds: f32) -> f32 {
	ensure(len(keys) > 0)
	previous := keys[0]
	if elapsed_seconds <= previous.at_seconds do return previous.value
	for i := 1; i < len(keys); i += 1 {
		point := keys[i]
		if elapsed_seconds <= point.at_seconds {
			span := point.at_seconds - previous.at_seconds
			fraction := f32(1)
			if span > 0 do fraction = math.clamp((elapsed_seconds - previous.at_seconds) / span, 0, 1)
			return previous.value + (point.value - previous.value) * fraction
		}
		previous = point
	}
	return previous.value
}

countdown_tick :: proc(remaining: ^f32, dt: f32) -> bool {
	ensure(remaining != nil)
	if remaining^ <= 0 do return true
	remaining^ = max(remaining^ - dt, 0)
	return remaining^ <= 0
}

update :: proc() {
	profiler_scope("update")
	current_time := sdl.GetTicks()
	gm.frame.dt = f32(current_time - gm.frame.last_time) / 1000 // Convert milliseconds to seconds
	gm.frame.last_time = current_time

	event: sdl.Event
	for sdl.PollEvent(&event) {
		#partial switch event.type {
		case .QUIT, .WINDOW_CLOSE_REQUESTED:
			gm.should_run = false
		}

		for kind in DisplayKind {
			display := &gm.displays[kind]
			if event.window.windowID != sdl.GetWindowID(display.window) do continue
			imgui.SetCurrentContext(display.imgui_context)
			imsdl3.ProcessEvent(&event)

			if kind != .Controls do continue
			#partial switch event.type {
			case .KEY_DOWN:
				switch gm.controls_mode {
				case .Show:
					if display.io.WantTextInput do break
					switch event.key.key {
					case sdl.K_PLUS, sdl.K_EQUALS:
						music_volume_adjust(+0.005)
					case sdl.K_MINUS:
						music_volume_adjust(-0.005)
					case sdl.K_SPACE, sdl.K_RIGHT:
						if !event.key.repeat do show_step_next()
					case sdl.K_LEFT:
						if !event.key.repeat do show_step_previous()
					}
				case .Full:
					if !event.key.repeat ||
					   event.key.key == sdl.K_PLUS ||
					   event.key.key == sdl.K_EQUALS ||
					   event.key.key == sdl.K_MINUS {
						if gm.active_tab == .Controls && !display.io.WantTextInput {
							hotkeys_handle_key(event.key.key)
						}
					}
				}
			}
		}
	}

	entities_frame_update(gm.frame.dt)
}

draw :: proc() {
	profiler_scope("draw")
	draw_display(.Projection, projection_draw)
	switch gm.controls_mode {
	case .Full:
		draw_display(.Controls, controls_draw)
	case .Show:
		draw_display(.Controls, show_draw)
	}
}

ProjectionSource :: enum u8 {
	Timer,
	Video,
	Score,
	Blank,
}

projection_source_resolve :: proc() -> ProjectionSource {
	if timers_any_running() do return .Timer
	if score_projection_shown() do return .Score
	if video_projection_shown() do return .Video
	return .Blank
}

@(private = "file")
draw_display :: proc(kind: DisplayKind, draw_ui: proc()) {
	profiler_scope("draw_display", kind == .Projection ? "projection" : "controls")
	display := &gm.displays[kind]
	imgui.SetCurrentContext(display.imgui_context)

	{
		profiler_scope("ui")
		imsdlrenderer3.NewFrame()
		imsdl3.NewFrame()
		imgui.NewFrame()

		draw_ui()
		imgui.Render()
	}

	{
		profiler_scope("scene")
		sdl.SetRenderDrawColor(display.renderer, 16, 16, 16, sdl.ALPHA_OPAQUE)
		sdl.RenderClear(display.renderer)
		if kind == .Projection {
			sdl.SetRenderScale(display.renderer, 1, 1)
			switch gm.projection_source {
			case .Score:
				score_projection_background_render(display.renderer)
			case .Video:
				video_projection_render(display.renderer)
			case .Timer, .Blank:
			}
		}
		sdl.SetRenderScale(
			display.renderer,
			display.io.DisplayFramebufferScale.x,
			display.io.DisplayFramebufferScale.y,
		)
	}

	{
		profiler_scope("present")
		imsdlrenderer3.RenderDrawData(imgui.GetDrawData(), display.renderer)
		sdl.RenderPresent(display.renderer)
	}
}

@(export)
game_update :: proc() {
	profiler_scope("frame")
	update()
	draw()
	profiler_flush()
	free_all(context.temp_allocator)
}

@(export)
game_init_window :: proc() {
	if gm == nil do gm = game_memory_make()
	profiler_start()

	ensure(sdl.SetAppMetadata("Showtime", "1.0", "showtime"), string(sdl.GetError()))

	ensure(sdl.Init({.VIDEO, .AUDIO}))
	main_scale := sdl.GetDisplayContentScale(sdl.GetPrimaryDisplay())

	renderer_name := "vulkan"
	when ODIN_OS == .Darwin {
		renderer_name = "metal"
	}

	window_width, window_height := i32(1280), i32(720)
	for kind in DisplayKind {
		display := &gm.displays[kind]
		display.kind = kind
		display.window = sdl.CreateWindow(
			display_titles[kind],
			window_width,
			window_height,
			display_flags(kind),
		)
		ensure(display.window != nil, string(sdl.GetError()))
		display.renderer = sdl.CreateRenderer(
			display.window,
			strings.clone_to_cstring(renderer_name, context.temp_allocator),
		)
		ensure(display.renderer != nil, string(sdl.GetError()))
		// Might need a way to limit this further to 60 fps consistently
		sdl.SetRenderVSync(display.renderer, 1)
		sdl.ShowWindow(display.window)
	}

	sdl.SetWindowPosition(
		gm.displays[.Controls].window,
		sdl.WINDOWPOS_CENTERED,
		sdl.WINDOWPOS_CENTERED,
	)

	imgui.CHECKVERSION()
	for kind in DisplayKind {
		display := &gm.displays[kind]
		display.imgui_context = imgui.CreateContext()
		display.io = imgui_context_init(
			display.imgui_context,
			display.window,
			display.renderer,
			main_scale,
		)
	}

	imgui.SetCurrentContext(gm.displays[.Controls].imgui_context)
}

@(private = "file")
display_titles := [DisplayKind]cstring {
	.Controls   = "Showtime Control",
	.Projection = "Showtime Projection",
}

@(private = "file")
display_flags :: proc(kind: DisplayKind) -> sdl.WindowFlags {
	switch kind {
	case .Controls:
		flags := sdl.WindowFlags{.RESIZABLE, .HIDDEN, .HIGH_PIXEL_DENSITY}
		when !ODIN_DEBUG {
			flags += {.MAXIMIZED}
		}
		return flags
	case .Projection:
		return {.RESIZABLE, .HIGH_PIXEL_DENSITY, .HIDDEN, .MAXIMIZED}
	}
	unreachable()
}

@(private = "file")
imgui_context_init :: proc(
	imgui_context: ^imgui.Context,
	window: ^sdl.Window,
	renderer: ^sdl.Renderer,
	main_scale: f32,
) -> ^imgui.IO {
	imgui.SetCurrentContext(imgui_context)

	imgui_io := imgui.GetIO()
	imgui_io.ConfigFlags += {.NavEnableKeyboard}
	imgui.FontAtlas_AddFontDefaultVector(imgui_io.Fonts)

	imgui_io.IniFilename = nil

	imgui.StyleColorsDark()
	style := imgui.GetStyle()
	imgui.Style_ScaleAllSizes(style, main_scale)
	style.FontScaleDpi = main_scale
	style.FontSizeBase = 14

	imsdl3.InitForSDLRenderer(window, renderer)
	imsdlrenderer3.Init(renderer)

	return imgui_io
}

game_memory_make :: proc() -> ^GameMemory {
	memory := new(GameMemory)
	memory^ = GameMemory {
		should_run = true,
		timer_ui = {seconds_input = DEFAULT_TIMER_SECONDS, width = TIMER_PANEL_WIDTH},
	}
	entity_store_init(&memory.entities)
	return memory
}

@(export)
game_init :: proc() {
	// Reuse the existing root instead of allocating a second one.
	if gm == nil do gm = game_memory_make()

	persisted := settings_app_load()
	gm.sound_settings = sound_settings_init(&persisted)
	controls_mode_set(persisted.controls_mode)

	video_init(persisted.video_pages)

	gm.scores = score_init()
	imgui.SetCurrentContext(gm.displays[.Projection].imgui_context)
	score_font_load()
	imgui.SetCurrentContext(gm.displays[.Controls].imgui_context)

	endpoint, endpoint_ok := net.parse_endpoint("127.0.0.1:42000")
	log.ensuref(endpoint_ok, "Error parsing endpoint", endpoint)
	socket, socket_err := net.make_unbound_udp_socket(.IP4)
	log.ensuref(socket_err == nil, "Error making udp socket: %v", socket_err)
	gm.lighting.socket = socket
	gm.lighting.endpoint = endpoint

	lighting_init()

	game_hot_reloaded(gm)
}

@(export)
game_should_run :: proc() -> bool {
	return gm.should_run
}

@(export)
game_shutdown :: proc() {
	sound_shutdown()

	video_shutdown()

	score_shutdown()

	if socket, ok := gm.lighting.socket.?; ok {
		net.close(socket)
		gm.lighting.socket = nil
	}

	profiler_stop()
}

@(export)
game_shutdown_window :: proc() {
	for kind in DisplayKind {
		display := &gm.displays[kind]
		imgui.SetCurrentContext(display.imgui_context)
		imsdlrenderer3.Shutdown()
		imsdl3.Shutdown()
		imgui.DestroyContext(display.imgui_context)
		sdl.DestroyRenderer(display.renderer)
		sdl.DestroyWindow(display.window)
	}
	sdl.Quit()
	gm = nil
}

@(export)
game_memory :: proc() -> rawptr {
	return gm
}

@(export)
game_memory_size :: proc() -> int {
	// Layouts reached through pointers or containers also require a restart
	// when they change.
	return(
		size_of(GameMemory) +
		size_of(Entity_Store) +
		size_of(Entity) +
		size_of(Entity_Lighting) +
		size_of(SoundSettings) +
		size_of(VideoPlayback) +
		size_of(VideoDecoder) \
	)
}

@(export)
game_hot_reloaded :: proc(mem: rawptr) {
	gm = (^GameMemory)(mem)

	if gm.imgui_alloc_func == nil {
		imgui.GetAllocatorFunctions(
			&gm.imgui_alloc_func,
			&gm.imgui_free_func,
			&gm.imgui_alloc_user_data,
		)
	} else {
		imgui.SetCurrentContext(gm.displays[.Controls].imgui_context)
		imgui.SetAllocatorFunctions(
			gm.imgui_alloc_func,
			gm.imgui_free_func,
			&gm.imgui_alloc_user_data,
		)
		for kind in DisplayKind {
			display := &gm.displays[kind]
			imgui.SetCurrentContext(display.imgui_context)
			display.io = imgui.GetIO()
		}

		imgui.SetCurrentContext(gm.displays[.Controls].imgui_context)
	}

	// No-op once loaded.
	tracks_data_load()
}

@(export)
game_force_reload :: proc() -> bool {
	return false
}

@(export)
game_force_restart :: proc() -> bool {
	return false
}

// In a web build, this is called when browser changes size. Window sizes
// are queried per frame where needed, so there is nothing to store here.
game_parent_window_size_changed :: proc(w, h: int) {
}

package game

import imgui "../vendor/odin-imgui"
import "core:fmt"
import "core:log"
import "core:strings"
import sdl "vendor:sdl3"
import mixer "vendor:sdl3/mixer"

_ :: imgui
_ :: log
_ :: fmt

UI_Type :: enum u8 {
	SoundAndLighting,
	Destructive,
	Sound,
	Lighting,
	Game,
	Innuendo,
}

Tab :: enum u8 {
	Controls,
	Music,
	All,
}

tab_labels := [Tab]cstring {
	.Controls = "Controls",
	.Music    = "Music editor",
	.All      = "All",
}

Button_Style :: struct {
	base, hovered, active: imgui.Vec4,
}

button_styles := [UI_Type]Button_Style {
	.SoundAndLighting = {{0, 0, 0, 0}, {0, 0, 0, 0}, {0, 0, 0, 0}}, // default: no push
	.Destructive      = {{0.40, 0.08, 0.08, 1}, {0.60, 0.15, 0.15, 1}, {0.75, 0.20, 0.20, 1}}, // red
	.Sound            = {{0.08, 0.30, 0.10, 1}, {0.15, 0.45, 0.15, 1}, {0.20, 0.55, 0.20, 1}}, // green
	.Lighting         = {{0.38, 0.32, 0.06, 1}, {0.55, 0.48, 0.08, 1}, {0.70, 0.60, 0.10, 1}}, // yellow
	.Game             = {{0.08, 0.16, 0.40, 1}, {0.15, 0.24, 0.60, 1}, {0.20, 0.30, 0.75, 1}}, // blue
	.Innuendo         = {{0.40, 0.16, 0.40, 1}, {0.60, 0.22, 0.60, 1}, {0.75, 0.30, 0.75, 1}}, // pink
}

lighting_look_labels := [LightingLook]cstring {
	.House             = "House",
	.Scene             = "Scene",
	.SceneWithFullFade = "Scene - fade",
	.CenterFocus       = "Center focus",
	.Challenge         = "Challenge",
	.FinalShowdown     = "Final Showdown",
}

lighting_fx_labels := [LightingFxKind]cstring {
	.Blackout     = "Blackout",
	.RainbowSting = "Rainbow sting",
	.Pulsing      = "Pulsing",
	.Rain         = "Rain",
	.Innuendo     = "Innuendo",
	.AveMaria     = "Ave Maria",
}

controls_button :: proc(label: cstring, kind: UI_Type, width: f32) -> bool {
	style := button_styles[kind]
	colored := kind != .SoundAndLighting
	height := imgui.GetFrameHeight() * 2
	if colored do imgui.PushStyleColorImVec4(.Button, style.base)
	if colored do imgui.PushStyleColorImVec4(.ButtonHovered, style.hovered)
	if colored do imgui.PushStyleColorImVec4(.ButtonActive, style.active)
	clicked := imgui.Button(label, {width, height})
	if colored do imgui.PopStyleColor(3)
	return clicked
}

controls_group_begin :: proc(
	label: cstring,
	position: imgui.Vec2,
	width: f32,
	height: f32 = 0,
	initial_height: f32 = 0,
	minimum_width: f32 = 0,
) {
	layout := imgui.GetCurrentWindow()
	focus_scope := imgui.GetCurrentFocusScope()
	parent_draw_list := imgui.GetWindowDrawList()
	clip_min := imgui.DrawList_GetClipRectMin(parent_draw_list)
	clip_max := imgui.DrawList_GetClipRectMax(parent_draw_list)
	imgui.PushID(label)
	flags: imgui.WindowFlags = {
		.NoMove,
		.NoCollapse,
		.NoSavedSettings,
		.NoDocking,
		.HorizontalScrollbar,
		.NoScrollWithMouse,
	}
	if !imgui.IsMouseHoveringRect(clip_min, clip_max) do flags += {.NoMouseInputs}
	imgui.SetNextWindowPos(position)
	storage := imgui.GetStateStorage()
	resize_id := imgui.GetID("ResizeHeight")
	content_height := imgui.Storage_GetFloat(storage, imgui.GetID("Height"))
	minimum_height := height > 0 ? f32(200) : max(content_height, imgui.GetFrameHeight())
	maximum_height := height > 0 ? height : f32(1e6)
	window_height := clamp(
		imgui.Storage_GetFloat(
			storage,
			resize_id,
			initial_height > 0 ? initial_height : height > 0 ? height : content_height,
		),
		minimum_height,
		maximum_height,
	)
	// Column widths stay aligned unless the caller owns a resizable column width;
	// content and the score reservation bound height resizing.
	imgui.SetNextWindowSizeConstraints(
		{minimum_width > 0 ? minimum_width : width, minimum_height},
		{minimum_width > 0 ? 1e6 : width, maximum_height},
	)
	imgui.SetNextWindowSize({width, window_height})
	imgui.Begin(label, nil, flags)
	imgui.PushItemWidth(imgui.GetFontSize() * 16)
	if resized_height := imgui.GetWindowHeight(); resized_height != window_height {
		imgui.Storage_SetFloat(storage, resize_id, resized_height)
	}
	// Independent panel windows share the layout's keyboard navigation scope.
	window := imgui.GetCurrentWindow()
	window.ChildFlags += {.NavFlattened}
	imgui.UpdateWindowParentAndRootLinks(window, window.Flags, layout)
	imgui.PushFocusScope(focus_scope)
	if imgui.IsWindowFocused() {
		imgui.SetNavFocusScope(focus_scope)
		if imgui.GetFocusID() == 0 do imgui.NavInitWindow(window, true)
	}
	// Window decorations and widgets share the layout's visible bounds.
	draw_list := imgui.GetWindowDrawList()
	for &command in ([^]imgui.DrawCmd)(draw_list.CmdBuffer.Data)[:draw_list.CmdBuffer.Size] {
		command.ClipRect = {
			max(command.ClipRect.x, clip_min.x),
			max(command.ClipRect.y, clip_min.y),
			min(command.ClipRect.z, clip_max.x),
			min(command.ClipRect.w, clip_max.y),
		}
	}
	imgui.PushClipRect(clip_min, clip_max, true)
}

controls_group_end :: proc() {
	position := imgui.GetWindowPos()
	size := imgui.GetWindowSize()
	content_height :=
		imgui.GetCursorPos().y -
		imgui.GetStyle().ItemSpacing.y +
		imgui.GetStyle().WindowPadding.y +
		imgui.GetCurrentWindow().ScrollbarSizes.y
	has_content := imgui.GetCursorPos().y > imgui.GetCursorStartPos().y
	focus_id :=
		imgui.IsWindowFocused({.ChildWindows}) && imgui.GetIO().NavVisible ? imgui.GetFocusID() : 0
	imgui.PopClipRect()
	imgui.PopItemWidth()
	imgui.PopFocusScope()
	imgui.End()
	if has_content {
		imgui.Storage_SetFloat(imgui.GetStateStorage(), imgui.GetID("Height"), content_height)
	}
	// Reserve the settled height so reflow does not move a resize grip during a drag.
	if !imgui.IsMouseDown(.Left) {
		imgui.Storage_SetFloat(imgui.GetStateStorage(), imgui.GetID("LayoutHeight"), size.y)
	}
	imgui.PopID()
	if focus_id != 0 {
		storage := imgui.GetStateStorage()
		key := imgui.GetID("FocusID")
		if imgui.Storage_GetInt(storage, key) != i32(focus_id) {
			imgui.Storage_SetInt(storage, key, i32(focus_id))
			imgui.ScrollToRect(
				imgui.GetCurrentWindow(),
				{position, position + size},
				{.KeepVisibleEdgeY},
			)
		}
	}
	imgui.SetCursorScreenPos(position)
	imgui.Dummy(size)
}

controls_layout_begin :: proc(
	label: cstring,
	size: imgui.Vec2 = {0, 0},
	child_flags: imgui.ChildFlags = {},
) {
	imgui.BeginChild(label, size, child_flags, {.NoScrollWithMouse, .HorizontalScrollbar})
}

controls_layout_end :: proc(scroll_with_mouse: bool = true) {
	imgui.Storage_SetInt(imgui.GetStateStorage(), imgui.GetID("FocusID"), i32(imgui.GetFocusID()))
	if scroll_with_mouse &&
	   imgui.GetIO().MouseWheel != 0 &&
	   imgui.IsMouseHoveringRect(
		   imgui.GetWindowPos(),
		   imgui.GetWindowPos() + imgui.GetWindowSize(),
	   ) &&
	   !imgui.IsPopupOpen(nil, imgui.PopupFlags_AnyPopup) {
		imgui.SetScrollY(
			imgui.GetScrollY() -
			imgui.GetIO().MouseWheel * imgui.GetTextLineHeightWithSpacing() * 5,
		)
	}
	imgui.EndChild()
}

controls_list_begin :: proc(label: cstring, height: f32) -> bool {
	ensure(height > 0)
	return imgui.BeginChild(
		label,
		{0, height},
		{.FrameStyle, .NavFlattened},
		{.HorizontalScrollbar},
	)
}

music_browser_playlist_selected :: proc() -> Entity_Handle {
	ensure(
		gm.sound_settings.music_browser_playlist_index >= 0 &&
		gm.sound_settings.music_browser_playlist_index < i32(len(gm.entities.playlist)),
	)
	return gm.entities.playlist[gm.sound_settings.music_browser_playlist_index]
}

music_browser_track_selected :: proc() -> Entity_Handle {
	playlist := entity_must_get(music_browser_playlist_selected())
	ensure(
		gm.sound_settings.music_browser_track_index >= 0 &&
		gm.sound_settings.music_browser_track_index < i32(len(playlist.playlist_tracks)),
	)
	return playlist.playlist_tracks[gm.sound_settings.music_browser_track_index]
}

show_pre_show :: proc() {
	cue := Entity_Cue {
		caps              = {.Has_Music, .Has_Lighting},
		triggers          = {.Music, .Lighting},
		playlist          = entity_playlist_handle_for_name(.Kids_on_Bikes_80s_Explore),
		music_volume      = 0.3,
		fade_in_s         = gm.sound_settings.fade_in_time,
		fade_out_s        = gm.sound_settings.fade_out_time,
		look              = .House,
		lighting_fx_reset = true,
	}
	cue_dispatch(&cue)
}

show_arena_pre_show :: proc() {
	cue := Entity_Cue {
		caps              = {.Has_Music, .Has_Lighting},
		triggers          = {.Music, .Lighting},
		playlist          = entity_playlist_handle_for_name(.Arena_Pre_show),
		music_volume      = 0.2,
		fade_in_s         = gm.sound_settings.fade_in_time,
		fade_out_s        = gm.sound_settings.fade_out_time,
		look              = .House,
		lighting_fx_reset = true,
	}
	cue_dispatch(&cue)
}

show_start :: proc() {
	cue := Entity_Cue {
		caps         = {.Has_Music},
		triggers     = {.Music},
		playlist     = entity_playlist_handle_for_name(.Show_Starters),
		music_volume = 0.7,
		fade_in_s    = 0.5,
		fade_out_s   = gm.sound_settings.fade_out_time,
	}
	cue_dispatch(&cue)
}

show_post_show :: proc() {
	cue := Entity_Cue {
		caps              = {.Has_Music, .Has_Lighting},
		triggers          = {.Music, .Lighting},
		playlist          = entity_playlist_handle_for_name(.Kids_on_Bikes_80s_Explore),
		music_volume      = 0.7,
		fade_in_s         = gm.sound_settings.fade_in_time,
		fade_out_s        = gm.sound_settings.fade_out_time,
		look              = .House,
		lighting_fx_reset = true,
	}
	cue_dispatch(&cue)
}

show_to_house :: proc() {
	cue := Entity_Cue {
		caps              = {.Has_Lighting},
		triggers          = {.Lighting},
		look              = .House,
		lighting_fx_reset = true,
	}
	if gm.sound_settings.use_house_music {
		cue.caps += {.Has_Music}
		cue.triggers += {.Music}
		cue.playlist = entity_playlist_handle_for_name(.Kids_on_Bikes_80s_Explore)
		cue.music_volume = 0.05
		cue.fade_in_s = gm.sound_settings.fade_in_time
		cue.fade_out_s = gm.sound_settings.fade_out_time
		cue_dispatch(&cue)
	} else {
		music_playbacks_fade_all(gm.sound_settings.fade_out_time)
		cue_dispatch(&cue)
	}
}

show_scene_ramp :: proc() {
	primary, primary_ok := music_primary_playback()
	if primary_ok && primary.mixer_track != nil && mixer.TrackPlaying(primary.mixer_track) {
		primary_volume := music_playback_volume_at(
			primary,
			mixer.GetTrackPlaybackPosition(primary.mixer_track),
		)
		gm.sound_settings.music_volume = 1
		for &playback in gm.sound_settings.music_playbacks {
			if playback.mixer_track == nil do continue
			if &playback == primary {
				music_playback_volume_set(
					&playback,
					{{0, primary_volume}, {0.5, 1}, {3.5, 1}, {4.5, 0}},
				)
			} else {
				music_playback_stop(&playback)
			}
		}
	}

	lighting_fx_deactivate_all()
	lighting_look_activate(.SceneWithFullFade)
}

show_scene_fade :: proc() {
	cue := Entity_Cue {
		caps              = {.Has_Music, .Has_Lighting, .Has_Video},
		triggers          = {.Lighting, .Fade_Out},
		fade_out_s        = 2,
		look              = .SceneWithFullFade,
		lighting_fx_reset = true,
	}
	cue_dispatch(&cue)
}

show_drop_needle :: proc() {
	playlist := playlist_find_by_name(.Needle_Droppers)
	ensure(playlist != ENTITY_HANDLE_NIL, "Couldn't find playlist for Needle_Droppers")

	track := playlist_pick_random_track(playlist)
	ensure(track != ENTITY_HANDLE_NIL, "Couldn't pick track for Needle_Droppers")

	for &playback in gm.sound_settings.music_playbacks {
		music_playback_stop(&playback)
	}
	new_playback := music_playback_start_playlist_track(playlist, track, 1, 0)
	ensure(new_playback != nil)

	lighting_fx_run(.Blackout, {{0, 1}, {5, 1}, {7, 0}})
}

show_ave_maria :: proc() {
	if playlist_is_current(.Ave_Maria) {
		for &playback in gm.sound_settings.music_playbacks {
			music_playback_stop(&playback)
		}
	} else {
		cue := Entity_Cue {
			caps         = {.Has_Music},
			triggers     = {.Music},
			playlist     = entity_playlist_handle_for_name(.Ave_Maria),
			music_volume = 0.8,
			fade_in_s    = gm.sound_settings.fade_in_time,
			fade_out_s   = 0.3,
		}
		cue_dispatch(&cue)
	}

	fx := lighting_state(lighting_entity_ensure()).fx[.Blackout]
	if fx.weight_current > 0 {
		// Blackout is dark: fade it down.
		lighting_fx_run(.Blackout, {{0, fx.weight_current}, {2, 0}})
		lighting_look_activate(.Scene)
	} else {
		// Full blackout right away, hold while the intro plays,
		// then come partway back up over 4s.
		lighting_fx_run(.Blackout, {{0, fx.weight_current}, {1, 1}, {17, 1}, {21, 0.7}})
		lighting_look_activate(.Scene)
	}
}

music_fade_out :: proc() {
	music_playbacks_fade_all(gm.sound_settings.fade_out_time)
}

game_innuendo :: proc() {
	if playlist_is_current(.Sex_With_Me) {
		music_playbacks_fade_all(2)
	} else {
		cue := Entity_Cue {
			caps         = {.Has_Music},
			triggers     = {.Music},
			playlist     = entity_playlist_handle_for_name(.Sex_With_Me),
			music_volume = 0.6,
			fade_in_s    = gm.sound_settings.fade_in_time,
			fade_out_s   = gm.sound_settings.fade_out_time,
		}
		cue_dispatch(&cue)
	}

	// Toggle: head for the opposite of wherever the last envelope
	// was going, starting from the current weight.
	fx := lighting_state(lighting_entity_ensure()).fx[.Innuendo]
	target_prev := fx.key_count > 0 ? fx.keys[fx.key_count - 1].value : 0
	lighting_fx_run(.Innuendo, {{0, fx.weight_current}, {2, 1 - target_prev}})
}

game_oscar_moment :: proc() {
	playlist := playlist_find_by_name(.Mood_Heroic_EPIC)
	ensure(playlist != ENTITY_HANDLE_NIL, "Couldn't find playlist for Oscar_Moment")

	primary, primary_ok := music_primary_playback()
	primary_entity, primary_entity_ok := entity_get(gm.music_primary)
	oscar_moment_playing :=
		primary_ok &&
		primary.mixer_track != nil &&
		primary_entity_ok &&
		primary_entity.music.playlist == playlist &&
		!primary.stopping

	music_playbacks_fade_all(gm.sound_settings.fade_out_time)

	if oscar_moment_playing {
		lighting_look_activate(.Scene)
	} else {
		track := playlist_pick_random_track(playlist)
		ensure(track != ENTITY_HANDLE_NIL, "Couldn't pick track for Oscar_Moment")

		new_playback := music_playback_start_playlist_track(
			playlist,
			track,
			0.3,
			gm.sound_settings.fade_in_time,
		)
		ensure(new_playback != nil, "Couldn't start Oscar_Moment playback")
		music_playback_volume_set(
			new_playback,
			{
				{0, 0},
				{gm.sound_settings.fade_in_time, 0.3},
				{gm.sound_settings.fade_in_time + 20, 0.5},
			},
		)

		lighting_look_activate(.CenterFocus)
	}
}

game_sounds_like_a_song :: proc() {
	primary, primary_ok := music_primary_playback()
	primary_entity, primary_entity_ok := entity_get(gm.music_primary)
	playlist_playing :=
		gm.game_mode.sounds_like_a_song_playlist != ENTITY_HANDLE_NIL &&
		primary_ok &&
		primary.mixer_track != nil &&
		primary_entity_ok &&
		primary_entity.music.playlist == gm.game_mode.sounds_like_a_song_playlist &&
		!primary.stopping

	if playlist_playing {
		music_playbacks_fade_all(gm.sound_settings.fade_out_time)
		gm.game_mode.sounds_like_a_song_playlist = ENTITY_HANDLE_NIL
	} else {
		playlist := playlist_find_by_name(.Sounds_Like_a_Song)
		ensure(playlist != ENTITY_HANDLE_NIL, "Couldn't find playlist for Sounds_Like_a_Song")

		music_playbacks_fade_all(gm.sound_settings.fade_out_time)

		track := playlist_pick_random_track(playlist)
		ensure(track != ENTITY_HANDLE_NIL, "Couldn't pick track for Sounds_Like_a_Song")

		new_playback := music_playback_start_playlist_track(
			playlist,
			track,
			0.6,
			gm.sound_settings.fade_in_time,
		)
		ensure(new_playback != nil, "Couldn't start Sounds_Like_a_Song playback")
		music_playback_volume_set(new_playback, {{0, 0}, {gm.sound_settings.fade_in_time, 0.5}})
		gm.game_mode.sounds_like_a_song_playlist = playlist
	}
}

game_challenge :: proc() {
	sound_play(.Double_Orchestral_Hits_C, 1.0, 1.0)
	lighting_look_activate(.Challenge)
}

game_final_showdown :: proc() {
	cue := Entity_Cue {
		caps         = {.Has_Sound, .Has_Lighting},
		triggers     = {.Sound, .Lighting},
		sound        = ._810166_Long_Brass_Stab,
		sound_volume = 1,
		look         = .FinalShowdown,
	}
	cue_dispatch(&cue)
}

game_irish_drinking_song :: proc() {
	playlist := playlist_find_by_name(.Irish_Drinking_Song)
	ensure(playlist != ENTITY_HANDLE_NIL, "Couldn't find playlist for Irish_Drinking_Song")
	track := playlist_pick_random_track(playlist)
	ensure(track != ENTITY_HANDLE_NIL, "Couldn't pick track for Irish_Drinking_Song")

	for &playback in gm.sound_settings.music_playbacks do music_playback_stop(&playback)
	playback := music_playback_start_playlist_track(playlist, track, 0.6, 0)
	playback.playlist_successor_started = true


	cue := Entity_Cue {
		caps              = {.Has_Lighting},
		triggers          = {.Lighting},
		look              = .Scene,
		lighting_fx_reset = true,
	}
	cue_dispatch(&cue)
}

lighting_house :: proc() {
	cue := Entity_Cue {
		caps              = {.Has_Lighting},
		triggers          = {.Lighting},
		look              = .House,
		lighting_fx_reset = true,
	}
	cue_dispatch(&cue)
}

lighting_scene :: proc() {
	cue := Entity_Cue {
		caps              = {.Has_Lighting},
		triggers          = {.Lighting},
		look              = .Scene,
		lighting_fx_reset = true,
	}
	cue_dispatch(&cue)
}

lighting_scene_fade :: proc() {
	cue := Entity_Cue {
		caps              = {.Has_Lighting, .Has_Video},
		triggers          = {.Lighting, .Fade_Out},
		fade_out_s        = 2,
		look              = .SceneWithFullFade,
		lighting_fx_reset = true,
	}
	cue_dispatch(&cue)
}

lighting_fade_to_black :: proc() {
	lighting_fx_deactivate_all()
	lighting_fx_run(
		.Blackout,
		{{0, lighting_state(lighting_entity_ensure()).fx[.Blackout].weight_current}, {2, 1}},
	)
	fade := Entity_Cue {
		caps       = {.Has_Video},
		triggers   = {.Fade_Out},
		fade_out_s = 2,
	}
	cue_dispatch(&fade)
}

lighting_cut_to_black :: proc() {
	lighting_fx_deactivate_all()
	lighting_fx_run(.Blackout, {{0, 1}})
	video_page_clear()
}

lighting_center_focus :: proc() {
	cue := Entity_Cue {
		caps              = {.Has_Lighting},
		triggers          = {.Lighting},
		look              = .CenterFocus,
		lighting_fx_reset = true,
	}
	cue_dispatch(&cue)
}

lighting_innuendo_toggle :: proc() {
	// Toggle: head for the opposite of wherever the last envelope
	// was going, starting from the current weight.
	fx := lighting_state(lighting_entity_ensure()).fx[.Innuendo]
	target_prev := fx.key_count > 0 ? fx.keys[fx.key_count - 1].value : 0
	lighting_fx_run(.Innuendo, {{0, fx.weight_current}, {2, 1 - target_prev}})
	lighting_look_activate(.Scene)
}

lighting_rainbow_sting_toggle :: proc() {
	// Toggle: head for the opposite of wherever the last envelope
	// was going, starting from the current weight.
	fx := lighting_state(lighting_entity_ensure()).fx[.RainbowSting]
	target_prev := fx.key_count > 0 ? fx.keys[fx.key_count - 1].value : 0
	lighting_fx_run(.RainbowSting, {{0, fx.weight_current}, {2, 1 - target_prev}})
}

lighting_pulsing_toggle :: proc() {
	// Toggle: head for the opposite of wherever the last envelope
	// was going, starting from the current weight.
	fx := lighting_state(lighting_entity_ensure()).fx[.Pulsing]
	target_prev := fx.key_count > 0 ? fx.keys[fx.key_count - 1].value : 0
	lighting_fx_run(.Pulsing, {{0, fx.weight_current}, {2, 1 - target_prev}})
}

sound_play_break_glass :: proc() {
	cue := Entity_Cue {
		caps         = {.Has_Sound},
		triggers     = {.Sound},
		sound        = .Glass_Breaking_Sound_Effect_HD_Glass_Shattering_Sound_Effect_TcnufvBffcY,
		sound_volume = 0.9,
	}
	cue_dispatch(&cue)
}

sound_play_gunshot :: proc() {
	cue := Entity_Cue {
		caps         = {.Has_Sound},
		triggers     = {.Sound},
		sound        = .Single_Gunshot_54_40780,
		sound_volume = 0.7,
	}
	cue_dispatch(&cue)
}

sound_play_scream_lady :: proc() {
	cue := Entity_Cue {
		caps         = {.Has_Sound},
		triggers     = {.Sound},
		sound        = .Woman_Screaming_Sfx_Screaming_Sound_Effect_320169,
		sound_volume = 0.7,
	}
	cue_dispatch(&cue)
}

sound_play_fireworks :: proc() {
	cue := Entity_Cue {
		caps         = {.Has_Sound},
		triggers     = {.Sound},
		sound        = .Fireworks_13_419033,
		sound_volume = 0.4,
	}
	cue_dispatch(&cue)
}

sound_play_train_horn :: proc() {
	cue := Entity_Cue {
		caps         = {.Has_Sound},
		triggers     = {.Sound},
		sound        = .Train_Horn_337875,
		sound_volume = 0.9,
	}
	cue_dispatch(&cue)
}

sound_play_tick_tick_ding :: proc() {
	cue := Entity_Cue {
		caps         = {.Has_Sound},
		triggers     = {.Sound},
		sound        = .Ticktickding,
		sound_volume = 1.0,
	}
	cue_dispatch(&cue)
}

sound_play_ding :: proc() {
	cue := Entity_Cue {
		caps         = {.Has_Sound},
		triggers     = {.Sound},
		sound        = .Ding_126626,
		sound_volume = 1.1,
	}
	cue_dispatch(&cue)
}

sound_play_lightning :: proc() {
	cue := Entity_Cue {
		caps         = {.Has_Sound},
		triggers     = {.Sound},
		sound        = .Lightning_237994,
		sound_volume = 0.8,
	}
	cue_dispatch(&cue)
}

sound_play_rain :: proc() {
	cue := Entity_Cue {
		caps         = {.Has_Sound},
		triggers     = {.Sound},
		sound        = .Calming_Rain_257596,
		sound_volume = 0.3,
	}
	cue_dispatch(&cue)
}

sound_play_meow :: proc() {
	cue := Entity_Cue {
		caps         = {.Has_Sound},
		triggers     = {.Sound},
		sound        = .Cat_Meow,
		sound_volume = 0.7,
	}
	cue_dispatch(&cue)
}

sound_play_yeeeaaahhh :: proc() {
	cue := Entity_Cue {
		caps         = {.Has_Sound},
		triggers     = {.Sound},
		sound        = .Yeeeeaaaaaaaahh,
		sound_volume = 1,
	}
	cue_dispatch(&cue)
}

sound_play_buzzer :: proc() {
	cue := Entity_Cue {
		caps         = {.Has_Sound},
		triggers     = {.Sound},
		sound        = ._244932_Kwahmah_02_Short_Buzzer,
		sound_volume = 0.4,
	}
	cue_dispatch(&cue)
}

sound_play_whistle :: proc() {
	cue := Entity_Cue {
		caps         = {.Has_Sound},
		triggers     = {.Sound},
		sound        = ._495367_Kirkpatricklive_Coach_Whistle_35_Long,
		sound_volume = 0.5,
	}
	cue_dispatch(&cue)
}

sound_play_rimshot :: proc() {
	cue := Entity_Cue {
		caps         = {.Has_Sound},
		triggers     = {.Sound},
		sound        = ._276687_Comedy_Rimshot,
		sound_volume = 1.2,
	}
	cue_dispatch(&cue)
}

sound_play_orchestral_hits :: proc() {
	cue := Entity_Cue {
		caps         = {.Has_Sound},
		triggers     = {.Sound},
		sound        = .Double_Orchestral_Hits_C,
		sound_volume = 1.0,
	}
	cue_dispatch(&cue)
}

sound_play_game_show_sting :: proc() {
	cue := Entity_Cue {
		caps         = {.Has_Sound},
		triggers     = {.Sound},
		sound        = ._502152_Game_Show_Brass_Intro_Sting,
		sound_volume = 0.4,
	}
	cue_dispatch(&cue)
}

sound_play_dun_dun_dun :: proc() {
	cue := Entity_Cue {
		caps         = {.Has_Sound},
		triggers     = {.Sound},
		sound        = .Dun_Dun_Dun,
		sound_volume = 1.0,
	}
	cue_dispatch(&cue)
}

sound_play_brass_stab :: proc() {
	cue := Entity_Cue {
		caps         = {.Has_Sound},
		triggers     = {.Sound},
		sound        = ._810166_Long_Brass_Stab,
		sound_volume = 1.0,
	}
	cue_dispatch(&cue)
}

hotkeys_handle_key :: proc(key: sdl.Keycode) {
	switch key {
	case sdl.K_PLUS, sdl.K_EQUALS:
		music_volume_adjust(+0.005)
	case sdl.K_MINUS:
		music_volume_adjust(-0.005)
	case sdl.K_Q:
		show_to_house()
	case sdl.K_W:
		show_scene_ramp()
	case sdl.K_F:
		show_scene_fade()
	case sdl.K_P:
		show_drop_needle()
	case sdl.K_PERIOD:
		music_fade_out()
	case sdl.K_B:
		lighting_house()
	case sdl.K_J:
		lighting_scene()
	case sdl.K_L:
		lighting_scene_fade()
	case sdl.K_U:
		lighting_fade_to_black()
	case sdl.K_Y:
		lighting_cut_to_black()
	case sdl.K_SEMICOLON:
		lighting_center_focus()
	case sdl.K_A:
		lighting_innuendo_toggle()
	case sdl.K_R:
		lighting_rainbow_sting_toggle()
	case sdl.K_S:
		lighting_pulsing_toggle()
	case sdl.K_1:
		sound_play_break_glass()
	case sdl.K_2:
		sound_play_gunshot()
	case sdl.K_3:
		sound_play_scream_lady()
	case sdl.K_4:
		sound_play_fireworks()
	case sdl.K_5:
		sound_play_train_horn()
	case sdl.K_6:
		sound_play_tick_tick_ding()
	case sdl.K_7:
		sound_play_ding()
	case sdl.K_8:
		sound_play_lightning()
	case sdl.K_9:
		sound_play_rain()
	case sdl.K_0:
		sound_play_meow()
	case sdl.K_Z:
		sound_play_yeeeaaahhh()
	case sdl.K_X:
		sound_play_buzzer()
	case sdl.K_C:
		sound_play_whistle()
	case sdl.K_D:
		sound_play_rimshot()
	case sdl.K_V:
		sound_play_game_show_sting()
	case sdl.K_K:
		sound_play_dun_dun_dun()
	case sdl.K_H:
		sound_play_orchestral_hits()
	case sdl.K_COMMA:
		sound_play_brass_stab()
	}
}

controls_draw :: proc() {
	profiler_scope(#procedure)
	// imgui.ShowDemoWindow()

	vp := imgui.GetMainViewport()
	imgui.SetNextWindowPos(vp.WorkPos)
	imgui.SetNextWindowSize(vp.WorkSize)

	imgui.PushStyleVarImVec2(.WindowPadding, {0, 0})
	imgui.PushStyleVar(.WindowRounding, 0)
	imgui.PushStyleVar(.WindowBorderSize, 0)

	imgui.Begin(
		"Root",
		nil,
		{
			.NoTitleBar,
			.NoResize,
			.NoMove,
			.NoCollapse,
			.NoBackground,
			.NoSavedSettings,
			.NoBringToFrontOnFocus,
			.NoNavFocus,
		},
	)
	imgui.PopStyleVar(3)

	if imgui.BeginTabBar("TopTabs") {
		music_tab_selected := false
		if imgui.BeginTabItem(tab_labels[.Controls]) {
			gm.active_tab = .Controls
			xs := strings.clone_to_cstring(
				strings.repeat("X", 19, context.temp_allocator),
				context.temp_allocator,
			)
			button_width := imgui.CalcTextSize(xs).x + imgui.GetStyle().FramePadding.x * 2

			spacing := imgui.GetStyle().ItemSpacing
			available := imgui.GetContentRegionAvail()
			gm.timer_ui.width = clamp(
				gm.timer_ui.width,
				TIMER_PANEL_MIN_WIDTH,
				max(TIMER_PANEL_MIN_WIDTH, available.x - 100 - spacing.x),
			)
			layout_width := max(available.x - gm.timer_ui.width - spacing.x, 100)
			controls_layout_begin("ControlsLayout", {layout_width, 0})

			list_row_height := imgui.GetTextLineHeightWithSpacing()
			imgui.PushID("Score slide")
			score_height := imgui.Storage_GetFloat(
				imgui.GetStateStorage(),
				imgui.GetID("Height"),
				imgui.GetFrameHeightWithSpacing() * 4 +
				list_row_height * f32(len(gm.entities.score)) +
				imgui.GetStyle().WindowPadding.y * 2 +
				imgui.GetFrameHeight(),
			)
			score_height = max(
				score_height,
				imgui.Storage_GetFloat(imgui.GetStateStorage(), imgui.GetID("LayoutHeight")),
			)
			imgui.PopID()

			{
				if imgui.Checkbox("Use house music", &gm.sound_settings.use_house_music) {
					if !gm.sound_settings.use_house_music && playlist_is_house() {
						music_playbacks_fade_all(gm.sound_settings.fade_out_time)
					}
					settings_save()
				}
				imgui.SameLine(spacing = 16)

				music_volume_slider_draw("Volume", 460)
			}

			// The volume row and Score slide stay pinned; only the panels between them scroll.
			scroll_height := max(
				imgui.GetFrameHeight() * 2,
				imgui.GetContentRegionAvail().y - score_height - spacing.y,
			)
			controls_layout_begin("ControlsScroll", {0, scroll_height}, {.NavFlattened})
			left_width := imgui.GetContentRegionAvail().x

			{
				controls_group_begin("Show", imgui.GetCursorScreenPos(), left_width)

				if controls_button("Pre-show", .SoundAndLighting, button_width) {
					show_pre_show()
				}
				imgui.SameLine()

				if controls_button("Arena pre-show", .SoundAndLighting, button_width) {
					show_arena_pre_show()
				}
				imgui.SameLine()

				if controls_button("Show start", .Sound, button_width) {
					show_start()
				}
				imgui.SameLine()

				if controls_button("Post-show", .SoundAndLighting, button_width) {
					show_post_show()
				}
				imgui.SameLine()

				if controls_button("Ave Maria", .SoundAndLighting, button_width) {
					show_ave_maria()
				}

				if controls_button("To house (q)", .SoundAndLighting, button_width) {
					show_to_house()
				}
				imgui.SameLine()

				if controls_button("Scene - ramp (w)", .SoundAndLighting, button_width) {
					show_scene_ramp()
				}
				imgui.SameLine()

				if controls_button("Scene - fade (f)", .SoundAndLighting, button_width) {
					show_scene_fade()
				}
				imgui.SameLine()

				if controls_button("Drop needle (p)", .Destructive, button_width) {
					show_drop_needle()
				}

				controls_group_end()
			}

			{
				controls_group_begin("Games", imgui.GetCursorScreenPos(), left_width)

				if controls_button("Innuendo", .Innuendo, button_width) {
					game_innuendo()
				}
				imgui.SameLine()

				if controls_button("Oscar Moment", .Game, button_width) {
					game_oscar_moment()
				}
				imgui.SameLine()

				if controls_button("Sounds Like\n  a Song", .Game, button_width) {
					game_sounds_like_a_song()
				}
				imgui.SameLine()

				if controls_button("Challenge", .Game, button_width) {
					game_challenge()
				}
				imgui.SameLine()

				if controls_button("Final Showdown", .Game, button_width) {
					game_final_showdown()
				}

				if controls_button("Irish Drinking Song", .Game, button_width) {
					game_irish_drinking_song()
				}

				controls_group_end()
			}

			{
				controls_group_begin("Lighting", imgui.GetCursorScreenPos(), left_width)

				if controls_button("House (b)##Lighting", .Lighting, button_width) {
					lighting_house()
				}
				imgui.SameLine()
				if controls_button("Scene (j)##Lighting", .Lighting, button_width) {
					lighting_scene()
				}
				imgui.SameLine()
				if controls_button("Scene - fade (l)##Lighting", .Lighting, button_width) {
					lighting_scene_fade()
				}
				imgui.SameLine()
				if controls_button("Fade to black (u)##Lighting", .Lighting, button_width) {
					lighting_fade_to_black()
				}
				imgui.SameLine()
				if controls_button("Cut to black (y)##Lighting", .Lighting, button_width) {
					lighting_cut_to_black()
				}
				if controls_button("Center focus (;)##Lighting", .Lighting, button_width) {
					lighting_center_focus()
				}
				imgui.SameLine()
				{
					fx := lighting_state(lighting_entity_ensure()).fx[.Innuendo]
					text := "Innuendo"
					target_prev: f32
					if fx.weight_current > 0 {
						text = "Cancel Innuendo"
						target_prev = fx.keys[fx.key_count - 1].value
					}
					if controls_button(
						strings.clone_to_cstring(
							fmt.tprint(text, "(a)##Lighting"),
							context.temp_allocator,
						),
						.Lighting,
						button_width,
					) {
						lighting_innuendo_toggle()
					}
				}
				imgui.SameLine()
				{
					fx := lighting_state(lighting_entity_ensure()).fx[.RainbowSting]
					text := " Rainbow sting"
					target_prev: f32
					if fx.weight_current > 0 {
						text = "    Cancel\n rainbow sting"
						target_prev = fx.keys[fx.key_count - 1].value
					}
					if controls_button(
						strings.clone_to_cstring(
							fmt.tprint(text, " (r)##Lighting"),
							context.temp_allocator,
						),
						.Lighting,
						button_width,
					) {
						lighting_rainbow_sting_toggle()
					}
				}

				imgui.SameLine()
				{
					fx := lighting_state(lighting_entity_ensure()).fx[.Pulsing]
					text := "Pulsing"
					target_prev: f32
					if fx.weight_current > 0 {
						text = "Cancel Pulsing"
						target_prev = fx.keys[fx.key_count - 1].value
					}
					if controls_button(
						strings.clone_to_cstring(
							fmt.tprint(text, " (s)##Lighting"),
							context.temp_allocator,
						),
						.Lighting,
						button_width,
					) {
						lighting_pulsing_toggle()
					}
				}

				controls_group_end()
			}

			{
				controls_group_begin("Sounds", imgui.GetCursorScreenPos(), left_width)

				if controls_button("Break glass (1)", .Sound, button_width) {
					sound_play_break_glass()
				}
				imgui.SameLine()
				if controls_button("Gunshot (2)", .Sound, button_width) {sound_play_gunshot()}
				imgui.SameLine()
				if controls_button(
					"Scream, lady! (3)",
					.Sound,
					button_width,
				) {sound_play_scream_lady()}
				imgui.SameLine()
				if controls_button("Fireworks (4)", .Sound, button_width) {sound_play_fireworks()}
				imgui.SameLine()
				if controls_button(
					"Train horn (5)",
					.Sound,
					button_width,
				) {sound_play_train_horn()}
				if controls_button(
					"Tick tick ding (6)",
					.Sound,
					button_width,
				) {sound_play_tick_tick_ding()}
				imgui.SameLine()
				if controls_button("Ding (7)", .Sound, button_width) {sound_play_ding()}
				imgui.SameLine()
				if controls_button("Lightning (8)", .Sound, button_width) {sound_play_lightning()}
				imgui.SameLine()
				if controls_button("Rain (9)", .Sound, button_width) {sound_play_rain()}
				imgui.SameLine()
				if controls_button("Meow (0)", .Sound, button_width) {sound_play_meow()}
				if controls_button(
					"Yeeeaaahhh (z)",
					.Sound,
					button_width,
				) {sound_play_yeeeaaahhh()}
				imgui.SameLine()
				if controls_button("Buzzer (x)", .Sound, button_width) {sound_play_buzzer()}
				imgui.SameLine()
				if controls_button("Whistle (c)", .Sound, button_width) {sound_play_whistle()}
				imgui.SameLine()
				if controls_button("Rimshot (d)", .Sound, button_width) {sound_play_rimshot()}
				if controls_button(
					"Game show sting (v)",
					.Sound,
					button_width,
				) {sound_play_game_show_sting()}
				imgui.SameLine()
				if controls_button(
					"Dun dun dun (k)",
					.Sound,
					button_width,
				) {sound_play_dun_dun_dun()}
				imgui.SameLine()
				if controls_button(
					"Orchestral hits (h)",
					.Sound,
					button_width,
				) {sound_play_orchestral_hits()}
				imgui.SameLine()
				if controls_button(
					"Brass stab (,)",
					.Sound,
					button_width,
				) {sound_play_brass_stab()}

				controls_group_end()
			}

			ensure(video_entity_get() != nil && gm.scores != nil)
			list_padding := imgui.GetStyle().FramePadding.y * 2
			video_list_height :=
				f32(max(1, len(video_entity_get().video.pages))) * list_row_height + list_padding
			media_origin := imgui.GetCursorScreenPos()
			media_width := (left_width - spacing.x) * 0.5
			media_height := max(200, imgui.GetContentRegionAvail().y)
			media_list_hovered := false

			{
				controls_group_begin("Music", media_origin, media_width, media_height)

				{
					if _, primary_ok := music_primary_playback(); primary_ok {
						style := button_styles[.Sound]
						imgui.PushStyleVarX(.FramePadding, 16)
						imgui.PushStyleColorImVec4(.Button, style.base)
						imgui.PushStyleColorImVec4(.ButtonHovered, style.hovered)
						imgui.PushStyleColorImVec4(.ButtonActive, style.active)
						if imgui.Button("Fade out (.)", {0, 0}) {
							music_playbacks_fade_all(2)
						}
						imgui.PopStyleColor(3)
						imgui.PopStyleVar(1)
					}
				}

				if controls_list_begin(
					"Playlists##ControlList",
					max(list_row_height, imgui.GetContentRegionAvail().y),
				) {
					for playlist_handle, index in gm.entities.playlist {
						playlist := entity_must_get(playlist_handle)
						_, primary_ok := music_primary_playback()
						primary_entity, primary_entity_ok := entity_get(gm.music_primary)
						is_current :=
							primary_ok &&
							primary_entity_ok &&
							primary_entity.music.playlist == playlist_handle
						if imgui.Selectable(
							strings.clone_to_cstring(playlist.label, context.temp_allocator),
							is_current,
						) {
							ensure(len(playlist.playlist_tracks) > 0)
							gm.sound_settings.music_browser_playlist_index = i32(index)
							gm.sound_settings.music_browser_track_index = 0
							wave_editor_track_select(playlist.playlist_tracks[0])

							if imgui.GetIO().KeyAlt {
								for &playback in gm.sound_settings.music_playbacks do music_playback_stop(&playback)
								track := playlist_pick_random_track(playlist_handle)
								ensure(
									track != ENTITY_HANDLE_NIL,
									"Couldn't pick track for playlist",
								)
								music_playback_start_playlist_track(playlist_handle, track, 0.3, 0)
							} else if is_current {
								music_playbacks_fade_all(2)
							} else {
								track := playlist_pick_random_track(playlist_handle)
								ensure(
									track != ENTITY_HANDLE_NIL,
									"Couldn't pick track for playlist",
								)

								music_crossfade(
									playlist_handle,
									track,
									0.3,
									gm.sound_settings.fade_in_time,
									gm.sound_settings.fade_out_time,
								)
							}
						}
					}
				}
				media_list_hovered = imgui.IsWindowHovered() && imgui.GetScrollMaxY() > 0
				imgui.EndChild()

				controls_group_end()
			}

			{
				controls_group_begin(
					"Video",
					{media_origin.x + media_width + spacing.x, media_origin.y},
					media_width,
					media_height,
				)

				status_height := imgui.GetTextLineHeightWithSpacing()
				if video_entity_get().video.active != nil {
					status_height += imgui.GetFrameHeightWithSpacing()
				}
				video_list_available := max(
					list_row_height,
					imgui.GetContentRegionAvail().y - status_height,
				)
				video_controls_draw(video_list_available)
				media_list_hovered ||=
					video_list_height > video_list_available &&
					imgui.IsWindowHovered(imgui.HoveredFlags_ChildWindows) &&
					!imgui.IsWindowHovered()

				controls_group_end()
			}

			controls_layout_end(!media_list_hovered)
			scroll_hovered := imgui.IsMouseHoveringRect(
				imgui.GetItemRectMin(),
				imgui.GetItemRectMax(),
			)

			{
				controls_group_begin(
					"Score slide",
					imgui.GetCursorScreenPos(),
					imgui.GetContentRegionAvail().x,
				)
				score_controls_draw()
				controls_group_end()
			}

			controls_layout_end(!scroll_hovered)

			imgui.SameLine()
			timers_draw()

			imgui.EndTabItem()
		}

		if imgui.BeginTabItem(tab_labels[.Music]) {
			music_tab_selected = true
			gm.active_tab = .Music

			controls_layout_begin("MusicEditorLayout")
			origin := imgui.GetCursorScreenPos()
			size := imgui.GetContentRegionAvail()
			playlist_width: f32 = 300
			spacing := imgui.GetStyle().ItemSpacing.x
			controls_group_begin("Playlist", origin, playlist_width)
			if imgui.BeginChild(
				"Playlist##List",
				{0, 0},
				{.FrameStyle, .AutoResizeY, .AlwaysAutoResize, .NavFlattened},
			) {
				for playlist_handle, index in gm.entities.playlist {
					playlist := entity_must_get(playlist_handle)
					if imgui.Selectable(
						strings.clone_to_cstring(playlist.label, context.temp_allocator),
						i32(index) == gm.sound_settings.music_browser_playlist_index,
					) {
						ensure(len(playlist.playlist_tracks) > 0)
						gm.sound_settings.music_browser_playlist_index = i32(index)
						gm.sound_settings.music_browser_track_index = 0
						wave_editor_track_select(playlist.playlist_tracks[0])
					}
				}
			}
			imgui.EndChild()
			controls_group_end()

			controls_group_begin(
				"Track",
				{origin.x + playlist_width + spacing, origin.y},
				size.x - playlist_width - spacing,
			)
			playlist := entity_must_get(music_browser_playlist_selected())
			if imgui.BeginChild(
				"Track##List",
				{0, 0},
				child_flags = {.FrameStyle, .AutoResizeY, .AlwaysAutoResize, .NavFlattened},
			) {
				for track_handle, index in playlist.playlist_tracks {
					track := entity_must_get(track_handle)
					if imgui.Selectable(
						strings.clone_to_cstring(track.track.title, context.temp_allocator),
						i32(index) == gm.sound_settings.music_browser_track_index,
					) {
						gm.sound_settings.music_browser_track_index = i32(index)
						wave_editor_track_select(track_handle)
					}
				}
			}
			imgui.EndChild()

			if wave_editor_preview_is_playing() {
				if imgui.Button("Stop preview") do wave_editor_preview_stop()
			} else if imgui.Button("Preview bounds") {
				wave_editor_preview_start(music_browser_track_selected())
			}
			wave_editor()

			controls_group_end()
			controls_layout_end()

			imgui.EndTabItem()
		}

		if imgui.BeginViewportSideBar(
			"StatusBar",
			vp,
			.Down,
			imgui.GetFrameHeight() * 2,
			{.NoScrollbar, .NoSavedSettings},
		) {
			imgui.AlignTextToFramePadding()
			imgui.Text(strings.clone_to_cstring(music_current_label(), context.temp_allocator))

			imgui.SameLine()
			imgui.TextUnformatted("|")
			imgui.SameLine()
			lighting_status_draw()

			progress_bar_width: f32 = 150
			toggle_label: cstring = "Show mode"
			toggle_width :=
				imgui.CalcTextSize(toggle_label).x +
				imgui.GetStyle().FramePadding.x * 2 +
				imgui.GetStyle().ItemSpacing.x
			imgui.SameLine(imgui.GetContentRegionAvail().x - progress_bar_width - toggle_width)

			music_progress := music_current_progress()
			music_played, music_length := music_current_time()
			music_time_text := music_time_pair_label(music_played, music_length)
			imgui.ProgressBar(
				music_progress,
				{progress_bar_width, 0},
				strings.clone_to_cstring(music_time_text, context.temp_allocator),
			)
			imgui.SameLine()
			controls_mode_button(toggle_label, .Show)
		}
		imgui.End()

		if !music_tab_selected do wave_editor_preview_stop()

		imgui.EndTabBar()
	}

	imgui.End()
}

projection_draw :: proc() {
	profiler_scope(#procedure)
	vp := imgui.GetMainViewport()
	imgui.SetNextWindowPos(vp.WorkPos)
	imgui.SetNextWindowSize(vp.WorkSize)

	imgui.PushStyleVarImVec2(.WindowPadding, {0, 0})
	imgui.PushStyleVar(.WindowRounding, 0)
	imgui.PushStyleVar(.WindowBorderSize, 0)

	imgui.Begin(
		"ProjectionRoot",
		nil,
		{
			.NoTitleBar,
			.NoResize,
			.NoMove,
			.NoCollapse,
			.NoBackground,
			.NoSavedSettings,
			.NoBringToFrontOnFocus,
			.NoNavFocus,
		},
	)
	imgui.PopStyleVar(3)

	switch gm.projection_source {
	case .Score:
		score_projection_draw()
	case .Timer:
		imgui.PushFontFloat(nil, 500)
		text := strings.clone_to_cstring(
			timers_projection_text_from(gm.projection_handle),
			context.temp_allocator,
		)
		text_size := imgui.CalcTextSize(text)
		imgui.SetCursorPos(
			{(vp.WorkSize.x - text_size.x) * 0.5, (vp.WorkSize.y - text_size.y) * 0.5},
		)
		imgui.TextColored({0.85, 0.25, 0.25, 1}, text)
		imgui.PopFont()
	case .Video, .Blank:
	// The video texture is the background; blank leaves it black.
	}

	imgui.End()
}

Controls_Mode :: enum u8 {
	Full,
	Show,
}

// Ignores step changes this soon after the last one so a double click or
// repeated key press cannot skip a step.
SHOW_STEP_LOCKOUT_MS :: 1500

Show_Group :: enum u8 {
	Pre_Show,
	Opening,
	Innuendo,
	Oscar_Moment,
	Sounds_Like_A_Song,
	Challenge,
	Final_Showdown,
	Irish_Drinking_Song,
	Closing,
}

show_group_labels := [Show_Group]cstring {
	.Pre_Show            = "Pre-show",
	.Opening             = "Opening",
	.Innuendo            = "Innuendo",
	.Oscar_Moment        = "Oscar Moment",
	.Sounds_Like_A_Song  = "Sounds Like a Song",
	.Challenge           = "Challenge",
	.Final_Showdown      = "Final Showdown",
	.Irish_Drinking_Song = "Irish Drinking Song",
	.Closing             = "Closing",
}

// In show order; Next and Previous walk this enum across groups.
Show_Step :: enum u8 {
	Pre_Show_Music,
	Opening_Show_Start,
	Opening_Scene,
	Innuendo_Start,
	Innuendo_End,
	Oscar_Moment_Start,
	Oscar_Moment_Drop_Needle,
	Oscar_Moment_Scene_Fade,
	Sounds_Like_A_Song_Start,
	Sounds_Like_A_Song_Stop,
	Challenge_Start,
	Challenge_Scene,
	Final_Showdown_Start,
	Final_Showdown_Rimshot,
	Final_Showdown_Scene_Fade,
	Irish_Drinking_Song_Start,
	Irish_Drinking_Song_Fade_Out,
	Closing_To_House,
	Closing_Post_Show,
}

show_steps := [Show_Step]struct {
	group: Show_Group,
	label: cstring,
} {
	.Pre_Show_Music               = {.Pre_Show, "House music"},
	.Opening_Show_Start           = {.Opening, "Show start"},
	.Opening_Scene                = {.Opening, "Scene"},
	.Innuendo_Start               = {.Innuendo, "Start"},
	.Innuendo_End                 = {.Innuendo, "End"},
	.Oscar_Moment_Start           = {.Oscar_Moment, "Start"},
	.Oscar_Moment_Drop_Needle     = {.Oscar_Moment, "Drop needle"},
	.Oscar_Moment_Scene_Fade      = {.Oscar_Moment, "Scene fade"},
	.Sounds_Like_A_Song_Start     = {.Sounds_Like_A_Song, "Start"},
	.Sounds_Like_A_Song_Stop      = {.Sounds_Like_A_Song, "Stop"},
	.Challenge_Start              = {.Challenge, "Start"},
	.Challenge_Scene              = {.Challenge, "Scene"},
	.Final_Showdown_Start         = {.Final_Showdown, "Start"},
	.Final_Showdown_Rimshot       = {.Final_Showdown, "Rimshot"},
	.Final_Showdown_Scene_Fade    = {.Final_Showdown, "Scene fade"},
	.Irish_Drinking_Song_Start    = {.Irish_Drinking_Song, "Start"},
	.Irish_Drinking_Song_Fade_Out = {.Irish_Drinking_Song, "Fade out"},
	.Closing_To_House             = {.Closing, "To house"},
	.Closing_Post_Show            = {.Closing, "Post-show"},
}

// Show mode handles Space and the arrow keys itself; ImGui keyboard nav would
// also press the focused button.
music_volume_slider_draw :: proc(label: cstring, width: f32) {
	imgui.PushItemWidth(width)
	music_vol := sound_music_current_volume() * 100
	if imgui.SliderFloat(label, &music_vol, 0, 100, "%.1f%%", imgui.SliderFlags_AlwaysClamp) {
		gm.sound_settings.music_volume = music_vol / 100
		primary, primary_ok := music_primary_playback()
		if primary_ok && primary.mixer_track != nil {
			music_playback_volume_set(primary, {{0, gm.sound_settings.music_volume}})
		}
		settings_save()
	}
	imgui.PopItemWidth()
}

lighting_status_draw :: proc() {
	state := lighting_state(lighting_entity_ensure())
	imgui.Text("Lighting: %s", lighting_look_labels[state.look])
	lighting_fx_count := 0
	for &fx, kind in state.fx {
		if fx.weight_current <= 0 do continue

		imgui.SameLine(0, 0)
		if lighting_fx_count == 0 {
			imgui.TextUnformatted(" | FX: ")
		} else {
			imgui.TextUnformatted(", ")
		}

		imgui.SameLine(0, 0)
		imgui.Text("%s %.0f%%", lighting_fx_labels[kind], f64(fx.weight_current * 100))
		lighting_fx_count += 1
	}
}

controls_mode_set :: proc(mode: Controls_Mode) {
	gm.controls_mode = mode
	io := gm.displays[.Controls].io
	switch mode {
	case .Full:
		io.ConfigFlags += {.NavEnableKeyboard}
	case .Show:
		io.ConfigFlags -= {.NavEnableKeyboard}
		wave_editor_preview_stop()
	}
}

controls_mode_button :: proc(label: cstring, mode: Controls_Mode) {
	imgui.PushStyleColorImVec4(.Button, {0, 0, 0, 0})
	imgui.PushStyleColorImVec4(.Text, {0.4, 0.4, 0.4, 1})
	if imgui.SmallButton(label) {
		controls_mode_set(mode)
		settings_save()
	}
	imgui.PopStyleColor(2)
}

show_step_locked :: proc() -> bool {
	state := &gm.show_mode
	return state.fired && gm.frame.last_time - state.fired_at_ms < SHOW_STEP_LOCKOUT_MS
}

show_step_fire :: proc(step: Show_Step) {
	if show_step_locked() do return
	state := &gm.show_mode
	state.step = step
	state.fired = true
	state.fired_at_ms = gm.frame.last_time
	state.scroll_pending = true
	switch step {
	case .Pre_Show_Music:
		show_pre_show()
	case .Opening_Show_Start:
		show_start()
	case .Opening_Scene:
		show_scene_ramp()
	case .Innuendo_Start, .Innuendo_End:
		game_innuendo()
	case .Oscar_Moment_Start:
		game_oscar_moment()
	case .Oscar_Moment_Drop_Needle:
		show_drop_needle()
	case .Oscar_Moment_Scene_Fade, .Final_Showdown_Scene_Fade:
		show_scene_fade()
	case .Sounds_Like_A_Song_Start, .Sounds_Like_A_Song_Stop:
		game_sounds_like_a_song()
	case .Challenge_Start:
		game_challenge()
	case .Challenge_Scene:
		lighting_scene()
	case .Final_Showdown_Start:
		game_final_showdown()
	case .Final_Showdown_Rimshot:
		sound_play_rimshot()
	case .Irish_Drinking_Song_Start:
		game_irish_drinking_song()
	case .Irish_Drinking_Song_Fade_Out:
		music_fade_out()
	case .Closing_To_House:
		show_to_house()
	case .Closing_Post_Show:
		show_post_show()
	}
}

show_step_next :: proc() {
	state := &gm.show_mode
	if !state.fired {
		show_step_fire(min(Show_Step))
	} else if state.step != max(Show_Step) {
		show_step_fire(Show_Step(int(state.step) + 1))
	}
}

show_step_previous :: proc() {
	state := &gm.show_mode
	if state.fired && state.step != min(Show_Step) {
		show_step_fire(Show_Step(int(state.step) - 1))
	}
}

show_draw :: proc() {
	profiler_scope(#procedure)
	state := &gm.show_mode
	style := imgui.GetStyle()
	vp := imgui.GetMainViewport()
	imgui.SetNextWindowPos(vp.WorkPos)
	imgui.SetNextWindowSize(vp.WorkSize)
	imgui.Begin(
		"Show",
		nil,
		{
			.NoTitleBar,
			.NoResize,
			.NoMove,
			.NoCollapse,
			.NoSavedSettings,
			.NoBringToFrontOnFocus,
			.NoScrollbar,
		},
	)

	has_next := !state.fired || state.step != max(Show_Step)
	next := state.fired && has_next ? Show_Step(int(state.step) + 1) : min(Show_Step)
	has_previous := state.fired && state.step != min(Show_Step)
	locked := show_step_locked()
	text_dim := imgui.Vec4{0.55, 0.55, 0.55, 1}
	blue := button_styles[.Game]

	imgui.PushFontFloat(nil, 30)
	if state.fired {
		step := show_steps[state.step]
		imgui.Text("NOW   %s:  %s", show_group_labels[step.group], step.label)
	} else {
		imgui.TextColored(text_dim, "NOW   Not started")
	}
	imgui.PopFont()
	toggle_label: cstring = "Full controls"
	imgui.SameLine(
		imgui.GetWindowWidth() -
		imgui.CalcTextSize(toggle_label).x -
		style.FramePadding.x * 2 -
		style.WindowPadding.x,
	)
	controls_mode_button(toggle_label, .Full)
	imgui.PushFontFloat(nil, 20)
	if has_next {
		step := show_steps[next]
		imgui.TextColored(text_dim, "UP NEXT   %s:  %s", show_group_labels[step.group], step.label)
	} else {
		imgui.TextColored(text_dim, "UP NEXT   End of show")
	}
	imgui.Dummy({0, 6})
	imgui.Separator()
	imgui.Dummy({0, 6})
	lighting_status_draw()
	imgui.SameLine(0, imgui.GetFontSize() * 1.5)
	if imgui.SmallButton("Reset") do lighting_house()
	imgui.SameLine(0, imgui.GetFontSize() * 1.5)
	music_volume_slider_draw("Music volume (+/-)", 400)
	imgui.PopFont()
	imgui.Dummy({0, 6})

	imgui.PushFontFloat(nil, 32)
	footer_height := imgui.GetFrameHeight() * 2
	imgui.PopFont()

	imgui.PushFontFloat(nil, 22)
	list_height := imgui.GetContentRegionAvail().y - footer_height - style.ItemSpacing.y
	imgui.BeginChild("Steps", {0, list_height}, {.Borders})
	pill_height := imgui.GetFrameHeight()
	label_width := imgui.GetFontSize() * 13
	connector_width := imgui.GetFontSize() * 1.5
	imgui.PushStyleVar(.FrameRounding, pill_height * 0.5)
	for group in Show_Group {
		current_group := state.fired && show_steps[state.step].group == group
		if current_group && state.scroll_pending {
			imgui.SetScrollHereY(0.3)
			state.scroll_pending = false
		}
		imgui.PushIDInt(i32(group))
		imgui.PushStyleColorImVec4(
			.ChildBg,
			current_group ? imgui.Vec4{0.14, 0.18, 0.28, 1} : imgui.Vec4{0, 0, 0, 0},
		)
		imgui.BeginChild("Group", {0, 0}, {.AutoResizeY, .AlwaysUseWindowPadding}, {.NoScrollbar})
		if current_group {
			position := imgui.GetWindowPos()
			imgui.DrawList_AddRectFilled(
				imgui.GetWindowDrawList(),
				position,
				{position.x + 5, position.y + imgui.GetWindowHeight()},
				imgui.GetColorU32ImVec4(blue.active),
			)
		}
		imgui.AlignTextToFramePadding()
		if current_group {
			imgui.TextUnformatted(show_group_labels[group])
		} else {
			imgui.TextColored(text_dim, show_group_labels[group])
		}

		first := true
		for step in Show_Step {
			if show_steps[step].group != group do continue
			label := show_steps[step].label
			width := imgui.CalcTextSize(label).x + style.FramePadding.x * 4
			if first {
				imgui.SameLine(label_width)
			} else {
				imgui.SameLine(0, 0)
				if imgui.GetContentRegionAvail().x < connector_width + width {
					imgui.NewLine()
					imgui.SetCursorPosX(label_width)
				} else {
					start := imgui.GetCursorScreenPos()
					middle := start.y + pill_height * 0.5
					imgui.DrawList_AddLine(
						imgui.GetWindowDrawList(),
						{start.x, middle},
						{start.x + connector_width, middle},
						imgui.GetColorU32ImVec4({0.35, 0.35, 0.35, 1}),
						2,
					)
					imgui.Dummy({connector_width, pill_height})
					imgui.SameLine(0, 0)
				}
			}
			first = false

			done := state.fired && step < state.step
			current := state.fired && step == state.step
			upcoming := has_next && step == next
			base := imgui.Vec4{0.2, 0.2, 0.2, 1}
			text := imgui.Vec4{0.9, 0.9, 0.9, 1}
			if done {
				base = {0.13, 0.13, 0.13, 1}
				text = text_dim
			} else if current {
				base = {0.22, 0.48, 0.95, 1}
				text = {1, 1, 1, 1}
			}
			imgui.PushStyleColorImVec4(.Button, base)
			imgui.PushStyleColorImVec4(.ButtonHovered, current ? base : blue.hovered)
			imgui.PushStyleColorImVec4(.ButtonActive, blue.active)
			imgui.PushStyleColorImVec4(.Text, text)
			// A filled pill behind the button outlines it; a stroked
			// FrameBorderSize border on a fully rounded frame renders jagged.
			if upcoming {
				start := imgui.GetCursorScreenPos()
				imgui.DrawList_AddRectFilled(
					imgui.GetWindowDrawList(),
					{start.x - 2, start.y - 2},
					{start.x + width + 2, start.y + pill_height + 2},
					imgui.GetColorU32ImVec4({0.5, 0.7, 1, 1}),
					pill_height * 0.5 + 2,
				)
			}
			imgui.PushIDInt(i32(step))
			if imgui.Button(label, {width, pill_height}) do show_step_fire(step)
			imgui.PopID()
			imgui.PopStyleColor(4)
		}

		imgui.EndChild()
		imgui.PopStyleColor()
		imgui.PopID()
	}
	imgui.PopStyleVar()
	imgui.EndChild()
	imgui.PopFont()

	imgui.PushFontFloat(nil, 32)
	imgui.PushStyleVar(.FrameRounding, 8)
	imgui.BeginDisabled(!has_previous || locked)
	imgui.PushStyleColorImVec4(.Text, text_dim)
	if imgui.Button("< Prev", {imgui.GetFontSize() * 5, footer_height}) do show_step_previous()
	imgui.PopStyleColor()
	imgui.EndDisabled()
	imgui.SameLine()

	next_label: cstring = "End of show"
	if has_next {
		step := show_steps[next]
		next_label = fmt.ctprintf(
			"NEXT:  %s  -  %s   >",
			show_group_labels[step.group],
			step.label,
		)
	}
	imgui.BeginDisabled(!has_next || locked)
	imgui.PushStyleColorImVec4(.Button, {0.18, 0.4, 0.85, 1})
	imgui.PushStyleColorImVec4(.ButtonHovered, {0.25, 0.5, 0.95, 1})
	imgui.PushStyleColorImVec4(.ButtonActive, {0.3, 0.58, 1, 1})
	if imgui.Button(next_label, {-1, footer_height}) do show_step_next()
	imgui.PopStyleColor(3)
	imgui.EndDisabled()
	if locked {
		elapsed := f32(gm.frame.last_time - state.fired_at_ms) / SHOW_STEP_LOCKOUT_MS
		start := imgui.GetItemRectMin()
		end := imgui.GetItemRectMax()
		imgui.DrawList_AddRectFilled(
			imgui.GetWindowDrawList(),
			{start.x, end.y - 6},
			{start.x + (end.x - start.x) * elapsed, end.y},
			imgui.GetColorU32ImVec4({1, 1, 1, 0.6}),
			3,
		)
	}
	imgui.PopStyleVar()
	imgui.PopFont()

	imgui.End()
}

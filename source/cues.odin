package game

import "core:strings"

// What executes when a cue fires. Several bits may be set at once. The fades
// fade out what is already playing over fade_out_s instead of starting anything.
Cue_Action :: enum u8 {
	Sound,
	Music,
	Lighting,
	Video,
	Score,
	Fade_Music,
	Fade_Video,
	Timer_Start,
	Timer_Pause,
	Timer_Mark,
	Timer_Stop,
}

Cue_Actions :: bit_set[Cue_Action;u16]

// Fire every action of one cue at once, recording them. Missing subsystems skip
// their side effect while the record still shows the dispatch.
cue_dispatch :: proc(cue: ^Entity_Cue) -> Cue_Actions {
	ensure(cue != nil)
	fire := cue.actions
	cue.fired += fire
	if .Sound in fire && gm.sound_settings != nil {
		sound_play(cue.sound, cue.sound_volume)
	}
	if .Music in fire && gm.sound_settings != nil {
		cue_music_fire(cue)
	}
	if .Lighting in fire && gm.lighting.socket != nil {
		if cue.lighting_fx_reset do lighting_fx_deactivate_all()
		lighting_look_activate(cue.look)
	}
	if .Video in fire {
		// The selected video is already the default source, so a cue only
		// needs to switch pages. A page the deck no longer has leaves the
		// selection alone.
		if video_entity_get() != nil && len(cue.video_page) > 0 {
			if _, ok := video_page_find(cue.video_page); ok {
				score_projection_hide()
				video_page_show(cue.video_page)
			}
		}
	}
	if .Score in fire && gm.scores != nil {
		score_board_select(int(cue.scoreboard))
		gm.scores.active = int(cue.scoreboard)
	}
	if .Fade_Music in fire && gm.sound_settings != nil {
		music_playbacks_fade_all(cue.fade_out_s)
	}
	if .Fade_Video in fire && video_entity_get() != nil {
		video_fade_start(cue.fade_out_s)
	}
	if fire & {.Timer_Start, .Timer_Pause, .Timer_Mark, .Timer_Stop} != {} {
		ensure(len(cue.timer_label) > 0)
		// Stepping backwards through a show can pause, mark or stop a timer
		// that was never started, so a missing timer is not an error.
		index := -1
		for handle, i in gm.entities.timer {
			if entity_must_get(handle).label == cue.timer_label do index = i
		}
		if .Timer_Start in fire {
			if index < 0 {
				timers_add(cue.timer_label, cue.timer_s)
				index = len(gm.entities.timer) - 1
			}
			timer := timer_at(index)
			if timer.timer.done do timer.timer.remaining_s = cue.timer_s
			if !timer.timer.running || timer.timer.done do timers_start(index)
		}
		if .Timer_Pause in fire && index >= 0 do timer_at(index).timer.running = false
		if .Timer_Mark in fire && index >= 0 do timers_mark(index)
		if .Timer_Stop in fire && index >= 0 do timers_stop(index)
	}
	return fire
}

// Resolve one random track from the cue's playlist entity and crossfade into
// it. A missing playlist or an empty pick is a programming error.
cue_music_fire :: proc(cue: ^Entity_Cue) {
	playlist := entity_must_get(cue.playlist)
	ensure(.Playlist in playlist.caps)
	track := playlist_pick_random_track(cue.playlist)
	ensure(track != ENTITY_HANDLE_NIL)
	music_crossfade(cue.playlist, track, cue.music_volume, cue.fade_in_s, cue.fade_out_s)
}

cue_fire :: proc(index: int) {
	timer := timer_at(index)
	cue_dispatch(&timer.cue)
}

timers_cue_arm_sound :: proc(index: int, name: SoundEffectName, volume: f32) {
	timer := timer_at(index)
	timer.cue.actions += {.Sound}
	timer.cue.sound = name
	timer.cue.sound_volume = volume
}

timers_cue_arm_music :: proc(
	index: int,
	playlist: PlaylistName,
	volume, fade_in_s, fade_out_s: f32,
) {
	timer := timer_at(index)
	timer.cue.actions += {.Music}
	timer.cue.playlist = entity_playlist_handle_for_name(playlist)
	timer.cue.music_volume = volume
	timer.cue.fade_in_s = fade_in_s
	timer.cue.fade_out_s = fade_out_s
}

timers_cue_arm_lighting :: proc(index: int, look: LightingLook, fx_reset := false) {
	timer := timer_at(index)
	timer.cue.actions += {.Lighting}
	timer.cue.look = look
	timer.cue.lighting_fx_reset = fx_reset
}

timers_cue_arm_projection :: proc(
	index: int,
	video, score: bool,
	video_page := "",
	scoreboard := Score_Board.Game,
) {
	timer := timer_at(index)
	if video {
		timer.cue.actions += {.Video}
		timer.cue.video_page = strings.clone(video_page)
	}
	if score {
		timer.cue.actions += {.Score}
		timer.cue.scoreboard = scoreboard
	}
}

package game

import "core:slice"

Cue_Target :: enum u8 {
	Sound,
	Music,
	Music_Volume,
	Lighting,
	Lighting_Fx,
	Video,
	Score,
	Timer,
}

Sound_Play :: struct {
	name:   SoundEffectName,
	volume: f32,
}

Music_Play :: struct {
	playlist:   PlaylistName,
	volume:     f32,
	fade_in_s:  f32,
	fade_out_s: f32,
}

Music_Fade_Out :: struct {
	fade_s: f32,
}

Lighting_Fx_Reset :: struct {}

Video_Fade_Out :: struct {
	fade_s: f32,
}

Score_Hidden :: struct {}

Timer_Command :: enum u8 {
	Start,
	Pause,
	Mark,
	Stop,
}

Timer_Change :: struct {
	label:      string,
	command:    Timer_Command,
	duration_s: f32,
}

// f32 values lerp between keys; every other value applies once, when its key's
// time is reached. A string is a video page.
Cue_Value :: union {
	f32,
	Sound_Play,
	Music_Play,
	Music_Fade_Out,
	LightingLook,
	Lighting_Fx_Reset,
	string,
	Video_Fade_Out,
	Score_Board,
	Score_Hidden,
	Timer_Change,
}

Cue_Key :: struct {
	at_seconds: f32,
	value:      Cue_Value,
}

// One change to the app: from the moment it runs, its target follows the keys.
// fx picks the effect for Lighting_Fx.
Cue :: struct {
	target: Cue_Target,
	fx:     LightingFxKind,
	keys:   []Cue_Key,
}

Cue_Running :: struct {
	cue:       Cue,
	elapsed_s: f32,
	key_next:  int,
	done:      bool,
}

// Runs each cue in order. Keys at 0 s apply before this returns. A cue on a
// target that is already running replaces it.
cue_run :: proc(cues: ..Cue) {
	for cue in cues {
		ensure(len(cue.keys) > 0)
		for key, k in cue.keys {
			ensure(cue_key_fits(cue.target, key.value))
			if k > 0 do ensure(key.at_seconds >= cue.keys[k - 1].at_seconds)
		}
		for &running in gm.cues_running {
			if running.cue.target == cue.target && running.cue.fx == cue.fx do running.done = true
		}
		running := Cue_Running {
			cue = cue,
		}
		// Callers pass stack literals; the running cue outlives them.
		running.cue.keys = slice.clone(cue.keys)
		if !cue_running_advance(&running, 0) do append(&gm.cues_running, running)
	}
}

cue_key_fits :: proc(target: Cue_Target, value: Cue_Value) -> bool {
	switch _ in value {
	case f32:
		return target == .Music_Volume || target == .Lighting_Fx
	case Sound_Play:
		return target == .Sound
	case Music_Play, Music_Fade_Out:
		return target == .Music
	case LightingLook, Lighting_Fx_Reset:
		return target == .Lighting
	case string, Video_Fade_Out:
		return target == .Video
	case Score_Board, Score_Hidden:
		return target == .Score
	case Timer_Change:
		return target == .Timer
	}
	return false
}

// Applying a key can run more cues, which appends to this array or marks
// entries done, so each entry is copied out and written back by index.
cues_running_update :: proc(dt: f32) {
	// Cues started while applying already applied their 0 s keys.
	count := len(gm.cues_running)
	for i in 0 ..< count {
		running := gm.cues_running[i]
		if running.done do continue
		done := cue_running_advance(&running, dt)
		if gm.cues_running[i].done do continue
		running.done = done
		gm.cues_running[i] = running
	}
	for i := len(gm.cues_running) - 1; i >= 0; i -= 1 {
		if gm.cues_running[i].done do ordered_remove(&gm.cues_running, i)
	}
}

// Where an FX weight is heading: the last key of its running cue, or its
// current weight.
lighting_fx_target :: proc(kind: LightingFxKind) -> f32 {
	for running in gm.cues_running {
		if running.done || running.cue.target != .Lighting_Fx || running.cue.fx != kind do continue
		return running.cue.keys[len(running.cue.keys) - 1].value.(f32)
	}
	return lighting_state(lighting_entity_ensure()).fx[kind].weight_current
}

// Returns true once every key has applied.
cue_running_advance :: proc(running: ^Cue_Running, dt: f32) -> bool {
	running.elapsed_s += dt
	keys := running.cue.keys
	if _, lerped := keys[0].value.(f32); lerped {
		points := make([]Envelope_Point, len(keys), context.temp_allocator)
		for key, k in keys do points[k] = {key.at_seconds, key.value.(f32)}
		cue_value_apply(running.cue, envelope_value_at(points, running.elapsed_s))
	} else {
		for running.key_next < len(keys) &&
		    keys[running.key_next].at_seconds <= running.elapsed_s {
			cue_value_apply(running.cue, keys[running.key_next].value)
			running.key_next += 1
		}
	}
	return running.elapsed_s >= keys[len(keys) - 1].at_seconds
}

// Missing subsystems skip their side effect.
cue_value_apply :: proc(cue: Cue, value: Cue_Value) {
	switch v in value {
	case f32:
		#partial switch cue.target {
		case .Music_Volume:
			if gm.sound_settings == nil do return
			if playback, ok := music_primary_playback(); ok && playback.mixer_track != nil {
				music_playback_volume_set(playback, {{0, v}})
			}
		case .Lighting_Fx:
			lighting_state(lighting_entity_ensure()).fx[cue.fx].weight_current = v
		case:
			unreachable()
		}
	case Sound_Play:
		if gm.sound_settings != nil do sound_play(v.name, v.volume)
	case Music_Play:
		if gm.sound_settings == nil do return
		playlist := entity_playlist_handle_for_name(v.playlist)
		ensure(.Playlist in entity_must_get(playlist).caps)
		track := playlist_pick_random_track(playlist)
		ensure(track != ENTITY_HANDLE_NIL)
		music_crossfade(playlist, track, v.volume, v.fade_in_s, v.fade_out_s)
	case Music_Fade_Out:
		if gm.sound_settings != nil do music_playbacks_fade_all(v.fade_s)
	case LightingLook:
		if gm.lighting.socket != nil do lighting_look_activate(v)
	case Lighting_Fx_Reset:
		lighting_fx_deactivate_all()
	case string:
		// A page the deck no longer has leaves the slide and the score alone.
		if video_entity_get() == nil do return
		if _, ok := video_page_find(v); ok {
			score_projection_hide()
			video_page_show(v)
		}
	case Video_Fade_Out:
		if video_entity_get() != nil do video_fade_start(v.fade_s)
	case Score_Board:
		if gm.scores == nil do return
		score_board_select(int(v))
		gm.scores.active = int(v)
	case Score_Hidden:
		score_projection_hide()
	case Timer_Change:
		ensure(len(v.label) > 0)
		// Stepping backwards through a show can pause, mark or stop a timer
		// that was never started, so a missing timer is not an error.
		index := -1
		for handle, i in gm.entities.timer {
			if entity_must_get(handle).label == v.label do index = i
		}
		switch v.command {
		case .Start:
			if index < 0 {
				timers_add(v.label, v.duration_s)
				index = len(gm.entities.timer) - 1
			}
			timer := timer_at(index)
			if timer.timer.done do timer.timer.remaining_s = v.duration_s
			if !timer.timer.running || timer.timer.done do timers_start(index)
		case .Pause:
			if index >= 0 do timer_at(index).timer.running = false
		case .Mark:
			if index >= 0 do timers_mark(index)
		case .Stop:
			if index >= 0 do timers_stop(index)
		}
	}
}

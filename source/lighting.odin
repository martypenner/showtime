package game

import hm "core:container/handle_map"
import "core:fmt"
import "core:log"
import "core:strings"
import "osc"

LightingLook :: enum {
	House,
	Scene,
	SceneWithFullFade,
	CenterFocus,
	Challenge,
	FinalShowdown,
}

LightingFxKind :: enum {
	Blackout,
	RainbowSting,
	Pulsing,
	Rain,
	Innuendo,
	AveMaria,
}

LightingFx :: struct {
	weight_current: f32,
	weight_sent:    f32,
}

lighting_init :: proc() {
	for kind in LightingFxKind {
		kind_str, enum_ok := fmt.enum_value_to_string(kind)
		log.ensuref(enum_ok, "Failed to convert LightingFxKind enum to string: %v", kind)
		gm.lighting.fx_osc_address[kind] = fmt.aprint(
			"/globalEffects/",
			strings.to_camel_case(kind_str, context.temp_allocator),
			"/effects/weight",
			sep = "",
		)
	}
	lighting_entity_ensure()
}

// The sole .Lighting entity owns the look and FX envelopes. Socket and
// endpoint stay global as rig configuration.
lighting_entity_ensure :: proc() -> Entity_Handle {
	if len(gm.entities.lighting) > 0 {
		if _, ok := entity_get(gm.entities.lighting[0]); ok do return gm.entities.lighting[0]
	}
	return entity_create({.Lighting}, "Lighting")
}

// Resolves the lighting payload owned by a .Lighting entity.
lighting_state :: proc(handle: Entity_Handle) -> ^Entity_Lighting {
	entity := entity_must_get(handle)
	ensure(.Lighting in entity.caps)
	state, ok := hm.get(&gm.entities.lighting_states, entity.lighting)
	ensure(ok && state.owner == handle)
	return state
}

lighting_look_activate :: proc(look: LightingLook) {
	socket, ok := gm.lighting.socket.?
	ensure(ok)

	look_str, enum_ok := fmt.enum_value_to_string(look)
	log.ensuref(enum_ok, "Failed to convert LightingLook enum to string: %v", enum_ok)
	look_name := strings.to_camel_case(look_str, context.temp_allocator)
	log.debugf("Activating lighting look: %s", look_name)

	lighting_state(lighting_entity_ensure()).look = look
	osc.float_send(
		socket,
		gm.lighting.endpoint,
		fmt.tprint("/scenes/", look_name, "/load", sep = ""),
		1.0,
	)
}

lighting_fx_deactivate_all :: proc() {
	state := lighting_state(lighting_entity_ensure())
	for &fx, kind in state.fx {
		cue_run({target = .Lighting_Fx, fx = kind, keys = {{0, fx.weight_current}, {2, 0}}})
	}
}

lighting_update :: proc(dt: f32) {
	socket, socket_ok := gm.lighting.socket.?
	ensure(socket_ok)

	for handle in gm.entities.lighting {
		state := lighting_state(handle)
		for &fx, kind in state.fx {
			weight := fx.weight_current
			if weight != fx.weight_sent {
				osc.float_send(
					socket,
					gm.lighting.endpoint,
					gm.lighting.fx_osc_address[kind],
					weight,
				)
				fx.weight_sent = weight
			}
		}
	}
}

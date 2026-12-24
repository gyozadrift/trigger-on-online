# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const SHOOTERS := ["Asteroid","Viper","Hound","Meteor"]
const Parameters := preload("res://battle_frontend/agent_parameters.gd")
# Authored edge lengths in metres at neutral Trion. The volume of a full
# formation scales with the agent's Trion parameter throughout a match.
const CUBE_EDGE := {"Asteroid":0.27,"Hound":0.28,"Viper":0.285,"Meteor":0.31}
const LINKED_CUBE_ANGLES := Vector3(0.12,0.40,-0.09)
const SNIPERS := ["Egret","Lightning","Ibis"]
const BLADES := ["Kogetsu","Raygust","Scorpion"]
static func cube_edge(actor: Dictionary, chip: String) -> float:
	var volume := float(Parameters.level(actor,"trion"))/Parameters.NEUTRAL
	return CUBE_EDGE[chip]*pow(volume,1.0/3.0)

static func cube_offset(actor: Dictionary, side: int, body_height: float, edge: float) -> Vector3:
	var sign_x := -1.0 if side==0 else 1.0
	var hover := sin(float(actor.get("pose_clock",0.0))*2.0+side*PI)*0.026
	var velocity: Vector2 = actor.get("gait_velocity",Vector2.ZERO)
	var run := smoothstep(0.15,2.75,velocity.length())
	var offset := Vector3(sign_x*0.56,1.30+hover-0.06*run,-0.28)*body_height
	offset.x += sign_x*maxf(edge-0.24,0.0)*0.65
	var facing: Vector2 = actor.facing
	return offset.rotated(Vector3.UP,atan2(-facing.x,-facing.y))


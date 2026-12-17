extends Node
## Boot: builds the low-res world viewport, the final composite and the UI layer.

var sv: SubViewport
var world: World
var screen: ColorRect
var ui: CanvasLayer
var dev: Node

func _ready() -> void:
	sv = SubViewport.new()
	sv.size = Vector2i(K.VIEW_W + 2, K.VIEW_H + 2)
	sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	sv.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	sv.transparent_bg = false
	add_child(sv)
	world = World.new()
	sv.add_child(world)
	screen = ColorRect.new()
	screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	var sm := ShaderMaterial.new()
	sm.shader = load("res://shaders/composite.gdshader")
	sm.set_shader_parameter("game", sv.get_texture())
	screen.material = sm
	add_child(screen)
	ui = CanvasLayer.new()
	add_child(ui)
	dev = load("res://src/dev/dev.gd").new()
	dev.main = self
	add_child(dev)

func _process(_d: float) -> void:
	(screen.material as ShaderMaterial).set_shader_parameter("frac_px", world.cam_frac)

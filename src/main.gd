extends Node
## Boot: builds the low-res world viewport, the final composite and the UI layer.

var sv: SubViewport
var world: World
var screen: ColorRect
var ui: CanvasLayer
var dev: Node
var hud: Hud
var screens: Screens
var run: Run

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
	hud = Hud.new()
	hud.world = world
	ui.add_child(hud)
	screens = Screens.new()
	screens.world = world
	screens.hud = hud
	screens.main = self
	ui.add_child(screens)
	run = Run.new()
	run.main = self
	run.world = world
	run.hud = hud
	run.screens = screens
	hud.run = run
	screens.run = run
	add_child(run)
	dev = load("res://src/dev/dev.gd").new()
	dev.main = self
	add_child(dev)

var fade := 0.0
var fade_to := 0.0

func _process(d: float) -> void:
	var m := screen.material as ShaderMaterial
	m.set_shader_parameter("frac_px", world.cam_frac)
	var fx := world.fx
	m.set_shader_parameter("flash", Color(fx.flash_col.r, fx.flash_col.g, fx.flash_col.b, clampf(fx.flash, 0.0, 0.8)))
	m.set_shader_parameter("hurt", fx.hurt_vignette)
	var low := 0.0
	if world.hero and G.max_hp > 0.0 and G.hp > 0.0 and G.hp / G.max_hp < 0.3:
		low = 1.0 - G.hp / G.max_hp / 0.3
	m.set_shader_parameter("low_hp", low)
	m.set_shader_parameter("time", Time.get_ticks_msec() * 0.001)
	fade = move_toward(fade, fade_to, d * 2.5)
	m.set_shader_parameter("fade", fade)
	m.set_shader_parameter("desat", 0.75 if (world.hero and world.hero.st == Hero.St.DEAD) else 0.0)

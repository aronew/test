extends SceneTree
# Rendering spike: low-res SubViewport, canvas shader, PointLight2D with shadows, capture to PNG.
func _initialize() -> void:
	var sv := SubViewport.new()
	sv.size = Vector2i(640, 360)
	sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	sv.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	root.add_child(sv)
	var bg := ColorRect.new(); bg.size = Vector2(640, 360); bg.color = Color(0.5, 0.5, 0.6)
	sv.add_child(bg)
	var cm := CanvasModulate.new(); cm.color = Color(0.15, 0.15, 0.25); sv.add_child(cm)
	var light := PointLight2D.new()
	var grad := GradientTexture2D.new(); grad.fill = GradientTexture2D.FILL_RADIAL
	grad.fill_from = Vector2(0.5, 0.5); grad.fill_to = Vector2(1.0, 0.5)
	var g := Gradient.new(); g.set_color(0, Color.WHITE); g.set_color(1, Color(0, 0, 0, 0)); grad.gradient = g
	grad.width = 256; grad.height = 256
	light.texture = grad; light.position = Vector2(320, 180); light.energy = 1.5; light.color = Color(1.0, 0.8, 0.5)
	light.shadow_enabled = true
	sv.add_child(light)
	var occ := LightOccluder2D.new(); var op := OccluderPolygon2D.new()
	op.polygon = PackedVector2Array([Vector2(400, 150), Vector2(440, 150), Vector2(440, 220), Vector2(400, 220)])
	occ.occluder = op; sv.add_child(occ)
	var box := ColorRect.new(); box.position = Vector2(400, 150); box.size = Vector2(40, 70); box.color = Color(0.2, 0.2, 0.2); sv.add_child(box)
	var poly := Polygon2D.new(); poly.polygon = PackedVector2Array([Vector2(200, 200), Vector2(230, 150), Vector2(260, 200)]); poly.color = Color(0.9, 0.2, 0.3); sv.add_child(poly)
	for i in 6:
		await process_frame
	var img := sv.get_texture().get_image()
	img.save_png("res://out/spike.png")
	print("renderer: ", RenderingServer.get_video_adapter_name(), " | ", RenderingServer.get_current_rendering_method())
	quit()

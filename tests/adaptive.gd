extends SceneTree
class Recorder:
	extends Reference
	var commands = []
	var metadata = {"eligible":true,"revision":1,"controls":[]}
	var surface = {"context":"room","key":"test","targets":[]}
	func execute(method,args="{}"):
		if method == "command": commands.append(JSON.parse(args).result)
		return ""
	func query(method):
		if method in ["controls","targets"]: return JSON.print(surface)
		return JSON.print(metadata)
	func buffer(_method):
		var data = PoolByteArray()
		var scale = metadata.get("atlas_scale",1)
		data.resize(128*metadata.get("atlas_slots",5)*128*4*scale*scale)
		return data
var player
var failed = false
func check(ok,message):
	if not ok:
		failed = true
		printerr("FAIL: ",message)
func _init(): call_deferred("begin")
func screen_mouse(point, pressed = null):
	var event = InputEventMouseMotion.new() if pressed == null else InputEventMouseButton.new()
	event.position = point*Vector2(OS.window_size)/player.layout_size
	event.global_position = event.position
	if pressed != null:
		event.button_index = 1
		event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func screen_touch(point, pressed):
	# Exercise Godot's actual mouse emulation and viewport scaling.
	var touch = InputEventScreenTouch.new()
	touch.index = 0
	touch.position = point*Vector2(OS.window_size)/player.layout_size
	touch.pressed = pressed
	Input.parse_input_event(touch)
	Input.flush_buffered_events()

func screen_drag(point):
	var drag = InputEventScreenDrag.new()
	drag.index = 0
	drag.position = point*Vector2(OS.window_size)/player.layout_size
	Input.parse_input_event(drag)
	Input.flush_buffered_events()

func pointer_command_count(recorder):
	var count = 0
	for command in recorder.commands:
		if command.action == "pointer":
			count += 1
	return count
func fit(message):
	var bounds = player.modal.get_global_rect()
	check(bounds.position.x >= 0 and bounds.position.y >= 0 and bounds.end.x <= player.layout_size.x+1 and bounds.end.y <= player.layout_size.y+1,message)
func begin():
	player = load("res://Main.tscn").instance()
	get_root().add_child(player)
	player.set_process(false)
	player.close_modal()
	var recorder = Recorder.new()
	player.runtime = recorder
	player.ready = true
	player.has_frame = true
	player.config.clear()
	check(player.adaptive_enabled() == (not player.classic_format_device()),"new settings default to adaptive only on supported devices")
	player.show_first_layout()
	yield(self, "idle_frame")
	check("Classic" in player.get_focus_owner().text if player.classic_format_device() else "Compact" in player.get_focus_owner().text,"setup focuses device-appropriate default")
	player.close_modal()
	for saved_choice in [false,true]:
		player.config.set_value("graphics","adaptive_exploration",saved_choice)
		check(player.adaptive_enabled() == saved_choice,"explicit layout preferences survive new defaults")
		player.show_first_layout()
		yield(self, "idle_frame")
		var expected = "Compact" if saved_choice and not player.classic_format_device() else "Classic"
		check(expected in player.get_focus_owner().text,"setup respects saved layout preference")
		player.close_modal()
	player.config.clear()
	check(not player.config.get_value("graphics","layout_chosen",false),"older settings have not dismissed the new chooser")
	if "--classic-device" in OS.get_cmdline_args():
		player.config.set_value("graphics","adaptive_exploration",true)
		player.sync_adaptive_layout()
		check(player.classic_format_device() and not player.adaptive_active,"native 4:3 display always uses Classic")
		check(not player.layout_switch.visible,"4:3 hides quick switch")
		print("CLASSIC DEVICE ","FAIL" if failed else "PASS")
		quit(1 if failed else 0)
		return
	var names = ["life","bag","watch","map","navarrow"]
	for i in range(5):
		recorder.metadata.controls.append({"name":names[i],"label":names[i],"x":100+i*30,"y":280,"w":20,"h":20,"aim_x":110+i*30,"aim_y":290,"slot":i})
	player.config.set_value("graphics","adaptive_exploration",true)
	for dimensions in [Vector2(640,480),Vector2(720,480),Vector2(480,800),Vector2(1280,720)]:
		OS.set_window_size(dimensions)
		yield(create_timer(0.3),"timeout")
		player.update_touch_layout()
		player.sync_adaptive_layout()
		check(player.adaptive_active == (dimensions.x/dimensions.y >= 1.6),"adaptive is strictly widescreen only " + str(dimensions))
		check(player.classic_format(dimensions) == (max(dimensions.x,dimensions.y)/min(dimensions.x,dimensions.y)<1.6),"phone orientation distinguished from classic device")
	check(player.adaptive_active,"wide exploration enabled")
	for atlas_scale in [2,1,2]:
		recorder.metadata["atlas_scale"] = atlas_scale
		player.sync_adaptive_layout()
		check(player.adaptive_active and player.adaptive_atlas_scale == atlas_scale,"side panels accept original and HD artwork")
		check(player.adaptive_atlas_texture.get_width() == 640*atlas_scale,"atlas texture resizes without requiring a game-state revision")
		yield(VisualServer, "frame_post_draw")
	recorder.metadata["atlas_scale"] = 3
	player.sync_adaptive_layout()
	check(not player.adaptive_active,"invalid atlas scale falls back safely")
	recorder.metadata["atlas_scale"] = 2
	player.overlays = [{"op":"text","text":"A Deck","font":"12px Arial","x":20,"y":24,"color":"#fff"},{"op":"rect","x":0,"y":0,"w":512,"h":384,"color":"rgba(0,0,0,0.5)"}]
	player.sync_adaptive_layout()
	check(player.adaptive_active,"location labels and navigation fades preserve side panels")
	yield(VisualServer, "frame_post_draw")
	player.overlays = []
	# Short engine moments keep the side panels; lasting ones and full screens do not.
	var steady = recorder.metadata.duplicate(true)
	player.adaptive_hold_ms = 400
	recorder.metadata = steady.duplicate(true)
	recorder.metadata["eligible"] = false
	recorder.metadata["hold"] = true
	recorder.metadata["reason"] = "room not showing"
	player.sync_adaptive_layout()
	check(player.adaptive_active and player.layout_switch.visible,"a room change holds the side panels and the quick switch")
	recorder.metadata = steady.duplicate(true)
	player.sync_adaptive_layout()
	check(player.adaptive_active and player.adaptive_leaving_since < 0,"returning to exploration within the hold never showed classic")
	recorder.metadata["eligible"] = false
	recorder.metadata["hold"] = true
	player.sync_adaptive_layout()
	yield(create_timer(0.5),"timeout")
	player.sync_adaptive_layout()
	check(not player.adaptive_active,"a hold that lasts gives way to the classic layout")
	recorder.metadata = steady.duplicate(true)
	player.sync_adaptive_layout()
	check(player.adaptive_active,"side panels return after a lasting hold")
	recorder.metadata["eligible"] = false
	recorder.metadata["hold"] = false
	recorder.metadata["reason"] = "full-screen movie"
	player.sync_adaptive_layout()
	check(not player.adaptive_active,"a full-screen movie switches to classic at once")
	recorder.metadata = steady.duplicate(true)
	player.sync_adaptive_layout()
	player.prefer_classic_now = true
	recorder.metadata["eligible"] = false
	recorder.metadata["hold"] = true
	player.sync_adaptive_layout()
	check(not player.adaptive_active,"choosing classic is not overridden by a hold")
	player.prefer_classic_now = false
	recorder.metadata = steady
	player.adaptive_hold_ms = 1500
	player.sync_adaptive_layout()
	check(player.adaptive_active,"exploration restored after hold checks")
	# A location sign hangs where the right panel is: the panel slides below it,
	# waits there while corridors flash more signs past, and then returns.
	player.sign_linger_ms = 300
	var resting = []
	for c in player.adaptive.controls:
		resting.append(c.display)
	var touching = player.touch_enabled
	for touch in [false,true]:
		player.touch_enabled = touch
		recorder.metadata = steady.duplicate(true)
		recorder.metadata["sign_bottom"] = 49
		player.sync_adaptive_layout()
		yield(create_timer(0.05),"timeout")
		player.sync_adaptive_layout()
		var halfway = player.adaptive.sign_shift
		check(halfway > 0 and halfway < 50,"the right panel slides instead of jumping")
		for _step in range(40):
			yield(create_timer(0.02),"timeout")
			player.sync_adaptive_layout()
		var sign_rect = Rect2(370*player.layout_size.x/512,0,131*player.layout_size.x/512,49*player.layout_size.y/264)
		check(not player.adaptive.panels[1].intersects(sign_rect),"the right panel clears the sign")
		var right = [player.adaptive.notes_display]
		for c in player.adaptive.controls:
			check(not c.display.intersects(sign_rect),c.name + " clears the sign")
			var middle = c.display.position+c.display.size/2
			check(player.adaptive.screen_to_game(middle) == Vector2(c.aim_x,c.aim_y),c.name + " works where it is drawn")
			if c.name in ["watch","map"]:
				right.append(c.display)
		for a in right:
			check(Rect2(Vector2.ZERO,player.layout_size).encloses(a),"the lowered panel stays on screen")
			for b in right:
				check(a == b or not a.intersects(b),"lowered controls do not overlap")
			if touch:
				for control in ["space","escape","keyboard"]:
					check(not player.touch_control_bounds(control).intersects(a),"lowered controls clear touch control " + control)
		recorder.metadata["sign_bottom"] = 0
		player.sync_adaptive_layout()
		yield(create_timer(0.1),"timeout")
		player.sync_adaptive_layout()
		check(player.adaptive.sign_shift > 50,"the panel stays down between signs")
		for _step in range(60):
			yield(create_timer(0.02),"timeout")
			player.sync_adaptive_layout()
		check(player.adaptive.sign_shift == 0,"the panel returns once the signs are gone")
		for i in range(resting.size()):
			check(player.adaptive.controls[i].display == resting[i],"controls return to their places")
	player.touch_enabled = touching
	# A long film puts the whole interface away and brings it back.
	recorder.metadata = steady.duplicate(true)
	recorder.metadata["cutscene"] = true
	recorder.metadata.controls = []
	player.sync_adaptive_layout()
	check(player.adaptive_active and player.adaptive.panels.empty() and player.adaptive.controls.empty() and player.adaptive.navigation.empty(),"a long film shows no side panels or move arrow")
	check(not player.layout_switch.visible and player.notes_tray_rect().size == Vector2.ZERO,"a long film shows no layout switch or notes button")
	yield(VisualServer, "frame_post_draw")
	recorder.metadata = steady.duplicate(true)
	recorder.metadata["eligible"] = false
	recorder.metadata["hold"] = true
	player.sync_adaptive_layout()
	check(player.adaptive.panels.empty() and not player.layout_switch.visible,"the panels do not flash between films")
	recorder.metadata = steady.duplicate(true)
	player.sync_adaptive_layout()
	check(player.adaptive.panels.size() == 2 and player.adaptive.controls.size() == 4 and player.layout_switch.visible,"the side panels return after the film")
	# The Notes button goes away for films in Classic too.
	player.config.set_value("graphics","adaptive_exploration",false)
	player.scratchpad.tray.visible = true
	recorder.metadata = steady.duplicate(true)
	recorder.metadata["cutscene"] = true
	recorder.metadata["eligible"] = false
	player.cutscene_polled_ms = -1000
	player.sync_adaptive_layout()
	check(not player.adaptive_active and player.notes_tray_rect().size == Vector2.ZERO and not player.notes_tray_shown(),"a long film hides the notes button in Classic")
	recorder.metadata = steady.duplicate(true)
	player.cutscene_polled_ms = -1000
	player.sync_adaptive_layout()
	check(player.notes_tray_rect().size != Vector2.ZERO,"the notes button returns in Classic")
	player.config.set_value("graphics","adaptive_exploration",true)
	player.sync_adaptive_layout()
	# A new voyage has only the life ring, the move arrow and the Help button;
	# the bag, watch and map are not Frank's yet.
	var voyage = steady.duplicate(true)
	voyage["atlas_slots"] = 6
	voyage["revision"] = steady.revision + 1
	var kept = []
	for c in voyage.controls:
		if c.name in ["life","navarrow"]:
			kept.append(c)
	kept.append({"name":"invenhelp","label":"Help","x":39,"y":294,"w":95,"h":61,"aim_x":86,"aim_y":324,"slot":5})
	voyage.controls = kept
	recorder.metadata = voyage
	for roomy in [false,true]:
		player.config.set_value("graphics","adaptive_roomy",roomy)
		player.sync_adaptive_layout()
		player.update_touch_layout()
		check(player.adaptive_active,"a new voyage keeps the side panels")
		var help = null
		for c in player.adaptive.controls:
			if c.name == "invenhelp":
				help = c
		check(help != null and help.label == "Help","the Help button is a control")
		if help == null:
			continue
		check(help.display.position == Vector2(6,player.adaptive.LOWER_Y),"Help takes the bag's place while Frank has no bag")
		check(not player.layout_switch.get_rect().intersects(help.display),"Help clears the layout switch")
		for c in player.adaptive.controls:
			if c != help:
				check(not c.display.intersects(help.display),"Help clears " + c.name)
		for control in ["joystick","menu","space","escape","keyboard"]:
			check(not player.touch_control_bounds(control).intersects(help.display),"Help clears touch control " + control)
		var middle = help.display.position+help.display.size/2
		check(player.adaptive.screen_to_game(middle) == Vector2(86,324),"pressing Help presses it in the game")
	recorder.metadata = steady
	player.config.set_value("graphics","adaptive_roomy",false)
	player.sync_adaptive_layout()
	# An item taken out of the bag waits beside the move arrow and is dragged
	# from there, through the same game coordinates as the original toolbar.
	var holding = steady.duplicate(true)
	holding["atlas_slots"] = 6
	holding["revision"] = steady.revision + 1
	holding.controls.append({"name":"notebook","label":"In hand","x":40,"y":294,"w":87,"h":59,"aim_x":83,"aim_y":323,"slot":5,"hand":true})
	recorder.metadata = holding
	for roomy in [false,true]:
		player.config.set_value("graphics","adaptive_roomy",roomy)
		player.sync_adaptive_layout()
		player.update_touch_layout()
		check(player.adaptive_active and player.adaptive_atlas_texture.get_width() == 768*player.adaptive_atlas_scale,"an item in hand keeps the side panels with its artwork")
		var held = null
		for c in player.adaptive.controls:
			if c.get("hand",false):
				held = c
		check(held != null,"the item in hand is a control")
		if held == null:
			continue
		check(Rect2(Vector2.ZERO,player.layout_size).encloses(held.display),"the item in hand is on screen")
		for c in player.adaptive.controls:
			if c != held:
				check(not c.display.intersects(held.display),"the item in hand clears " + c.name)
		check(not player.adaptive.navigation_display.intersects(held.display),"the item in hand clears the move arrow")
		for bounds in player.adaptive.panels:
			check(not bounds.intersects(held.display),"the item in hand clears the side panels")
		for control in ["joystick","menu","space","escape","keyboard"]:
			check(not player.touch_control_bounds(control).intersects(held.display),"the item in hand clears touch control " + control)
		var center = held.display.position+held.display.size/2
		check(player.adaptive.screen_to_game(center) == Vector2(83,323),"pressing the item presses it in the game")
		check(player.adaptive.game_to_screen(Vector2(83,323),"prop:notebook").distance_to(center) < 0.01,"controller selection finds the item")
	player.config.set_value("graphics","adaptive_roomy",false)
	player.sync_adaptive_layout()
	player.update_touch_layout()
	var held_display = Rect2()
	var bag_display = Rect2()
	for c in player.adaptive.controls:
		if c.get("hand",false):
			held_display = c.display
		if c.name == "bag":
			bag_display = c.display
	recorder.commands.clear()
	screen_mouse(held_display.position+held_display.size/2,true)
	var world_point = Vector2(player.layout_size.x/2,120)
	screen_mouse(world_point)
	holding = holding.duplicate(true)
	holding.controls.back()["dragged"] = true
	holding["revision"] += 1
	recorder.metadata = holding
	player.sync_adaptive_layout()
	check(player.adaptive_active,"dragging the item keeps the side panels")
	screen_mouse(bag_display.position+bag_display.size/2)
	screen_mouse(bag_display.position+bag_display.size/2,false)
	var sent = []
	for command in recorder.commands:
		if command.action == "pointer":
			sent.append(command)
	check(sent.size() >= 3 and sent.front().kind == "press" and Vector2(sent.front().x,sent.front().y) == Vector2(83,323),"the drag starts on the item in the game")
	var through_world = false
	for command in sent:
		if command.kind == "move" and Vector2(command.x,command.y).distance_to(player.adaptive.screen_to_game(world_point)) < 1.0:
			through_world = command.y < 264
	check(through_world,"the item follows the pointer through the world")
	check(sent.back().kind == "release" and Vector2(sent.back().x,sent.back().y) == Vector2(110+30,290),"dropping on the bag panel drops on the bag")
	recorder.metadata = steady
	player.sync_adaptive_layout()
	check(player.adaptive_active,"exploration restored after the item went away")
	for roomy in [false,true]:
		player.config.set_value("graphics","adaptive_roomy",roomy)
		player.sync_adaptive_layout()
		player.update_touch_layout()
		var world = player.adaptive.world
		check(player.touch_strip.get_node("joystick").radius == 58.0,"adaptive joystick retains original thumb-sized radius")
		check(not player.touch_control_bounds("joystick").intersects(player.touch_control_bounds("menu")),"default menu does not overlap enlarged joystick")
		for point in [Vector2(0,0),Vector2(255,132),Vector2(511,200)]:
			check(player.display_to_game(player.game_to_display(point)).distance_to(point)<0.01,"world click roundtrip")
		for control in player.adaptive.controls:
			check(world.encloses(control.display),"translucent game controls overlay world")
			var aim = player.display_to_game(control.display.position+Vector2(2,2))
			check(aim == Vector2(control.aim_x,control.aim_y),"separated control maps to safe original hit")
		for control in ["joystick","menu","space","escape","keyboard"]:
			check(world.encloses(player.touch_control_bounds(control)),"touch control overlays world: " + control)
		check(world.position == Vector2.ZERO and world.size == player.layout_size,"artwork fills viewport without borders")
		check(player.pointer_in_picture(Vector2(1,1)),"top-left artwork remains clickable")
		var arrow = player.adaptive.navigation_display
		check(world.encloses(arrow),"navigation arrow stays fully visible")
		check(player.display_to_game(arrow.position+arrow.size/2) == Vector2(230,290),"navigation arrow retains engine aim")
	# Opening a moved toolbar control changes layout while the physical mouse
	# stays on the button. Neither the drawn pointer nor the next click may jump.
	for roomy in [false,true]:
		player.config.set_value("graphics","adaptive_roomy",roomy)
		player.sync_adaptive_layout()
		for name in ["bag","watch"]:
			var button_point
			for control in player.adaptive.controls:
				if control.name == name:
					button_point = control.display.position+Vector2(14,20)
			screen_mouse(button_point)
			screen_mouse(button_point,true)
			screen_mouse(button_point,false)
			check(player.display_pointer.distance_to(button_point)<1.0,"mouse reaches overlay "+name)
			button_point = player.display_pointer
			recorder.metadata.eligible = false
			player.sync_adaptive_layout()
			check(not player.adaptive_active and player.display_pointer.distance_to(button_point)<0.01,"opening "+name+" preserves mouse screen position")
			check(player.pointer.distance_to(player.display_to_game(button_point))<0.01,"fallback remaps click coordinates without moving the pointer")
			screen_mouse(button_point+Vector2(2,1))
			check(player.display_pointer.distance_to(button_point+Vector2(2,1))<1.0,"first movement after opening toolbar does not jump")
			recorder.metadata.eligible = true
			player.sync_adaptive_layout()
			check(player.display_pointer.distance_to(button_point+Vector2(2,1))<1.0,"return to side panels preserves screen position")
	player.prefer_classic_now = true
	player.sync_adaptive_layout()
	player.pointer_name = "none"
	for point in [Vector2(12,188),Vector2(player.layout_size.x-12,188),player.layout_switch.get_global_rect().position+Vector2(10,10)]:
		screen_mouse(point)
		player.refresh_cursor()
		check(player.cursor_layer.visible and player.display_cursor_name()=="arrow","Classic side areas and layout button show an arrow even when game hides cursor")
		check(player.pointer.distance_to(point-player.game_origin)<1.0,"side areas retain outside pointer coordinates")
	# Clicking the actual host button must work where its cursor is drawn.
	screen_mouse(player.display_pointer,true)
	screen_mouse(player.display_pointer,false)
	check(player.adaptive_active,"physical mouse activates Classic side layout button")
	player.prefer_classic_now = true
	player.sync_adaptive_layout()
	screen_mouse(player.game_origin+Vector2(200,100))
	player.refresh_cursor()
	check(not player.cursor_layer.visible,"authored hidden cursor still applies inside game picture")
	player.pointer_name = "arrow"
	screen_mouse(player.game_origin+Vector2(200,100),true)
	screen_mouse(Vector2(12,188))
	screen_mouse(Vector2(12,188),false)
	check(not player.pointer_pressed and recorder.commands.back().get("x",0)<0,"drag released outside picture does not reuse last in-game target")
	player.prefer_classic_now = false
	player.sync_adaptive_layout()
	player.refresh_cursor()
	var stick = player.touch_strip.get_node("joystick")
	for appearance in ["full","hidden"]:
		stick.appearance = appearance
		recorder.commands.clear()
		screen_touch(stick.position+Vector2(stick.radius*0.8,0),true)
		check(Input.is_action_pressed("touch_right"),"joystick owns native touch over world")
		screen_drag(Vector2(player.layout_size.x/2,200))
		screen_touch(Vector2(player.layout_size.x/2,200),false)
		check(pointer_command_count(recorder)==0,"joystick suppresses mouse copies through drag and release: "+appearance)
		check(not Input.is_action_pressed("touch_right") and not player.touch_mouse_blocked,"release clears joystick and gesture capture")
	stick.appearance = "full"
	recorder.commands.clear()
	screen_touch(stick.position,true)
	screen_touch(stick.position,false)
	check(pointer_command_count(recorder)==0 and recorder.commands.size()==1 and recorder.commands[0].key==" ","center tap opens door without clicking behind joystick")
	for control in ["space","escape","keyboard","menu"]:
		recorder.commands.clear()
		var bounds = player.touch_control_bounds(control)
		screen_touch(bounds.position+bounds.size/2,true)
		check(Input.is_action_pressed("touch_"+control),"native touch button still activates: "+control)
		player.process_touch(0.01)
		screen_touch(Vector2(player.layout_size.x/2,200),false)
		check(pointer_command_count(recorder)==0,"touch button does not click through: "+control)
		if player.virtual_keyboard != null:
			player.close_keyboard()
		player.close_modal()
		player.sync_adaptive_layout()
		player.update_touch_layout()
		yield(self, "idle_frame")
	recorder.commands.clear()
	var free_point = Vector2(player.layout_size.x/2,200)
	screen_touch(free_point,true)
	screen_drag(stick.position)
	screen_touch(stick.position,false)
	check(pointer_command_count(recorder)==3 and not player.pointer_pressed,"world drag may cross controls and still release normally")
	recorder.metadata.eligible = false
	recorder.surface = {"context":"dialogue","key":"replies","targets":[
		{"id":"first","aim_x":256,"aim_y":276,"w":512,"h":24},
		{"id":"second","aim_x":256,"aim_y":300,"w":512,"h":24}]}
	player.sync_adaptive_layout()
	recorder.commands.clear()
	screen_touch(stick.position+Vector2(0,stick.radius*0.8),true)
	screen_touch(stick.position+Vector2(0,stick.radius*0.8),false)
	check(player.controller_selection==1,"touch joystick down selects the next dialogue reply")
	check(stick.confirm_mode and player.touch_strip.get_node("space").get_child(0).text=="Select","touch controls indicate dialogue confirmation")
	for command in recorder.commands:
		check(command.action!="key","dialogue joystick never sends exploration keys")
	recorder.commands.clear()
	screen_touch(stick.position,true)
	screen_touch(stick.position,false)
	check(recorder.commands.size()==2 and recorder.commands[0].kind=="press" and recorder.commands[1].kind=="release" and recorder.commands[1].y==300,"center tap confirms the selected dialogue reply exactly once")
	check(player.touch_surround_style.bg_color==Color(0,0,0) and player.touch_surround_style.border_color==Color(0,0,0),"Classic touch surround is solid black")
	recorder.metadata.eligible = true
	recorder.surface = {"context":"room","key":"test","targets":[]}
	player.refresh_controller_surface()
	player.sync_adaptive_layout()
	check(not stick.confirm_mode,"joystick center returns to Door in exploration")
	player.set_controller_surface({"context":"room","key":"test","targets":[{"id":"prop:bag","aim_x":140,"aim_y":290,"w":20,"h":20},{"id":"prop:light","aim_x":180,"aim_y":280,"w":251,"h":120}]})
	check(player.controller_surface.targets.size()==2,"decorative toolbar removed and quick layout switch reachable")
	player.focus_controller_target(1)
	player.controller_confirm(true)
	check(not player.adaptive_active and player.layout_switch.visible,"controller quick switch opens Classic")
	player.toggle_exploration_layout()
	check(player.adaptive_active,"quick switch returns to side panels")
	player.focus_controller_target(0)
	var target = player.controller_surface.targets[0]
	check(player.selection_circle(target).center==player.display_pointer,"selection ring follows moved control")
	player.mouse_button(true)
	check(player.pointer_pressed and recorder.commands.back().x==140,"controller activates mapped toolbar")
	player.mouse_button(false)
	player.set_controller_surface({"context":"room","key":"behind-panel","targets":[{"id":"painting:door","aim_x":30,"aim_y":45,"w":20,"h":20}]})
	player.focus_controller_target(0)
	check(player.display_to_game(player.display_pointer) != player.pointer,"test target lies behind toolbar")
	player.mouse_button(true)
	check(recorder.commands.back().x==30 and recorder.commands.back().y==45,"controller reaches world target behind overlay")
	recorder.metadata.eligible = false
	player.sync_adaptive_layout()
	check(not player.adaptive_active and not player.pointer_pressed,"unsafe screen restores classic and clears held click")
	check(recorder.commands.back().kind=="release" and recorder.commands.back().x==-1,"layout change cannot drop item onto new UI")
	recorder.metadata.eligible = true
	player.sync_adaptive_layout()
	player.edit_touch_positions()
	yield(self, "idle_frame")
	check(player.touch_editing and player.touch_strip.visible,"edit mode exposes locked-away controls")
	var original = player.touch_strip.get_node("joystick").position
	var touch = InputEventScreenTouch.new()
	touch.index=3
	touch.position=original
	touch.pressed=true
	player.touch_editor._input(touch)
	var drag = InputEventScreenDrag.new()
	drag.index=3
	drag.position=Vector2(160,250)
	player.touch_editor._input(drag)
	check(player.touch_strip.get_node("joystick").position==drag.position,"editor drags joystick")
	var before = recorder.commands.size()
	player.touch_strip.get_node("joystick")._input(touch)
	player.process_touch(1)
	check(recorder.commands.size()==before,"editing sends no gameplay input")
	touch.pressed=false
	touch.position=drag.position
	player.touch_editor._input(touch)
	var handle = player.touch_editor.resize_handle()
	touch.position = handle.position+handle.size/2
	touch.pressed = true
	player.touch_editor._input(touch)
	drag.position = touch.position+Vector2(24,-24)
	drag.index = 4
	player.touch_editor._input(drag)
	check(player.touch_strip.get_node("joystick").radius==58,"other finger cannot resize the joystick")
	drag.index = 3
	player.touch_editor._input(drag)
	check(player.touch_strip.get_node("joystick").radius==70,"corner handle resizes joystick")
	var resized_position = player.touch_strip.get_node("joystick").position
	touch.position = drag.position
	touch.pressed = false
	player.touch_editor._input(touch)
	check(recorder.commands.size()==before,"resizing sends no gameplay input")
	player.controller_action("back",true)
	yield(self, "idle_frame")
	check(not player.touch_editing and not player.touch_strip.get_node("joystick").editing,"controller Back exits the editor and locks inputs in place")
	player.close_modal()
	player.sync_adaptive_layout()
	player.update_touch_layout()
	check(player.touch_strip.get_node("joystick").position.distance_to(resized_position)<0.01,"custom position restored")
	check(player.touch_strip.get_node("joystick").radius==70,"custom size restored")
	player.resize_touch_joystick(90,Vector2(20,300))
	check(player.touch_strip.get_node("joystick").radius==70,"joystick size locked outside editing")
	player.config.set_value("touch","joystick_style","knob")
	player.apply_touch_preferences()
	check(player.touch_strip.get_node("joystick").appearance=="knob" and player.touch_strip.get_node("joystick").modulate.a==0.5,"knob-only style has translucent default")
	# Rotating back must neither lose the custom landscape layout nor reuse it in portrait.
	OS.set_window_size(Vector2(480,800))
	yield(create_timer(0.3),"timeout")
	player.update_touch_layout()
	check(not player.adaptive_active,"rotation immediately restores classic")
	check(player.touch_strip.get_node("joystick").radius==58,"portrait keeps independent joystick size")
	check(player.touch_strip.get_node("joystick").position!=drag.position,"portrait has independent positions")
	OS.set_window_size(Vector2(640,480))
	yield(create_timer(0.3),"timeout")
	player.update_touch_layout()
	player.show_control_options()
	yield(self, "idle_frame")
	yield(self, "idle_frame")
	fit("display settings and preview fit 640x480")
	player.show_touch_help()
	yield(self, "idle_frame")
	yield(self, "idle_frame")
	fit("touch settings fit 640x480")
	player.show_first_layout()
	yield(self, "idle_frame")
	yield(self, "idle_frame")
	fit("first-start illustrated chooser fits viewport")
	print("ADAPTIVE ","FAIL" if failed else "PASS")
	quit(1 if failed else 0)

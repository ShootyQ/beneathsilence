## Offline deterministic seamless PBR tile generator. Run with godot --headless -s.
extends SceneTree

const DIR = "res://assets/textures/cockpit_v2/"
const N = 512
var rng := RandomNumberGenerator.new()

func noise(size: int) -> Array:
	var field := []
	for i in size * size:
		field.append(rng.randf() - .5)
	var result := []
	for y in N:
		var fy := float(y * size) / N
		var row := int(fy) * size
		var next := (int(fy) + 1) % size * size
		var v := smoothstep(0, 1, fmod(fy, 1))
		for x in N:
			var fx := float(x * size) / N
			var a := int(fx)
			var b := (a + 1) % size
			var u := smoothstep(0, 1, fmod(fx, 1))
			result.append(lerpf(lerpf(field[row+a],field[row+b],u),lerpf(field[next+a],field[next+b],u),v))
	return result

func _initialize():
	rng.seed = 7031
	var coarse := noise(6)
	var medium := noise(22)
	var fine := noise(85)
	var grit := noise(213)
	var score := PackedFloat32Array()
	score.resize(N*N)
	# Group hairline abrasions into short parallel tool marks.
	for i in 120:
		var p := Vector2(rng.randf(),rng.randf()) * N
		var d := Vector2.RIGHT.rotated(rng.randf()*TAU)
		for j in rng.randi_range(1,4):
			var start := p + d.orthogonal()*rng.randf_range(-5,5) + d*rng.randf_range(-6,6)
			var length := rng.randi_range(5,52)
			var strength := rng.randf_range(.18,1)
			for k in length:
				var q := (start + d*k).round()
				score[posmod(int(q.x),N)+posmod(int(q.y),N)*N] = sin(PI*k/length)*strength*rng.randf_range(.55,1)
	for kind in ["paint", "alloy", "rubber"]:
		var color := Image.create(N,N,false,Image.FORMAT_RGB8)
		var surface := Image.create(N,N,false,Image.FORMAT_RGB8)
		var height := PackedFloat32Array()
		height.resize(N*N)
		for i in N*N:
			var grain := rng.randf()-.5
			var f: float = coarse[i]*.57 + medium[i]*.45 + fine[i]*.32 + grit[i]*.28 + grain*.15
			var cut := score[i]
			var shade := clampf(.83 + f*.42 + grain*.105, .4, 1)
			var rgb := Color(shade,shade,shade)
			var rough := .54 - f*.36 + grain*.16
			var metal := .17
			var h: float = grit[i]*.13 + fine[i]*.08 + grain*.06
			if kind == "paint":
				var oxide := smoothstep(.315,.43,f)
				var chip := maxf(smoothstep(.41,.49,f),cut)
				rgb = rgb.lerp(Color(.56,.255,.115),oxide).lerp(Color(.91,.86,.77),chip)
				rough += oxide*.26 - chip*.45
				metal = lerpf(.16,.83,chip)
				h -= .38*chip + .24*oxide
			elif kind == "alloy":
				var patina := smoothstep(.16,.44,f)
				rgb = rgb.lerp(Color(.32,.54,.48),patina).lightened(cut*.85)
				metal = .86 - patina*.54
				rough += patina*.33 - .19 - cut*.16
				h = h*.48 - .36*cut
			else:
				rgb = rgb.lightened(cut*.37)
				rough += .19 - cut*.12
				metal = 0
				h = h*.8 - .12*cut
			height[i] = h
			color.set_pixel(i%N,i/N,rgb)
			surface.set_pixel(i%N,i/N,Color(1,clampf(rough,.2,.95),metal))
		var normal := Image.create(N,N,false,Image.FORMAT_RGB8)
		for y in N:
			for x in N:
				var dx := height[y*N+(x+N-1)%N]-height[y*N+(x+1)%N]
				var dy := height[((y+1)%N)*N+x]-height[((y+N-1)%N)*N+x]
				var n := Vector3(dx,dy,1).normalized()*.5+Vector3.ONE*.5
				normal.set_pixel(x,y,Color(n.x,n.y,n.z))
		for pair in [["color",color],["orm",surface],["normal",normal]]:
			var err: Error = pair[1].save_png(DIR+kind+"_"+pair[0]+".png")
			if err != OK:
				quit(err)
				return
	quit()

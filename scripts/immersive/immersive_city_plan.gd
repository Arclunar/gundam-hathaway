extends RefCounted
## 12-22 user: "streets and outline too square". The street plan of the coastal city, one source for the ground
## shader (textures + shaders/immersive_city_plan.gdshaderinc - keep the formulas in step), the ocean cut-out and
## everything placed on it: a street grid bent by a smooth warp, avenues / side streets / merged blocks, a diagonal
## boulevard, a coast road, a river with bridges, a curved shore and an irregular city edge that ends in fields.
const CELL := 240.0
const ORIGIN := Vector2(-5280.0, -8880.0) # grid space, multiples of CELL
const NX := 44
const NZ := 34
const SHORE_Z := -1500.0
const SHORE_X := 4950.0 # the shore texture spans -SHORE_X..SHORE_X
const RIVER_W := 62.0
const BLVD_A := Vector2(-4000.0, -7900.0)
const BLVD_B := Vector2(2600.0, -2700.0)
const BLVD_W := 42.0
const COAST_ROAD := 190.0
const COAST_W := 26.0
const COAST_END := 2230.0
enum Kind { FIELD, PAVED, PARK, PLAZA, WOODS }
## 12-22 user: lakes and forests. [centre, radii]; the shore wobbles (lake_dist = city_lake in the shader include).
const LAKES := [[Vector2(350, -7300), Vector2(780, 480)], [Vector2(-1300, -3650), Vector2(330, 210)]] # reservoir, central park
const WOODS := [[Vector2(300, -7300), Vector2(1500, 950)], [Vector2(-1300, -3650), Vector2(580, 440)], # around the lakes
	[Vector2(-4300, -4000), Vector2(560, 1100)], [Vector2(4300, -5000), Vector2(480, 1200)]]

var width_x := PackedFloat32Array() # street on line i (x = i * CELL) along cell row j: width, 0 = none
var width_z := PackedFloat32Array() # street on line j along cell column i
var kind := PackedInt32Array()
var plan_tex: ImageTexture
var shore_tex: ImageTexture

static func warp(p: Vector2) -> Vector2:
	return p + Vector2(150.0 * sin(p.y * 0.00115 + 0.6) + 60.0 * sin(p.y * 0.0031 + p.x * 0.0009) + 22.0 * sin(p.x * 0.0095),
		130.0 * sin(p.x * 0.00105 + 1.9) + 55.0 * sin(p.x * 0.0027 - p.y * 0.0011 + 0.7) + 22.0 * sin(p.y * 0.0103))

static func unwarp(q: Vector2) -> Vector2:
	var p := q
	for i in 14: p = q - (warp(p) - p)
	return p

## Heading of the grid's x direction at a grid point, as a Node3D yaw.
static func yaw_at(q: Vector2) -> float:
	var u := unwarp(q + Vector2(4, 0)) - unwarp(q - Vector2(4, 0))
	return atan2(-u.y, u.x)

static func shore(x: float) -> float:
	var w := smoothstep(-4900.0, -4300.0, x) * (1.0 - smoothstep(1700.0, 2230.0, x))
	var bay := (x + 2900.0) / 1700.0
	var cape := (x - 350.0) / 800.0
	return SHORE_Z + w * (-400.0 * exp(-2.0 * bay * bay) + 290.0 * exp(-2.0 * cape * cape) + 45.0 * sin(x * 0.004) + 22.0 * sin(x * 0.011))

static func river_x(z: float) -> float: return 1650.0 + 420.0 * sin(z * 0.0007 + 1.0) + 130.0 * sin(z * 0.0021)

static func river_dist(p: Vector2) -> float:
	var slope := (river_x(p.y + 10.0) - river_x(p.y - 10.0)) / 20.0
	return absf(p.x - river_x(p.y)) / sqrt(1.0 + slope * slope)

static func boulevard_dist(p: Vector2) -> float:
	return p.distance_to(Geometry2D.get_closest_point_to_segment(p, BLVD_A, BLVD_B))

## Metres to the nearest lake shore, negative on the water.
static func lake_dist(p: Vector2) -> float:
	var best := 1.0e9
	for l in LAKES:
		var small: float = minf(l[1].x, l[1].y)
		var wob := small * (0.10 * sin(p.x * 3.0 / small + p.y * 2.0 / small) + 0.06 * sin(p.y * 6.0 / small - p.x * 2.4 / small))
		best = minf(best, (((p - l[0]) / l[1]).length() - 1.0) * small + wob)
	return best

static func in_woods(p: Vector2) -> bool:
	for w in WOODS:
		if ((p - w[0]) / w[1]).length() + 0.09 * sin(p.x * 0.011 + p.y * 0.007) < 1.0: return true
	return false

## Room for something of radius r: clear of the lakes, the river, the boulevard, the coast road and the beach.
static func has_room(p: Vector2, r: float) -> bool:
	if river_dist(p) < RIVER_W + 14.0 + r or boulevard_dist(p) < BLVD_W * 0.5 + 5.0 + r: return false
	if lake_dist(p) < 14.0 + r: return false
	return p.y + r < shore(p.x) - (COAST_ROAD + COAST_W * 0.5 + 6.0 if p.x < COAST_END else 40.0)

## Metres to the nearest street's kerb (negative = on the road), grid streets and boulevard.
func kerb(p: Vector2) -> float:
	var q := (warp(p) - ORIGIN) / CELL
	var i := clampi(floori(q.x), 0, NX - 1)
	var j := clampi(floori(q.y), 0, NZ - 1)
	var li := clampi(roundi(q.x), 0, NX - 1)
	var lj := clampi(roundi(q.y), 0, NZ - 1)
	var d := boulevard_dist(p) - BLVD_W * 0.5
	if width_x[at(li, j)] > 1.0: d = minf(d, absf(q.x - li) * CELL - width_x[at(li, j)] * 0.5)
	if width_z[at(i, lj)] > 1.0: d = minf(d, absf(q.y - lj) * CELL - width_z[at(i, lj)] * 0.5)
	return d

func at(i: int, j: int) -> int: return j * NX + i
func in_city(i: int, j: int) -> bool: return i >= 0 and j >= 0 and i < NX and j < NZ and kind[at(i, j)] not in [Kind.FIELD, Kind.WOODS]

func build(rng: RandomNumberGenerator, districts: Array) -> void:
	var n := NX * NZ
	width_x.resize(n); width_z.resize(n); kind.resize(n)
	var noise := FastNoiseLite.new()
	noise.seed = 40
	noise.frequency = 0.0011
	for j in NZ:
		for i in NX: # the city is the union of its districts with a ragged edge
			var p := unwarp(ORIGIN + Vector2(i + 0.5, j + 0.5) * CELL)
			var near := 9.0
			for d in districts: near = minf(near, p.distance_to(d.c) / float(d.r))
			var inside := near + noise.get_noise_2dv(p) * 0.5 < 1.3 and absf(p.x) < 4750.0 and p.y > -8350.0
			var roll := rng.randf()
			kind[at(i, j)] = Kind.FIELD if not inside else (Kind.PARK if roll < 0.14 else (Kind.PLAZA if roll < 0.22 else Kind.PAVED))
			if in_woods(p): kind[at(i, j)] = Kind.WOODS
	for j in NZ:
		for i in NX:
			for axis in 2:
				var line := i if axis == 0 else j
				var avenue := line % 4 == 0
				var urban := in_city(i, j) or (in_city(i - 1, j) if axis == 0 else in_city(i, j - 1))
				var w := 0.0
				if avenue: w = 40.0 if urban else 14.0
				elif urban and rng.randf() > 0.28: w = 22.0 if line % 2 == 0 else 16.0 # the rest: merged blocks, T junctions
				var a := unwarp(ORIGIN + Vector2(i, j) * CELL)
				var b := unwarp(ORIGIN + (Vector2(i, j + 1) if axis == 0 else Vector2(i + 1, j)) * CELL)
				if not avenue and minf(river_dist(a), minf(river_dist(b), river_dist((a + b) * 0.5))) < RIVER_W + 60.0: w = 0.0 # only avenues have bridges
				if minf(lake_dist(a), minf(lake_dist(b), lake_dist((a + b) * 0.5))) < 30.0: w = 0.0
				if axis == 0: width_x[at(i, j)] = w
				else: width_z[at(i, j)] = w
	var img := Image.create(NX, NZ, false, Image.FORMAT_RGBAF)
	for j in NZ:
		for i in NX: img.set_pixel(i, j, Color(width_x[at(i, j)], width_z[at(i, j)], kind[at(i, j)], rng.randf()))
	plan_tex = ImageTexture.create_from_image(img)
	var line := Image.create(512, 1, false, Image.FORMAT_RF)
	for k in 512: line.set_pixel(k, 0, Color(shore(lerpf(-SHORE_X, SHORE_X, (k + 0.5) / 512.0)), 0, 0))
	shore_tex = ImageTexture.create_from_image(line)
